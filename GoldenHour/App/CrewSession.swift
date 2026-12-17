import CoreLocation
import Foundation
import SwiftUI

struct CrewBanner: Identifiable {
    enum Kind {
        case betterOption(Recommendation, savedMinutes: Int, cause: String)
        case diverted(reason: String, next: Recommendation?)
        case escalation(hospitalName: String, phone: String?)
        case info(String)
    }
    let id = UUID()
    let kind: Kind
}

/// Everything the ambulance crew sees and does, from case intake to handover.
@Observable
final class CrewSession {
    enum Phase: Equatable { case intake, ranking, enRoute, arrived }

    @ObservationIgnored weak var app: AppModel?
    private let engine = MatchingEngine()

    var phase: Phase = .intake
    var condition: EmergencyCondition?
    var modifiers = CaseModifiers()
    var incident: CLLocationCoordinate2D = MumbaiData.incidentPresets[0].coordinate
    var incidentName = MumbaiData.incidentPresets[0].name
    var incidentStart: Date?
    var caseCode = "GH-0000"
    let unit = "MH-01 · 108 Unit 14"

    var isSearching = false
    var recommendations: [Recommendation] = []
    var exclusions: [Exclusion] = []
    var selectedID: String?
    var headline: String?
    var searchOrigin: CLLocationCoordinate2D?
    var routedCount = 0

    var chosen: Recommendation?
    var plan: RoutePlan?
    var traveled: CLLocationDistance = 0
    /// Where the drawn route starts. Trails `traveled` a few times a second, because
    /// rebuilding the route overlay every frame is expensive; the puck hides the gap.
    var routeTrim: CLLocationDistance = 0
    var ambulance: CLLocationCoordinate2D = MumbaiData.incidentPresets[0].coordinate
    var heading: Double = 0
    var alertID: UUID?
    var vitals: Vitals = EmergencyCondition.cardiac.defaultVitals
    var vitalsHistory: [Vitals] = []
    var banner: CrewBanner?
    var divertedIDs: Set<String> = []
    var arrivedAt: Date?

    @ObservationIgnored private var moveTask: Task<Void, Never>?
    @ObservationIgnored private var monitorTask: Task<Void, Never>?
    @ObservationIgnored private var searchGeneration = 0
    @ObservationIgnored private var isStarting = false
    /// Hospitals whose "better option" suggestion the crew already declined on this trip.
    @ObservationIgnored private var declinedFor: Set<String> = []
    @ObservationIgnored private var escalated = false
    @ObservationIgnored private var lastHealthCheck = Date.distantPast
    @ObservationIgnored private var lastVitalsDrift = Date.now
    @ObservationIgnored private var rng = SeededRNG(seed: 7)

    // MARK: Derived

    var selected: Recommendation? { recommendations.first { $0.id == selectedID } ?? recommendations.first }

    var alert: PreAlert? { app?.preAlerts.first { $0.id == alertID } }

    var progress: Double { plan.map { $0.distance > 0 ? traveled / $0.distance : 0 } ?? 0 }

    var remainingETA: (low: Int, high: Int) {
        guard let c = chosen else { return (0, 0) }
        let f = max(0, 1 - progress)
        return (max(0, Int((c.eta.p50 * f / 60).rounded())), max(1, Int((c.eta.p90 * f / 60).rounded())))
    }

    var currentStep: RouteStep? {
        guard let plan, !plan.steps.isEmpty else { return nil }
        let i = plan.currentStepIndex(at: traveled)
        return plan.steps[min(i + 1, plan.steps.count - 1)]
    }

    /// The manoeuvre after the current one, shown as "Then …".
    var followingStep: RouteStep? {
        guard let plan, plan.steps.count > 1 else { return nil }
        let i = plan.currentStepIndex(at: traveled) + 2
        return i < plan.steps.count ? plan.steps[i] : nil
    }

    var remainingDistance: CLLocationDistance { max(0, (plan?.distance ?? 0) - traveled) }

