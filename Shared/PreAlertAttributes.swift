import ActivityKit
import Foundation

/// Live Activity shown on the receiving hospital's iPad (and the crew iPad) while a
/// pre-alerted ambulance is inbound. Shared between the app and the widget extension.
nonisolated struct PreAlertAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable, Sendable {
        /// Lower / upper bound of the ETA range, in minutes.
        var etaLow: Int
        var etaHigh: Int
        /// Best-estimate arrival time used for the live countdown.
        var arrival: Date
        /// 0 sent · 1 seen · 2 accepted · 3 arrived · -1 diverted
        var stage: Int
        var statusText: String
        var heartRate: Int?
        var spo2: Int?
        var systolic: Int?
        /// 0…1 route progress.
        var progress: Double
        var queuedOffline: Bool
        /// Turn-by-turn for the crew device. nil when the activity has no active route.
        var maneuverSymbol: String? = nil
        var instruction: String? = nil
        var stepDistance: String? = nil
        var remainingKm: Double? = nil
    }

    var caseCode: String
    var conditionTitle: String
    var conditionSymbol: String
    /// Hex RGB of the condition tint, e.g. "F2465A".
    var conditionTintHex: String
    var hospitalName: String
    var patientSummary: String
    var resourceAsk: String
    var incidentStart: Date
}
