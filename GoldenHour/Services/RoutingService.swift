import CoreLocation
import MapKit

struct RouteStep: Hashable {
    let instruction: String
    let distance: CLLocationDistance
    /// Distance from the route start at which this step begins.
    let startDistance: CLLocationDistance
}

/// A drivable route — wraps one or more Apple Maps `MKRoute`s (two when we detour through a
/// waypoint to avoid a flooded spot).
struct RoutePlan: Identifiable {
    let id = UUID()
    let coordinates: [CLLocationCoordinate2D]
    let cumulative: [CLLocationDistance]
    let distance: CLLocationDistance
    let appleETA: TimeInterval
    let steps: [RouteStep]
    let name: String
    var floodHits: [FloodHotspot] = []
    var viaDetour = false

    init(coordinates: [CLLocationCoordinate2D], appleETA: TimeInterval, steps: [RouteStep], name: String, viaDetour: Bool = false) {
        self.coordinates = coordinates
        var cum: [CLLocationDistance] = [0]
        cum.reserveCapacity(coordinates.count)
        for i in 1..<max(1, coordinates.count) {
            let a = coordinates[i - 1], b = coordinates[i]
            cum.append(cum[i - 1] + CLLocation(latitude: a.latitude, longitude: a.longitude)
                .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude)))
        }
        self.cumulative = cum
        self.distance = cum.last ?? 0
        self.appleETA = appleETA
        self.steps = steps
        self.name = name
        self.viaDetour = viaDetour
    }

    /// Position and heading at a given distance along the route.
    func point(at d: CLLocationDistance) -> (coordinate: CLLocationCoordinate2D, heading: Double) {
        guard coordinates.count > 1 else { return (coordinates.first ?? .init(), 0) }
        let d = min(max(0, d), distance)
        var lo = 0, hi = cumulative.count - 1
        while lo < hi - 1 {
            let mid = (lo + hi) / 2
            if cumulative[mid] <= d { lo = mid } else { hi = mid }
        }
        let a = coordinates[lo], b = coordinates[hi]
        let seg = cumulative[hi] - cumulative[lo]
        let t = seg > 0 ? (d - cumulative[lo]) / seg : 0
        let c = CLLocationCoordinate2D(latitude: a.latitude + (b.latitude - a.latitude) * t,
                                       longitude: a.longitude + (b.longitude - a.longitude) * t)
        return (c, Geo.bearing(from: a, to: b))
    }

    /// Direction of travel, looking a little ahead so the heading doesn't snap at every polyline vertex.
    func smoothedHeading(at d: CLLocationDistance, lookahead: CLLocationDistance = 45) -> Double {
        guard coordinates.count > 1 else { return 0 }
        let behind = point(at: max(0, d - lookahead * 0.25)).coordinate
        let ahead = point(at: min(distance, d + lookahead)).coordinate
        if behind.latitude == ahead.latitude && behind.longitude == ahead.longitude { return point(at: d).heading }
        return Geo.bearing(from: behind, to: ahead)
    }

    func currentStepIndex(at d: CLLocationDistance) -> Int {
        guard !steps.isEmpty else { return 0 }
        return steps.lastIndex(where: { $0.startDistance <= d + 5 }) ?? 0
    }

    /// Coordinates from `d` metres onward (for drawing the remaining route).
    func remainingCoordinates(from d: CLLocationDistance) -> [CLLocationCoordinate2D] {
        guard coordinates.count > 1 else { return coordinates }
        guard let idx = cumulative.firstIndex(where: { $0 > d }), idx < coordinates.count else {
            // At the destination: keep a two-point stub so polylines never get a single coordinate.
            return Array(coordinates.suffix(2))
        }
        return [point(at: d).coordinate] + coordinates[idx...]
    }
}

