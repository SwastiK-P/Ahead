import CoreLocation
import Foundation
import SwiftUI

/// Shared state for every window. Crew and Hospital windows run in the same process, so the
/// pre-alert "network" is this object; in production it would be a WebSocket/HTTPS backend.
@Observable
final class AppModel {
    static let shared = AppModel()

    var hospitals: [Hospital] = MumbaiData.hospitals
    var readiness: [String: Readiness] = [:]
    let live = LiveDataService()
    let routing = RoutingService()
    let crew = CrewSession()
    let activities = LiveActivityCenter()

    /// Crew-side truth for every pre-alert.
    var preAlerts: [PreAlert] = []
    /// What hospitals have actually received (lags behind while the ambulance is offline).
    var delivered: [UUID: PreAlert] = [:]
    var queuedUpdates = 0

    // Demo / scenario controls
    var networkOnline = true { didSet { if networkOnline { flushOutbox() } } }
    var monsoonSimulation = false
    var hourOverride: Int? { didSet { regenerateReadiness() } }
    var simulationSpeed: Double = 8
    /// Hospital shown on the ER Board. nil = follow the latest incoming patient (demo).
    var boardHospitalID: String?

    var manualEdits: Set<String> = []
    var lastReadinessTick: Date = .now

    private var started = false
    private var seed: UInt64 = 2026
    private var rng = SeededRNG(seed: 4242)
    private let simulator = ReadinessSimulator()

    private init() {
        crew.app = self
    }

    // MARK: Lifecycle