    /// Guidance for the Live Activity while driving.
    var navigationSnapshot: NavigationSnapshot? {
        guard phase == .enRoute, let id = alertID else { return nil }
        let instruction = currentStep?.instruction ?? "Head to \(chosen?.hospital.shortName ?? "the hospital")"
        return NavigationSnapshot(alertID: id, maneuverSymbol: Maneuver.symbol(for: instruction), instruction: instruction,
                                  stepDistance: Maneuver.distanceText(distanceToNextStep), remainingKm: remainingDistance / 1000)
    }

    var distanceToNextStep: CLLocationDistance {
        guard let step = currentStep else { return 0 }
        return max(0, step.startDistance - traveled)
    }

    // MARK: Intake

    func choose(_ c: EmergencyCondition) {
        withAnimation(.snappy) {
            condition = c
            if incidentStart == nil { incidentStart = .now }
            if caseCode == "GH-0000" { caseCode = "GH-\(Int.random(in: 1000...9999))" }
            vitals = c.defaultVitals
            vitalsHistory = [c.defaultVitals]
        }
    }

    func setIncident(_ coordinate: CLLocationCoordinate2D, name: String) {
        incident = coordinate
        incidentName = name
        ambulance = coordinate
    }

    func apply(_ s: DemoScenario) {
        reset()
        app?.monsoonSimulation = s.monsoon
        app?.hourOverride = s.hour
        setIncident(s.location, name: s.detail.components(separatedBy: " · ").first ?? "Scenario")
        modifiers = s.modifiers
        choose(s.condition)
    }

    func reset() {
        moveTask?.cancel()
        moveTask = nil
        monitorTask?.cancel()
        monitorTask = nil
        declinedFor = []
        searchGeneration += 1
        isSearching = false
        if let id = alertID, let a = alert, a.status.isActive { app?.divert(id, reason: "Case cancelled by crew") }
        phase = .intake
        condition = nil
        modifiers = CaseModifiers()
        incidentStart = nil
        caseCode = "GH-0000"
        recommendations = []
        exclusions = []
        selectedID = nil
        headline = nil
        chosen = nil
        plan = nil
        traveled = 0
        routeTrim = 0
        ambulance = incident
        alertID = nil
        banner = nil
        divertedIDs = []
        arrivedAt = nil
        escalated = false
    }

    private func context(origin: CLLocationCoordinate2D) -> MatchingEngine.Context? {
        guard let app, let condition else { return nil }
        return MatchingEngine.Context(condition: condition, modifiers: modifiers, origin: origin, now: .now,
                                      hour: app.currentHour, readiness: app.readiness, activeFloods: app.activeFloods,
                                      rainFactor: app.rainFactor, excludedIDs: divertedIDs)
    }

    // MARK: Ranking

    /// Screens every hospital, routes the most promising six with Apple Maps, and ranks them.
    func findHospitals(from origin: CLLocationCoordinate2D? = nil) async {
        guard let app, let ctx = context(origin: origin ?? incident) else { return }
        if origin == nil && isSearching { return }
        searchGeneration += 1
        let generation = searchGeneration
        isSearching = true
        defer { if generation == searchGeneration { isSearching = false } }
        searchOrigin = ctx.origin
        if phase == .intake { withAnimation(.smooth) { phase = .ranking } }

        let (candidates, excl) = engine.screen(app.hospitals, ctx: ctx)
        let top = Array(candidates.prefix(6))
        let floods = ctx.activeFloods
        var routed: [String: (RoutePlan, [FloodHotspot])] = [:]
        await withTaskGroup(of: (String, (plan: RoutePlan, avoided: [FloodHotspot])?).self) { group in
            for c in top {
                let dest = c.hospital.coordinate
                let id = c.hospital.id
                group.addTask { (id, await self.app?.routing.bestPlan(from: ctx.origin, to: dest, floods: floods)) }
            }
            for await (id, result) in group { if let r = result { routed[id] = (r.plan, r.avoided) } }
        }
        // A newer search (or a reset) started while this one was routing: drop these results.
        guard generation == searchGeneration else { return }
        routedCount = routed.count

        var recs: [Recommendation] = top.map { c in
            if let (plan, avoided) = routed[c.hospital.id] {
                let adj = MatchingEngine.adjust(appleSeconds: plan.appleETA, distance: plan.distance, hour: ctx.hour,
                                                rainFactor: ctx.rainFactor, floodHits: plan.floodHits)
                let eta = ETAEstimate(p50: adj.p50, p90: adj.p90, distance: plan.distance, source: .appleMaps,
                                      floodHits: plan.floodHits, avoidedFloods: avoided, viaDetour: plan.viaDetour)
                return engine.finalize(c, eta: eta, route: plan, ctx: ctx)
            }
            return engine.finalize(c, eta: c.estimate, route: nil, ctx: ctx)
        }
        recs.sort { $0.score < $1.score }

        let bestKm = recs.first.map { $0.hospital.location.distance(from: CLLocation(latitude: ctx.origin.latitude, longitude: ctx.origin.longitude)) / 1000 } ?? 99
        withAnimation(.smooth(duration: 0.5)) {
            recommendations = Array(recs.prefix(5))
            exclusions = Array(excl.filter { $0.straightLineKm < bestKm + 0.5 }.prefix(4))
            selectedID = recommendations.first?.id
            headline = makeHeadline(recs: recs, exclusions: excl)
        }
    }

