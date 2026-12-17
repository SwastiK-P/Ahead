import ActivityKit
import Foundation

/// Starts and updates the "Incoming patient" Live Activity (Lock Screen on iPad).
/// Turn-by-turn for the Live Activity, read from the crew session at each update.
struct NavigationSnapshot {
    var alertID: UUID
    var maneuverSymbol: String
    var instruction: String
    var stepDistance: String
    var remainingKm: Double
}

final class LiveActivityCenter {
    /// Current guidance, so the Lock Screen and Dynamic Island show the next turn.
    /// Set by the crew session while driving.
    var navigation: NavigationSnapshot?
    private var activities: [UUID: Activity<PreAlertAttributes>] = [:]
    private var lastPush: [UUID: Date] = [:]
    private(set) var lastError: String?

    var enabled: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    func start(_ alert: PreAlert, hospitalName: String) {
        guard enabled, activities[alert.id] == nil else { return }
        let attrs = PreAlertAttributes(
            caseCode: alert.caseCode,
            conditionTitle: alert.condition.title,
            conditionSymbol: alert.condition.symbol,
            conditionTintHex: alert.condition.tintHex,
            hospitalName: hospitalName,
            patientSummary: alert.patientSummary,
            resourceAsk: alert.resourceAsks.first ?? "",
            incidentStart: alert.incidentStart)
        do {
            let act = try Activity.request(attributes: attrs,
                                           content: .init(state: state(alert), staleDate: alert.arrival.addingTimeInterval(600)),
                                           pushType: nil)
            activities[alert.id] = act
            lastPush[alert.id] = .now
        } catch {
            lastError = error.localizedDescription
        }
    }

    func update(_ alert: PreAlert, force: Bool = false) {
        guard let act = activities[alert.id] else { return }
        if !force, let last = lastPush[alert.id], Date.now.timeIntervalSince(last) < 2 { return }
        lastPush[alert.id] = .now
        let content = ActivityContent(state: state(alert), staleDate: alert.arrival.addingTimeInterval(600))
        let actID = act.id
        Task { await Self.push(actID, content) }
    }

    func end(_ alert: PreAlert) {
        guard let act = activities[alert.id] else { return }
        let content = ActivityContent(state: state(alert), staleDate: nil)
        activities[alert.id] = nil
        let actID = act.id
        Task { await Self.finish(actID, content, after: 15 * 60) }
    }

    func endAll() {
        for act in Activity<PreAlertAttributes>.activities {
            let actID = act.id
            Task { await Self.finish(actID, nil, after: 0) }
        }
        activities.removeAll()
    }

    @concurrent nonisolated private static func push(_ id: String, _ content: ActivityContent<PreAlertAttributes.ContentState>) async {
        for a in Activity<PreAlertAttributes>.activities where a.id == id { await a.update(content) }
    }

    @concurrent nonisolated private static func finish(_ id: String, _ content: ActivityContent<PreAlertAttributes.ContentState>?, after seconds: Double) async {
        for a in Activity<PreAlertAttributes>.activities where a.id == id {
            await a.end(content, dismissalPolicy: seconds > 0 ? .after(.now.addingTimeInterval(seconds)) : .immediate)
        }
    }

    private func state(_ a: PreAlert) -> PreAlertAttributes.ContentState {
        var text = a.status.label
        if case .accepted = a.status, let bay = a.bay { text = "Accepted · \(bay) ready" }
        var s = PreAlertAttributes.ContentState(
            etaLow: a.etaLow, etaHigh: a.etaHigh, arrival: a.arrival, stage: a.status.stage,
            statusText: text, heartRate: a.vitals.hr, spo2: a.vitals.spo2, systolic: a.vitals.sys,
            progress: a.progress, queuedOffline: false)
        if a.status.isActive, let nav = navigation, nav.alertID == a.id {
            s.maneuverSymbol = nav.maneuverSymbol
            s.instruction = nav.instruction
            s.stepDistance = nav.stepDistance
            s.remainingKm = nav.remainingKm
        }
        return s
    }
}
