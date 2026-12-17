import CoreLocation
import MapKit
import SwiftUI

enum Region: String, CaseIterable, Codable {
    case southCentral = "South & Central"
    case western = "Western Suburbs"
    case eastern = "Eastern Suburbs"
    case thaneNavi = "Thane & Navi Mumbai"
}

enum Ownership: String, Codable {
    case municipal = "BMC / Municipal"
    case state = "State Govt"
    case privateTrust = "Private"

    var isGovernment: Bool { self != .privateTrust }
}

enum HospitalTier: String, Codable {
    case tertiary, secondary, specialty
}

/// How this hospital's live readiness reaches us (simulated in this build).
enum FeedTier: String, Codable {
    /// Hospital information system pushes updates automatically (every 1–3 min).
    case integrated
    /// Staff update via the Ahead ER Board app.
    case erBoard
    /// No live feed: we fall back on historical priors.
    case none

    var label: String {
        switch self {
        case .integrated: "HIS feed"
        case .erBoard: "ER Board"
        case .none: "No live feed"
        }
    }
}

enum CoordinateSource: String, Codable {
    case openStreetMap = "OpenStreetMap"
    case approximate = "Approximate"
    case appleMaps = "Apple Maps (verified)"
}

struct Hospital: Identifiable, Hashable {
    let id: String
    let name: String
    let shortName: String
    let area: String
    let region: Region
    var coordinate: CLLocationCoordinate2D
    let ownership: Ownership
    let tier: HospitalTier
    let capabilities: Set<Capability>
    let feed: FeedTier
    let schemes: Bool  // MJPJAY / PM-JAY empanelled (cashless for eligible patients)
    var coordinateSource: CoordinateSource
    /// Capabilities whose team stands down at night (22:00–08:00) in this simulation.
    var nightGaps: Set<Capability> = []
    var phone: String? = nil
    var appleVerifiedName: String? = nil

    static func == (a: Hospital, b: Hospital) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }

    var location: CLLocation { CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude) }

    var mapItem: MKMapItem {
        let item = MKMapItem(location: location, address: nil)
        item.name = name
        return item
    }

    var initials: String {
        let words = shortName.split(separator: " ").prefix(2)
        return words.compactMap { $0.first.map(String.init) }.joined()
    }
}

// MARK: - Live readiness (simulated feed + ER board edits)

enum CathLabState: String, Codable, CaseIterable {
    case ready, busy, offline
    var label: String {
        switch self { case .ready: "Ready"; case .busy: "In use"; case .offline: "No team" }
    }
}

enum ERLoad: Int, Codable, CaseIterable, Comparable {
    case calm, moderate, busy, saturated
    static func < (a: ERLoad, b: ERLoad) -> Bool { a.rawValue < b.rawValue }

    var label: String {
        switch self { case .calm: "Calm"; case .moderate: "Moderate"; case .busy: "Busy"; case .saturated: "Saturated" }
    }
    var factor: Double {
        switch self { case .calm: 0.8; case .moderate: 1.0; case .busy: 1.45; case .saturated: 2.1 }
    }
}

enum ReadinessSource: String, Codable {
    case simulatedHIS = "Simulated HIS feed"
    case erBoard = "ER Board (staff)"
    case prior = "Historical prior"
    case crewReport = "Crew report"
}

enum BloodGroup: String, CaseIterable, Codable, Identifiable {
    case oNeg = "O−", oPos = "O+", aPos = "A+", bPos = "B+", abPos = "AB+", aNeg = "A−", bNeg = "B−"
    var id: String { rawValue }
}

struct BedCount: Codable, Equatable {
    var free: Int
    var total: Int
}

struct Readiness: Codable, Equatable {
    var icu = BedCount(free: 0, total: 0)
    var iccu = BedCount(free: 0, total: 0)
    var nicu = BedCount(free: 0, total: 0)
    var picu = BedCount(free: 0, total: 0)
    var burns = BedCount(free: 0, total: 0)
    var ventilators = BedCount(free: 0, total: 0)
    var cathLab: CathLabState = .offline
    var cathLabFreeAt: Date? = nil
    var ctUp = true
    var otFree = 0
    var onDuty: Set<Capability> = []
    var blood: [BloodGroup: Int] = [:]
    var antiVenomVials = 0
    var erLoad: ERLoad = .moderate
    var diverting = false
    var updatedAt: Date = .now
    var source: ReadinessSource = .simulatedHIS
    /// Set when a crew reported being turned away for a capability.
    var crewTurnedAway: Set<Capability> = []

    var totalBlood: Int { blood.values.reduce(0, +) }
}