    private func makeHeadline(recs: [Recommendation], exclusions: [Exclusion]) -> String? {
        guard let best = recs.first else { return "No hospital can confirm readiness — call dispatch." }
        if let nearestRec = recs.min(by: { $0.eta.p50 < $1.eta.p50 }), nearestRec.id != best.id {
            let saved = Int((nearestRec.timeToTreatment + nearestRec.riskMinutes - best.timeToTreatment - best.riskMinutes).rounded())
            if saved > 0 { return "\(best.hospital.shortName) beats the closest option (\(nearestRec.hospital.shortName)) by ~\(saved) min to treatment." }
        }
        return "\(best.hospital.shortName) is both close and ready."
    }

    // MARK: Go

    func go(to rec: Recommendation) async {
        guard let app, let condition, let start = incidentStart, !isStarting else { return }
        isStarting = true
        defer { isStarting = false }
        var plan = rec.route
        if plan == nil {
            plan = await app.routing.bestPlan(from: searchOrigin ?? incident, to: rec.hospital.coordinate, floods: app.activeFloods)?.plan
        }
        // The crew may have reset the case while Apple Maps was routing.
        guard self.condition != nil, incidentStart == start else { return }
        let route = plan ?? RoutePlan(coordinates: [searchOrigin ?? incident, rec.hospital.coordinate], appleETA: rec.eta.p50, steps: [], name: "Direct")
        let origin = searchOrigin ?? incident

        chosen = rec
        self.plan = route
        traveled = 0
        routeTrim = 0
        ambulance = origin
        heading = route.smoothedHeading(at: 0)
        escalated = false
        banner = nil
        lastHealthCheck = .now

        let id = UUID()
        let alert = PreAlert(
            id: id, caseCode: caseCode, unit: unit, hospitalID: rec.hospital.id, condition: condition, modifiers: modifiers,
            incidentStart: start, sentAt: .now, vitalsHistory: vitalsHistory.isEmpty ? [vitals] : vitalsHistory,
            resourceAsks: condition.resourceAsks(modifiers), mechanism: condition.mechanismText, treatment: condition.treatmentText,
            etaLow: rec.eta.lowMinutes, etaHigh: rec.eta.highMinutes, arrival: .now.addingTimeInterval(rec.eta.p50 / max(1, app.simulationSpeed)),
            ambulance: origin, heading: 0, remainingRoute: route.coordinates, progress: 0)
        app.send(alert)
        alertID = id
        withAnimation(.smooth(duration: 0.6)) { phase = .enRoute }
        startMoving()
    }