    func start() async {
        guard !started else { return }
        started = true
        activities.endAll()
        regenerateReadiness()
        #if DEBUG
        BoardDemoSeed.seed(self)
        #endif

        Task { [weak self] in
            while let self {
                try? await Task.sleep(for: .seconds(12))
                self.tickReadiness()
            }
        }
        Task { [weak self] in
            while let self {
                await self.live.refreshWeather(hotspots: MumbaiData.floodHotspots)
                try? await Task.sleep(for: .seconds(600))
            }
        }
        Task { [weak self] in
            while let self {
                await self.live.refreshTide()
                try? await Task.sleep(for: .seconds(3600))
            }
        }
        Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: .seconds(2))
            let refined = await self.live.verifyHospitals(self.hospitals)
            for i in self.hospitals.indices {
                guard let r = refined[self.hospitals[i].id] else { continue }
                self.hospitals[i].phone = r.phone
                self.hospitals[i].appleVerifiedName = r.name
                // Adopt Apple's coordinate only for entries we flagged as approximate.
                if self.hospitals[i].coordinateSource == .approximate {
                    self.hospitals[i].coordinate = r.coordinate
                }
                self.hospitals[i].coordinateSource = .appleMaps
            }
        }
    }

    // MARK: Time

    var currentHour: Int {
        hourOverride ?? Self.istCalendar.component(.hour, from: .now)
    }

    static let istCalendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return c
    }()

    var clockText: String {
        if let h = hourOverride { return String(format: "%02d:%02d", h, Self.istCalendar.component(.minute, from: .now)) }
        let f = DateFormatter()
        f.timeZone = TimeZone(identifier: "Asia/Kolkata")
        f.dateFormat = "HH:mm"
        return f.string(from: .now)
    }

    // MARK: Readiness (SIMULATED feed + ER board edits)

    func regenerateReadiness() {
        for (i, h) in hospitals.enumerated() where !manualEdits.contains(h.id) {
            readiness[h.id] = simulator.snapshot(for: h, index: i, hour: currentHour, now: .now, seed: seed)
        }
    }

    private func tickReadiness() {
        for h in hospitals where !manualEdits.contains(h.id) {
            guard var r = readiness[h.id] else { continue }
            simulator.tick(&r, hospital: h, hour: currentHour, now: .now, rng: &rng)
            readiness[h.id] = r
        }
        lastReadinessTick = .now
    }

    /// Called by the ER Board when staff change anything.
    func publish(_ r: Readiness, for id: String) {
        var r = r
        r.updatedAt = .now
        r.source = .erBoard
        readiness[id] = r
        manualEdits.insert(id)
    }

    func hospital(_ id: String) -> Hospital? { hospitals.first { $0.id == id } }

    // MARK: Floods (LIVE rain + tide, or SIMULATED monsoon)

    var highTideNow: Bool { (live.tideNow?.height ?? 0) >= 4.3 }

    var activeFloods: [FloodHotspot] {
        if monsoonSimulation { return MumbaiData.floodHotspots.filter { $0.chronic >= 2 } }
        return MumbaiData.floodHotspots.filter { spot in
            let rain = live.hotspotRain[spot.id] ?? 0
            return rain >= 15 || (rain >= 7.5 && highTideNow) || (rain >= 5 && spot.chronic == 3 && highTideNow)
        }
    }

    var rainFactor: Double {
        if monsoonSimulation { return 1.35 }
        let r = live.cityRainMMh ?? 0
        switch r {
        case 15...: return 1.35
        case 5..<15: return 1.15
        case 0.5..<5: return 1.05
        default: return 1
        }
    }

    var floodStatusText: String {
        if monsoonSimulation { return "Monsoon simulation · \(activeFloods.count) spots flooded" }
        if activeFloods.isEmpty { return "No active flooding" }
        return "\(activeFloods.count) spots flooding (live rain\(highTideNow ? " + high tide" : ""))"
    }

    // MARK: Pre-alert hub

    func send(_ alert: PreAlert) {
        var a = alert
        a.log.append(AlertLogEntry(time: .now, text: "Pre-alert created"))
        preAlerts.append(a)
        if networkOnline {
            deliver(a.id)
        } else {
            queuedUpdates += 1
        }
    }

    func updateAlert(_ id: UUID, _ mutate: (inout PreAlert) -> Void) {
        guard let i = preAlerts.firstIndex(where: { $0.id == id }) else { return }
        mutate(&preAlerts[i])
        if networkOnline, delivered[id] != nil {
            delivered[id] = preAlerts[i]
            activities.update(preAlerts[i])
        } else if !networkOnline {
            queuedUpdates += 1
        }
    }

    private func deliver(_ id: UUID) {
        guard let a = preAlerts.first(where: { $0.id == id }) else { return }
        let first = delivered[id] == nil
        delivered[id] = a
        if first { activities.start(a, hospitalName: hospital(a.hospitalID)?.shortName ?? "") }
    }

    private func flushOutbox() {
        for a in preAlerts where a.status.isActive || delivered[a.id] == nil {
            deliver(a.id)
            activities.update(a, force: true)
        }
        queuedUpdates = 0
    }

    /// Hospital-side actions mutate both copies (the hospital is online).
    func hospitalAction(_ id: UUID, log text: String, _ mutate: (inout PreAlert) -> Void) {
        guard let i = preAlerts.firstIndex(where: { $0.id == id }) else { return }
        mutate(&preAlerts[i])
        preAlerts[i].log.append(AlertLogEntry(time: .now, text: text))
        delivered[id] = preAlerts[i]
        activities.update(preAlerts[i], force: true)
        if case .diverted = preAlerts[i].status { activities.end(preAlerts[i]) }
    }

    func markSeen(_ id: UUID) {
        guard let a = delivered[id], a.status == .sent else { return }
        hospitalAction(id, log: "Seen by ER") { $0.status = .seen }
    }

    func accept(_ id: UUID) {
        let bay = ["Resus 1", "Resus 2", "Bay R3", "Cath Bay 1", "Trauma Bay A"].randomElement()!
        hospitalAction(id, log: "Accepted · \(bay) assigned") {
            $0.status = .accepted
            $0.acceptedAt = .now
            $0.bay = bay
        }
    }

    func divert(_ id: UUID, reason: String) {
        hospitalAction(id, log: "Diverted: \(reason)") { $0.status = .diverted(reason) }
    }

    func markArrived(_ id: UUID) {
        guard let i = preAlerts.firstIndex(where: { $0.id == id }) else { return }
        preAlerts[i].status = .arrived
        preAlerts[i].progress = 1
        preAlerts[i].log.append(AlertLogEntry(time: .now, text: "Arrived at hospital"))
        delivered[id] = preAlerts[i]
        activities.end(preAlerts[i])
    }

    // MARK: Family

    /// The case the Family view follows: the newest one that has reached the network.
    /// A family only ever receives what was delivered, so a tunnel delays them as it does the ER.
    var familyAlert: PreAlert? {
        delivered.values.sorted { $0.sentAt > $1.sentAt }.first
    }

    /// An earlier hospital for the same case that diverted, so the family can be told why it changed.
    func familyDivertedFrom(_ alert: PreAlert) -> (hospital: Hospital, reason: String)? {
        for a in delivered.values where a.caseCode == alert.caseCode && a.id != alert.id {
            if case .diverted(let reason) = a.status, let h = hospital(a.hospitalID) { return (h, reason) }
        }
        return nil
    }

    /// A relative tells the ER when they will get there. Goes out like a hospital action: the
    /// relative's phone is online even when the ambulance is not.
    func familyComing(_ id: UUID, at time: Date?) {
        guard let i = preAlerts.firstIndex(where: { $0.id == id }) else { return }
        preAlerts[i].familyArrival = time
        let text = time.map { "Family on the way · about \($0.formatted(date: .omitted, time: .shortened))" } ?? "Family plans changed"
        preAlerts[i].log.append(AlertLogEntry(time: .now, text: text))
        delivered[id] = preAlerts[i]
    }

    // MARK: ER Board

    var boardHospital: Hospital? {
        if let id = boardHospitalID { return hospital(id) }
        if let latest = delivered.values.sorted(by: { $0.sentAt > $1.sentAt }).first { return hospital(latest.hospitalID) }
        return hospital("kem")
    }

    func incoming(for hospitalID: String) -> [PreAlert] {
        delivered.values
            .filter { $0.hospitalID == hospitalID }
            .filter { a in
                switch a.status {
                case .arrived: return Date.now.timeIntervalSince(a.arrival) < 600
                case .diverted: return Date.now.timeIntervalSince(a.sentAt) < 900
                default: return true
                }
            }
            .sorted { $0.arrival < $1.arrival }
    }
}