enum Geo {
    static func bearing(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> Double {
        let lat1 = a.latitude * .pi / 180, lat2 = b.latitude * .pi / 180
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        return (atan2(y, x) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    }

    static func offset(_ c: CLLocationCoordinate2D, meters: Double, bearing: Double) -> CLLocationCoordinate2D {
        let r = bearing * .pi / 180
        let dLat = meters * cos(r) / 111_320
        let dLon = meters * sin(r) / (111_320 * cos(c.latitude * .pi / 180))
        return CLLocationCoordinate2D(latitude: c.latitude + dLat, longitude: c.longitude + dLon)
    }

    /// Distance in metres from point p to segment a–b (local flat projection, fine at city scale).
    static func distance(from p: CLLocationCoordinate2D, toSegment a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        let k = cos(p.latitude * .pi / 180) * 111_320
        let ax = (a.longitude - p.longitude) * k, ay = (a.latitude - p.latitude) * 111_320
        let bx = (b.longitude - p.longitude) * k, by = (b.latitude - p.latitude) * 111_320
        let dx = bx - ax, dy = by - ay
        let len2 = dx * dx + dy * dy
        let t = len2 > 0 ? max(0, min(1, -(ax * dx + ay * dy) / len2)) : 0
        let cx = ax + t * dx, cy = ay + t * dy
        return sqrt(cx * cx + cy * cy)
    }

    static func floods(on coords: [CLLocationCoordinate2D], among spots: [FloodHotspot]) -> [FloodHotspot] {
        guard coords.count > 1 else { return [] }
        return spots.filter { spot in
            for i in 1..<coords.count where distance(from: spot.coordinate, toSegment: coords[i - 1], coords[i]) < spot.radius {
                return true
            }
            return false
        }
    }
}

extension MKPolyline {
    var coordinateArray: [CLLocationCoordinate2D] {
        var coords = [CLLocationCoordinate2D](repeating: kCLLocationCoordinate2DInvalid, count: pointCount)
        getCoordinates(&coords, range: NSRange(location: 0, length: pointCount))
        return coords
    }
}

/// LIVE: Apple Maps routing (MapKit `MKDirections`) with Mumbai flood-avoidance on top.
@Observable
final class RoutingService {
    private(set) var callCount = 0
    private(set) var lastCall: Date?
    private(set) var lastError: String?

    func directions(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D, alternates: Bool) async -> [RoutePlan] {
        let req = MKDirections.Request()
        req.source = MKMapItem(location: CLLocation(latitude: a.latitude, longitude: a.longitude), address: nil)
        req.destination = MKMapItem(location: CLLocation(latitude: b.latitude, longitude: b.longitude), address: nil)
        req.transportType = .automobile
        req.requestsAlternateRoutes = alternates
        req.departureDate = .now
        callCount += 1
        lastCall = .now
        do {
            let resp = try await MKDirections(request: req).calculate()
            lastError = nil
            return resp.routes.map(Self.plan(from:))
        } catch {
            lastError = error.localizedDescription
            return []
        }
    }

    static func plan(from route: MKRoute) -> RoutePlan {
        var start: CLLocationDistance = 0
        var steps: [RouteStep] = []
        for s in route.steps {
            let text = s.instructions.trimmingCharacters(in: .whitespaces)
            if !text.isEmpty { steps.append(RouteStep(instruction: text, distance: s.distance, startDistance: start)) }
            start += s.distance
        }
        return RoutePlan(coordinates: route.polyline.coordinateArray, appleETA: route.expectedTravelTime,
                         steps: steps, name: route.name)
    }

    /// Picks the best route to a destination, avoiding active flood hotspots when possible.
    func bestPlan(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D,
                  floods: [FloodHotspot]) async -> (plan: RoutePlan, avoided: [FloodHotspot])? {
        var plans = await directions(from: a, to: b, alternates: true)
        guard !plans.isEmpty else { return nil }
        for i in plans.indices { plans[i].floodHits = Geo.floods(on: plans[i].coordinates, among: floods) }
        let fastest = plans.min { $0.appleETA < $1.appleETA }!
        if floods.isEmpty || fastest.floodHits.isEmpty { return (fastest, []) }

        if let clean = plans.filter({ $0.floodHits.isEmpty }).min(by: { $0.appleETA < $1.appleETA }) {
            return (clean, fastest.floodHits)
        }

        // Every alternate crosses a flood: detour through a safe waypoint beside the first hit.
        let spot = fastest.floodHits[0]
        let heading = Geo.bearing(from: a, to: b)
        var detours: [RoutePlan] = []
        for side in [90.0, -90.0] {
            let wp = Geo.offset(spot.coordinate, meters: spot.radius + 900, bearing: heading + side)
            async let l1 = directions(from: a, to: wp, alternates: false)
            async let l2 = directions(from: wp, to: b, alternates: false)
            let (r1, r2) = await (l1, l2)
            guard let p1 = r1.first, let p2 = r2.first else { continue }
            let shifted = p2.steps.map { RouteStep(instruction: $0.instruction, distance: $0.distance, startDistance: $0.startDistance + p1.distance) }
            var merged = RoutePlan(coordinates: p1.coordinates + p2.coordinates.dropFirst(), appleETA: p1.appleETA + p2.appleETA,
                                   steps: p1.steps + shifted, name: "Detour via \(spot.area)", viaDetour: true)
            merged.floodHits = Geo.floods(on: merged.coordinates, among: floods)
            detours.append(merged)
        }
        if let clean = detours.filter({ $0.floodHits.isEmpty }).min(by: { $0.appleETA < $1.appleETA }) {
            return (clean, fastest.floodHits)
        }
        // Nothing clean: least-bad option.
        let all = plans + detours
        let least = all.min { a, b in
            let fa = a.floodHits.reduce(0) { $0 + $1.chronic }, fb = b.floodHits.reduce(0) { $0 + $1.chronic }
            return fa == fb ? a.appleETA < b.appleETA : fa < fb
        }!
        return (least, [])
    }
}