    /// SIMULATED ambulance movement along the real Apple Maps route, time-compressed.
    private func startMoving() {
        moveTask?.cancel()
        monitorTask?.cancel()
        monitorTask = nil
        moveTask = Task { [weak self] in
            var lastAlertPush = Date.distantPast
            var lastTick = ContinuousClock.now
            while !Task.isCancelled {
                // ~60 Hz, advanced by real elapsed time, so the puck and camera move continuously.
                try? await Task.sleep(for: .milliseconds(16))
                let now = ContinuousClock.now
                let dt = min(0.1, Double((now - lastTick).components.attoseconds) / 1e18 + Double((now - lastTick).components.seconds))
                lastTick = now
                guard let self, let app = self.app, let plan = self.plan, let chosen = self.chosen else { return }
                let speed = plan.distance / max(60, chosen.eta.p50)  // m/s in scenario time
                self.traveled = min(plan.distance, self.traveled + speed * dt * app.simulationSpeed)
                self.ambulance = plan.point(at: self.traveled).coordinate
                // Ease toward the look-ahead heading (time-based, ~0.25 s to settle) so turns are smooth.
                let target = plan.smoothedHeading(at: self.traveled)
                let delta = (target - self.heading + 540).truncatingRemainder(dividingBy: 360) - 180
                let k = 1 - exp(-dt / 0.25)
                if abs(delta) > 0.05 { self.heading = (self.heading + delta * k + 360).truncatingRemainder(dividingBy: 360) }

                if self.traveled - self.routeTrim > 12 || self.traveled >= plan.distance - 1 { self.routeTrim = self.traveled }

                if Date.now.timeIntervalSince(lastVitalsDrift) > 15 { driftVitals() }

                if Date.now.timeIntervalSince(lastAlertPush) > 1.0, let id = self.alertID {
                    lastAlertPush = .now
                    let eta = self.remainingETA
                    let realSecondsLeft = chosen.eta.p50 * (1 - self.progress) / max(1, app.simulationSpeed)
                    let remaining = plan.remainingCoordinates(from: self.traveled)
                    let heading = self.heading, amb = self.ambulance, prog = self.progress, hist = self.vitalsHistory
                    app.activities.navigation = self.navigationSnapshot
                    app.updateAlert(id) {
                        $0.etaLow = eta.low
                        $0.etaHigh = eta.high
                        $0.arrival = .now.addingTimeInterval(realSecondsLeft)
                        $0.ambulance = amb
                        $0.heading = heading
                        $0.remainingRoute = remaining
                        $0.progress = prog
                        $0.vitalsHistory = hist
                    }
                }

                // Watch the destination without stalling the ambulance while Apple Maps re-routes.
                if self.monitorTask == nil {
                    self.monitorTask = Task { [weak self] in
                        await self?.monitorDestination()
                        self?.monitorTask = nil
                    }
                }

                if self.traveled >= plan.distance - 1 {
                    self.arrive()
                    return
                }
            }
        }
    }

    private func driftVitals() {
        lastVitalsDrift = .now
        var v = vitals
        v.hr = max(40, min(170, v.hr + rng.int(-4...4)))
        v.sys = max(70, min(210, v.sys + rng.int(-4...3)))
        v.spo2 = max(80, min(100, v.spo2 + rng.int(-1...1)))
        v.time = .now
        vitals = v
        vitalsHistory.append(v)
        if vitalsHistory.count > 40 { vitalsHistory.removeFirst() }
    }

    func setVitals(_ v: Vitals) {
        var v = v
        v.time = .now
        vitals = v
        vitalsHistory.append(v)
        if let id = alertID { app?.updateAlert(id) { $0.vitalsHistory = self.vitalsHistory } }
    }

