#if DEBUG
import CoreLocation
import Foundation

/// Debug-only: launch with `-demoBoard` to open straight on the ER Board with two incoming
/// patients for KEM, so the board can be designed and checked without driving a crew case.
enum BoardDemoSeed {
    static var enabled: Bool { ProcessInfo.processInfo.arguments.contains("-demoBoard") }

    @MainActor
    static func seed(_ app: AppModel) {
        guard enabled, app.preAlerts.isEmpty else { return }
        app.boardHospitalID = "kem"
        let c = CLLocationCoordinate2D.init(latitude:longitude:)

        let cardiacRoute = [c(19.0330, 72.8530), c(19.0290, 72.8505), c(19.0235, 72.8470),
                            c(19.0170, 72.8440), c(19.0100, 72.8430), c(19.0040, 72.8425), c(19.00155, 72.84218)]
        let traumaRoute = [c(18.9790, 72.8330), c(18.9850, 72.8360), c(18.9905, 72.8385),
                           c(18.9960, 72.8405), c(19.00155, 72.84218)]

        func history(_ base: Vitals, drift: Int) -> [Vitals] {
            (0..<12).map { i in
                var v = base
                v.hr += (i * drift) / 6 + (i % 3) - 1
                v.sys -= i * drift / 8
                v.spo2 -= i % 4 == 0 ? 1 : 0
                v.time = .now.addingTimeInterval(Double(i - 12) * 30)
                return v
            }
        }

        var cardiac = PreAlert(
            id: UUID(), caseCode: "MH-0412", unit: "108 · MH01 AX 2231", hospitalID: "kem",
            condition: .cardiac, modifiers: CaseModifiers(age: .elderly, sex: .male),
            incidentStart: .now.addingTimeInterval(-17 * 60), sentAt: .now.addingTimeInterval(-40),
            vitalsHistory: history(Vitals(hr: 118, sys: 102, dia: 64, spo2: 93, rr: 22, gcs: 15), drift: 3),
            resourceAsks: EmergencyCondition.cardiac.resourceAsks(CaseModifiers(age: .elderly)),
            mechanism: EmergencyCondition.cardiac.mechanismText, treatment: EmergencyCondition.cardiac.treatmentText,
            etaLow: 7, etaHigh: 11, arrival: .now.addingTimeInterval(8 * 60 + 20),
            ambulance: cardiacRoute[1], heading: 200, remainingRoute: Array(cardiacRoute.dropFirst()), progress: 0.38)
        cardiac.status = .sent

        var trauma = PreAlert(
            id: UUID(), caseCode: "MH-0409", unit: "108 · MH01 AX 1877", hospitalID: "kem",
            condition: .trauma, modifiers: CaseModifiers(age: .adult, sex: .female, headInjury: true, severeBleeding: true),
            incidentStart: .now.addingTimeInterval(-26 * 60), sentAt: .now.addingTimeInterval(-9 * 60),
            vitalsHistory: history(Vitals(hr: 136, sys: 86, dia: 52, spo2: 89, rr: 28, gcs: 11), drift: 2),
            resourceAsks: EmergencyCondition.trauma.resourceAsks(CaseModifiers(headInjury: true, severeBleeding: true)),
            mechanism: "Two-wheeler collision, thrown ~5 m", treatment: EmergencyCondition.trauma.treatmentText,
            etaLow: 3, etaHigh: 6, arrival: .now.addingTimeInterval(4 * 60 + 5),
            ambulance: traumaRoute[2], heading: 20, remainingRoute: Array(traumaRoute.dropFirst(2)), progress: 0.71)
        trauma.status = .accepted
        trauma.bay = "Trauma Bay A"
        trauma.acceptedAt = .now.addingTimeInterval(-6 * 60)

        app.send(trauma)
        app.send(cardiac)
    }
}
#endif
