import CoreLocation
import Foundation
import MapKit

// MARK: - Open-Meteo DTOs

nonisolated private struct OMCurrent: Decodable, Sendable {
    struct Cur: Decodable, Sendable { let time: String; let precipitation: Double?; let rain: Double?; let weather_code: Int?; let temperature_2m: Double? }
    struct Hourly: Decodable, Sendable { let time: [String]; let precipitation: [Double?] }
    let latitude: Double
    let longitude: Double
    let current: Cur?
    let hourly: Hourly?
}

nonisolated private struct OMMarine: Decodable, Sendable {
    struct Hourly: Decodable, Sendable { let time: [String]; let sea_level_height_msl: [Double?] }
    let hourly: Hourly
}

struct TidePoint: Identifiable, Hashable {
    var id: Date { time }
    let time: Date
    /// Height above chart datum, metres (Mumbai convention).
    let height: Double
}

/// LIVE data that is genuinely available for Mumbai today, with no API keys:
/// - Rainfall: Open-Meteo forecast API (current 15-min precipitation, per flood hotspot)
/// - Tide: Open-Meteo Marine API (modelled sea level incl. tides), converted to chart datum
/// - Hospital verification: Apple Maps `MKLocalSearch` (name, phone, exact location)
@Observable
final class LiveDataService {
    // Weather
    var cityRainMMh: Double?
    var temperature: Double?
    var weatherCode: Int?
    var hotspotRain: [String: Double] = [:]
    var rainNext3h: Double?
    var weatherUpdated: Date?
    var weatherError: String?

    // Tide
    var tideSeries: [TidePoint] = []
    var tideUpdated: Date?
    var tideError: String?

    // Apple Maps verification
    var verifiedCount = 0
    var verifyTotal = 0
    var verifying = false
    var verifyUpdated: Date?

    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 15
        return URLSession(configuration: c)
    }()

    private static let istFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd'T'HH:mm"
        f.timeZone = TimeZone(identifier: "Asia/Kolkata")
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    // MARK: Derived

    var tideNow: TidePoint? {
        tideSeries.min { abs($0.time.timeIntervalSinceNow) < abs($1.time.timeIntervalSinceNow) }
    }

    /// Next local maximum in the tide series after now.
    var nextHighTide: TidePoint? {
        let s = tideSeries
        guard s.count > 2 else { return nil }
        for i in 1..<(s.count - 1) where s[i].time > .now && s[i].height >= s[i - 1].height && s[i].height >= s[i + 1].height {
            return s[i]
        }
        return nil
    }

    // MARK: Refresh

    func refreshWeather(hotspots: [FloodHotspot]) async {
        let pts = [MumbaiData.cityCenter] + hotspots.map(\.coordinate)
        let lats = pts.map { String(format: "%.4f", $0.latitude) }.joined(separator: ",")
        let lons = pts.map { String(format: "%.4f", $0.longitude) }.joined(separator: ",")
        let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(lats)&longitude=\(lons)&current=precipitation,rain,weather_code,temperature_2m&hourly=precipitation&forecast_hours=3&timezone=Asia%2FKolkata")!
        do {
            let (data, _) = try await session.data(from: url)
            let arr = try JSONDecoder().decode([OMCurrent].self, from: data)
            guard arr.count == pts.count else { throw URLError(.cannotParseResponse) }
            // Open-Meteo "current.precipitation" is the last 15 minutes — scale to mm/h.
            cityRainMMh = (arr[0].current?.precipitation ?? 0) * 4
            temperature = arr[0].current?.temperature_2m
            weatherCode = arr[0].current?.weather_code
            rainNext3h = arr[0].hourly?.precipitation.compactMap { $0 }.reduce(0, +)
            var map: [String: Double] = [:]
            for (i, spot) in hotspots.enumerated() { map[spot.id] = (arr[i + 1].current?.precipitation ?? 0) * 4 }
            hotspotRain = map
            weatherUpdated = .now
            weatherError = nil
        } catch {
            weatherError = error.localizedDescription
        }
    }

    func refreshTide() async {
        let url = URL(string: "https://marine-api.open-meteo.com/v1/marine?latitude=18.95&longitude=72.80&hourly=sea_level_height_msl&past_days=1&forecast_days=2&timezone=Asia%2FKolkata")!
        do {
            let (data, _) = try await session.data(from: url)
            let m = try JSONDecoder().decode(OMMarine.self, from: data)
            var pts: [TidePoint] = []
            for (i, t) in m.hourly.time.enumerated() {
                guard i < m.hourly.sea_level_height_msl.count, let h = m.hourly.sea_level_height_msl[i],
                      let d = Self.istFormatter.date(from: t) else { continue }
                pts.append(TidePoint(time: d, height: h + MumbaiData.chartDatumOffset))
            }
            // Keep −6 h … +30 h around now.
            tideSeries = pts.filter { $0.time > .now.addingTimeInterval(-6 * 3600) && $0.time < .now.addingTimeInterval(30 * 3600) }
            tideUpdated = .now
            tideError = nil
        } catch {
            tideError = error.localizedDescription
        }
    }

    /// Cross-checks each hospital against Apple Maps (LIVE) and returns refinements.
    func verifyHospitals(_ hospitals: [Hospital]) async -> [String: (coordinate: CLLocationCoordinate2D, phone: String?, name: String)] {
        verifying = true
        verifyTotal = hospitals.count
        verifiedCount = 0
        defer { verifying = false; verifyUpdated = .now }
        var out: [String: (coordinate: CLLocationCoordinate2D, phone: String?, name: String)] = [:]
        for h in hospitals {
            let req = MKLocalSearch.Request()
            req.naturalLanguageQuery = h.name
            req.region = MKCoordinateRegion(center: h.coordinate, latitudinalMeters: 3000, longitudinalMeters: 3000)
            req.resultTypes = .pointOfInterest
            req.pointOfInterestFilter = MKPointOfInterestFilter(including: [.hospital])
            if let resp = try? await MKLocalSearch(request: req).start() {
                let best = resp.mapItems
                    .map { ($0, $0.location.distance(from: h.location)) }
                    .filter { $0.1 < (h.coordinateSource == .approximate ? 1500 : 700) }
                    .min { $0.1 < $1.1 }
                if let (item, _) = best {
                    out[h.id] = (item.location.coordinate, item.phoneNumber, item.name ?? h.name)
                    verifiedCount += 1
                }
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return out
    }
}
