import CoreLocation
import Foundation

enum PreAlertStatus: Equatable {
    case sent, seen, accepted, diverted(String), arrived

    var stage: Int {
        switch self {
        case .sent: 0
        case .seen: 1
        case .accepted: 2
        case .arrived: 3
        case .diverted: -1
        }
    }

    var label: String {
        switch self {
        case .sent: "Pre-alert sent"
        case .seen: "Seen by ER"
        case .accepted: "Accepted · team assembling"
        case .diverted(let r): "Diverted · \(r)"
        case .arrived: "Arrived"
        }
    }

    var isActive: Bool {
        switch self { case .sent, .seen, .accepted: true; default: false }
    }
}

struct AlertLogEntry: Identifiable, Hashable {
    let id = UUID()
    let time: Date
    let text: String
}

/// The structured pre-alert (ATMIST handover), minimised for DPDP compliance:
/// no name, phone or address — only what the receiving team needs to prepare.
struct PreAlert: Identifiable {
    let id: UUID
    let caseCode: String
    let unit: String
    let hospitalID: String
    let condition: EmergencyCondition
    let modifiers: CaseModifiers
    let incidentStart: Date
    let sentAt: Date

    var vitalsHistory: [Vitals]
    var resourceAsks: [String]
    var mechanism: String
    var treatment: String

    var etaLow: Int
    var etaHigh: Int
    var arrival: Date
    var ambulance: CLLocationCoordinate2D
    var heading: Double
    var remainingRoute: [CLLocationCoordinate2D]
    var progress: Double

    var status: PreAlertStatus = .sent
    var acceptedAt: Date?
    var bay: String?
    var log: [AlertLogEntry] = []
    /// When a relative said they will reach the hospital (from the Family view). Not clinical,
    /// and carries no name or phone number: it only tells the ER someone is coming.
    var familyArrival: Date?

    var vitals: Vitals { vitalsHistory.last ?? condition.defaultVitals }
    var patientSummary: String { "\(modifiers.age.summary) · \(modifiers.sex.title)" }

    /// ATMIST lines for the handover card.
    var atmist: [(String, String, String)] {
        let v = vitals
        var injuries = condition.subtitle
        if modifiers.headInjury { injuries += " · head injury" }
        if modifiers.severeBleeding { injuries += " · severe bleeding" }
        if modifiers.preterm { injuries += " · preterm" }
        return [
            ("A", "Age / sex", patientSummary + (modifiers.conscious ? " · conscious" : " · unresponsive")),
            ("T", "Time of onset", incidentStart.formatted(date: .omitted, time: .shortened)),
            ("M", "Mechanism", mechanism),
            ("I", "Injuries / findings", injuries),
            ("S", "Signs", "HR \(v.hr) · BP \(v.bpText) · SpO₂ \(v.spo2)% · RR \(v.rr) · GCS \(v.gcs)"),
            ("T", "Treatment", treatment),
        ]
    }
}