    /// Watches the destination while en route: diversion, readiness drop, no acknowledgement.
    private func monitorDestination() async {
        guard let app, let chosen, let alert, banner == nil, phase == .enRoute else { return }
        let tripID = alert.id
        /// True while the crew is still driving the same trip this check started on.
        func stillCurrent() -> Bool { !Task.isCancelled && phase == .enRoute && alertID == tripID && banner == nil }

        if case .diverted(let reason) = alert.status {
            divertedIDs.insert(chosen.hospital.id)
            await findHospitals(from: ambulance)
            guard stillCurrent() else { return }
            withAnimation(.bouncy) { banner = CrewBanner(kind: .diverted(reason: reason, next: recommendations.first)) }
            return
        }

        if !escalated, alert.status == .sent || alert.status == .seen,
           Date.now.timeIntervalSince(alert.sentAt) > 90 {
            escalated = true
            withAnimation(.bouncy) { banner = CrewBanner(kind: .escalation(hospitalName: chosen.hospital.shortName, phone: chosen.hospital.phone)) }
            return
        }

        // Every 4 s: has the destination's readiness collapsed?
        guard !declinedFor.contains(chosen.hospital.id),
              Date.now.timeIntervalSince(lastHealthCheck) > 4, let ctx = context(origin: ambulance) else { return }
        lastHealthCheck = .now
        let r = app.readiness[chosen.hospital.id] ?? Readiness()
        let age = Date.now.timeIntervalSince(r.updatedAt) / 60
        let checks = ctx.condition.required(ctx.modifiers).map { engine.check($0, hospital: chosen.hospital, readiness: r, ctx: ctx, ageMinutes: age) }
        let blocker = checks.first { $0.status == .unavailable && $0.confidence > 0.5 }
        guard blocker != nil || (r.diverting && age < 45) else { return }
        let cause = blocker.map { "\(chosen.hospital.shortName): \($0.detail.lowercased())" } ?? "\(chosen.hospital.shortName) went on diversion"
        var ctx2 = ctx
        ctx2.excludedIDs.insert(chosen.hospital.id)
        let previous = recommendations
        divertedIDs.insert(chosen.hospital.id)
        await findHospitals(from: ambulance)
        divertedIDs.remove(chosen.hospital.id)
        guard stillCurrent() else { return }
        guard let next = recommendations.first(where: { $0.id != chosen.id }) else {
            recommendations = previous
            // Nothing better to offer: don't hammer Apple Maps every few seconds.
            lastHealthCheck = .now.addingTimeInterval(30)
            return
        }
        let remainingNow = Double(remainingETA.low) + chosen.doorToTreatment + 40
        let saved = max(1, Int((remainingNow - next.timeToTreatment).rounded()))
        withAnimation(.bouncy) { banner = CrewBanner(kind: .betterOption(next, savedMinutes: saved, cause: cause)) }
    }

    func switchTo(_ rec: Recommendation) async {
        guard let app else { return }
        if let id = alertID, let a = alert, a.status.isActive {
            app.hospitalAction(id, log: "Crew re-routed to \(rec.hospital.shortName)") { $0.status = .diverted("Crew re-routed") }
        }
        banner = nil
        searchOrigin = ambulance
        await go(to: rec)
    }

    func dismissBanner() {
        // "Keep" means keep: don't offer the same switch again for this destination.
        if case .betterOption = banner?.kind, let id = chosen?.hospital.id { declinedFor.insert(id) }
        withAnimation(.smooth) { banner = nil }
    }

    /// Stops the ambulance and returns to the ranked list from its current position.
    func rerankFromHere() async {
        moveTask?.cancel()
        moveTask = nil
        monitorTask?.cancel()
        monitorTask = nil
        searchOrigin = ambulance
        await findHospitals(from: ambulance)
        withAnimation(.smooth) { phase = .ranking }
    }

    private func arrive() {
        monitorTask?.cancel()
        monitorTask = nil
        guard let id = alertID, phase == .enRoute else { return }
        app?.markArrived(id)
        arrivedAt = .now
        withAnimation(.smooth(duration: 0.6)) { phase = .arrived }
    }

    /// "No capacity on arrival": report it (lowers that hospital's readiness for everyone)
    /// and immediately rank the next hospital from the current position.
    func turnedAway() async {
        guard let app, let chosen, let condition else { return }
        if var r = app.readiness[chosen.hospital.id] {
            r.crewTurnedAway.formUnion(condition.required(modifiers))
            r.updatedAt = .now
            r.source = .crewReport
            app.readiness[chosen.hospital.id] = r
        }
        divertedIDs.insert(chosen.hospital.id)
        await rerankFromHere()
    }
}
