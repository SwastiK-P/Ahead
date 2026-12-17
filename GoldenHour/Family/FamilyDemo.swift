import CoreLocation
import Foundation

/// SIMULATED: one whole journey for the Family view, so it can be shown without driving a crew
/// case. The route is a real Apple Maps route, time-compressed like the crew's ambulance, and the
/// ER's responses (seen, accepted) arrive on a script.
@MainActor
enum FamilyDemo {
    private static var task: Task<Void, Never>?

    static func start(_ app: AppModel) {
        task?.cancel()
        task = Task { await run(app) }
    }

    private static func run(_ app: AppModel) async {
        let origin = MumbaiData.incidentPresets[3].coordinate  // Kurla (W)
        guard let hospital = app.hospital("kem") else { return }
        let plan = await app.routing.bestPlan(from: origin, to: hospital.coordinate, floods: app.activeFloods)?.plan
            ?? RoutePlan(coordinates: [origin, hospital.coordinate], appleETA: 900, steps: [], name: "Direct")
        guard !Task.isCancelled else { return }

        let condition = EmergencyCondition.cardiac
        let modifiers = CaseModifiers(age: .elderly, sex: .male)
        let eta = max(240, plan.appleETA)  // scenario seconds
        let id = UUID()
        app.send(PreAlert(
            id: id, caseCode: "GH-\(Int.random(in: 1000...9999))", unit: "108 · MH01 AX 2231", hospitalID: hospital.id,
            condition: condition, modifiers: modifiers, incidentStart: .now.addingTimeInterval(-9 * 60), sentAt: .now,
            vitalsHistory: [condition.defaultVitals], resourceAsks: condition.resourceAsks(modifiers),
            mechanism: condition.mechanismText, treatment: condition.treatmentText,
            etaLow: max(1, Int((eta * 0.85 / 60).rounded())), etaHigh: max(2, Int((eta * 1.25 / 60).rounded())),
            arrival: .now.addingTimeInterval(eta / max(1, app.simulationSpeed)),
            ambulance: origin, heading: plan.smoothedHeading(at: 0), remainingRoute: plan.coordinates, progress: 0))

        let started = Date.now
        var last = Date.now
        var traveled: Double = 0
        while !Task.isCancelled, traveled < plan.distance {
            try? await Task.sleep(for: .milliseconds(400))
            let now = Date.now
            let speed = max(1, app.simulationSpeed)
            traveled = min(plan.distance, traveled + plan.distance / eta * now.timeIntervalSince(last) * speed)
            last = now
            let left = eta * (1 - traveled / max(1, plan.distance)) / speed
            app.updateAlert(id) {
                $0.ambulance = plan.point(at: traveled).coordinate
                $0.heading = plan.smoothedHeading(at: traveled)
                $0.remainingRoute = plan.remainingCoordinates(from: traveled)
                $0.progress = traveled / max(1, plan.distance)
                $0.arrival = now.addingTimeInterval(left)
            }
            // The ER's side of the story, on a script.
            let elapsed = now.timeIntervalSince(started)
            let status = app.preAlerts.first { $0.id == id }?.status
            if elapsed > 4, status == .sent { app.markSeen(id) }
            if elapsed > 11, status == .seen { app.accept(id) }
        }
        if !Task.isCancelled { app.markArrived(id) }
    }
}
