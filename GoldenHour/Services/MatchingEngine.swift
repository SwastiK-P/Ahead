import CoreLocation
import Foundation

// MARK: - Output types

enum CapStatus: Int, Comparable {
    case unavailable, unknown, limited, ready
    static func < (a: CapStatus, b: CapStatus) -> Bool { a.rawValue < b.rawValue }
}

struct CapabilityCheck: Identifiable, Hashable {
    var id: Capability { cap }
    let cap: Capability
    let status: CapStatus
    /// Probability (0…1) that it will actually be available on arrival.
    let probability: Double
    /// Confidence (0…1) in the underlying report, from freshness decay.
    let confidence: Double
    let detail: String
}

struct Reason: Identifiable, Hashable {
    enum Kind { case good, warning, bad, info }
    let id = UUID()
    let symbol: String
    let text: String
    let kind: Kind
}

struct ETAEstimate: Hashable {
    enum Source: String { case appleMaps = "Apple Maps", estimated = "Estimated" }
    var p50: TimeInterval
    var p90: TimeInterval
    var distance: CLLocationDistance
    var source: Source
    var floodHits: [FloodHotspot] = []
    var avoidedFloods: [FloodHotspot] = []
    var viaDetour = false

    var lowMinutes: Int { max(1, Int((p50 / 60).rounded())) }
    var highMinutes: Int { max(lowMinutes + 1, Int((p90 / 60).rounded())) }
    var p75: TimeInterval { p50 + 0.5 * (p90 - p50) }
}

struct Recommendation: Identifiable {
    var id: String { hospital.id }
    let hospital: Hospital
    let checks: [CapabilityCheck]
    let readinessProbability: Double
    let confidence: Double
    let reportAgeMinutes: Double
    let source: ReadinessSource
    var eta: ETAEstimate
    /// Minutes from door to definitive treatment.
    let doorToTreatment: Double
    let waitForResource: Double
    /// (1 − R) × re-transfer penalty, in minutes.
    let riskMinutes: Double
    let softAdjustment: Double
    var score: Double
    var reasons: [Reason]
    var route: RoutePlan?

    var timeToTreatment: Double { eta.p50 / 60 + doorToTreatment }
    var isUnverified: Bool { confidence < 0.35 }
}

struct Exclusion: Identifiable {
    var id: String { hospital.id }
    let hospital: Hospital
    let reason: String
    let symbol: String
    let straightLineKm: Double
    let isLive: Bool  // excluded because of live status (vs never offers the service)
}

// MARK: - Engine

/// The hospital-matching brain. Pure logic: no UI, no networking, fully deterministic for a
/// given input — so it is easy to unit test and to port to other cities (City Packs).
///
/// 1. FILTER  — drop hospitals that do not offer what this condition needs.
/// 2. CHECK   — for each requirement, estimate P(available on arrival) from the live
///              report, discounted by how old the report is (freshness decay).
/// 3. SCORE   — expected minutes until treatment:
///              ETA(p75) + door-to-treatment(load) + (1 − P(ready)) × re-transfer penalty.
/// 4. EXPLAIN — plain-language reasons for every rank.
struct MatchingEngine {

    struct Context {
        var condition: EmergencyCondition
        var modifiers: CaseModifiers
        var origin: CLLocationCoordinate2D
        var now: Date
        var hour: Int
        var readiness: [String: Readiness]
        var activeFloods: [FloodHotspot]
        var rainFactor: Double  // 1 = dry
        var excludedIDs: Set<String> = []
    }

    struct Candidate {
        let hospital: Hospital
        let checks: [CapabilityCheck]
        let probability: Double
        let confidence: Double
        let ageMinutes: Double
        let estimate: ETAEstimate
        var prelimScore: Double
    }

    // MARK: Step 1 + 2: screen

    func screen(_ hospitals: [Hospital], ctx: Context) -> (candidates: [Candidate], exclusions: [Exclusion]) {
        let required = ctx.condition.required(ctx.modifiers)
        var candidates: [Candidate] = []
        var exclusions: [Exclusion] = []

        for h in hospitals {
            let km = h.location.distance(from: CLLocation(latitude: ctx.origin.latitude, longitude: ctx.origin.longitude)) / 1000
            if ctx.excludedIDs.contains(h.id) {
                exclusions.append(Exclusion(hospital: h, reason: "Diverted this patient", symbol: "arrow.uturn.right", straightLineKm: km, isLive: true))
                continue
            }
            if let missing = required.first(where: { !h.capabilities.contains($0) }) {
                exclusions.append(Exclusion(hospital: h, reason: "No \(missing.title.lowercased())", symbol: missing.symbol, straightLineKm: km, isLive: false))
                continue
            }
            let r = ctx.readiness[h.id] ?? Readiness()
            let age = max(0, ctx.now.timeIntervalSince(r.updatedAt) / 60)

            if r.diverting && age < 45 {
                exclusions.append(Exclusion(hospital: h, reason: "On diversion · ER saturated", symbol: "exclamationmark.octagon", straightLineKm: km, isLive: true))
                continue
            }

            let checks = required.map { check($0, hospital: h, readiness: r, ctx: ctx, ageMinutes: age) }
            // A requirement that is confidently unavailable right now → not ready.
            if let blocker = checks.first(where: { $0.status == .unavailable && $0.confidence > 0.5 }) {
                exclusions.append(Exclusion(hospital: h, reason: blocker.detail, symbol: blocker.cap.symbol, straightLineKm: km, isLive: true))
                continue
            }
            let p = checks.reduce(1.0) { $0 * $1.probability }
            let conf = checks.map(\.confidence).min() ?? 1
            let est = Self.estimate(from: ctx.origin, to: h.coordinate, hour: ctx.hour, rainFactor: ctx.rainFactor, floods: ctx.activeFloods)
            var c = Candidate(hospital: h, checks: checks, probability: p, confidence: conf, ageMinutes: age, estimate: est, prelimScore: 0)
            c.prelimScore = score(c, eta: est, readiness: r, ctx: ctx).score
            candidates.append(c)
        }
        candidates.sort { $0.prelimScore < $1.prelimScore }
        exclusions.sort { $0.straightLineKm < $1.straightLineKm }
        return (candidates, exclusions)
    }

    // MARK: Step 2 detail: one requirement

    func check(_ cap: Capability, hospital h: Hospital, readiness r: Readiness, ctx: Context, ageMinutes age: Double) -> CapabilityCheck {
        let confidence = exp(-age / cap.freshnessTau)
        let prior = ReadinessSimulator.prior(cap, hospital: h, hour: ctx.hour)
        let night = ReadinessSimulator.isNight(ctx.hour)

        // What did the last report say?
        var reported: Bool
        var limited = false
        var detail: String
        switch cap {
        case .cathLab:
            switch r.cathLab {
            case .ready: reported = true; detail = "Cath lab ready"
            case .busy:
                reported = true; limited = true
                if let t = r.cathLabFreeAt { detail = "In use · free ~\(t.formatted(date: .omitted, time: .shortened))" } else { detail = "In use" }
            case .offline: reported = false; detail = night ? "No cath lab team tonight" : "Cath lab not staffed"
            }
        case .cardiology, .neurology, .neurosurgery, .traumaTeam, .obgyn, .paediatrics:
            reported = r.onDuty.contains(cap)
            detail = reported ? "\(cap.title) on duty" : "\(cap.title) not on duty\(night ? " tonight" : "")"
        case .icu, .iccu, .nicu, .picu, .burnsUnit, .ventilator:
            let b: BedCount = switch cap {
            case .icu: r.icu
            case .iccu: r.iccu
            case .nicu: r.nicu
            case .picu: r.picu
            case .burnsUnit: r.burns
            default: r.ventilators
            }
            reported = b.free > 0
            limited = b.free == 1
            detail = b.free > 0 ? "\(cap.short) \(b.free) free" : "No \(cap.short) \(cap == .ventilator ? "free" : "bed free")"
        case .ct:
            reported = r.ctUp; detail = r.ctUp ? "CT working" : "CT down"
        case .emergencyOT:
            reported = r.otFree > 0; limited = r.otFree == 1
            detail = r.otFree > 0 ? "OT \(r.otFree) free" : "No OT free"
        case .bloodBank:
            let oNeg = r.blood[.oNeg] ?? 0
            if ctx.modifiers.severeBleeding || ctx.condition == .trauma {
                // O− is ideal for un-cross-matched transfusion, but O+ is used in emergencies,
                // so zero O− makes the blood bank "limited", not unavailable.
                reported = r.totalBlood > 6
                limited = oNeg == 0
                detail = !reported ? "Blood stock low" : (oNeg == 0 ? "Blood \(r.totalBlood) u · no O−" : "Blood \(r.totalBlood) u · O− \(oNeg)")
            } else {
                reported = r.totalBlood > 4
                detail = reported ? "Blood \(r.totalBlood) units" : "Blood stock low"
            }
        case .antiVenom:
            reported = r.antiVenomVials > 0; limited = (1...9).contains(r.antiVenomVials)
            detail = reported ? "ASV \(r.antiVenomVials) vials" : "ASV out of stock"
        case .mri, .thrombolysis:
            reported = true; detail = cap == .mri ? "MRI available" : "Thrombolysis available"
        }
        if r.crewTurnedAway.contains(cap) { reported = false; detail = "Crew turned away · \(cap.short)" }

        let observed = reported ? (limited ? 0.8 : 0.96) : 0.04
        let p = confidence * observed + (1 - confidence) * prior

        let status: CapStatus
        if confidence < 0.3 { status = .unknown }
        else if !reported { status = .unavailable }
        else if limited { status = .limited }
        else { status = .ready }

        return CapabilityCheck(cap: cap, status: status, probability: p, confidence: confidence, detail: detail)
    }

    // MARK: Step 3: score

    func score(_ c: Candidate, eta: ETAEstimate, readiness r: Readiness, ctx: Context)
        -> (score: Double, d2t: Double, wait: Double, risk: Double, soft: Double) {
        let arrival = ctx.now.addingTimeInterval(eta.p50)
        var wait = 0.0
        if ctx.condition == .cardiac, r.cathLab == .busy, let t = r.cathLabFreeAt {
            wait = max(0, t.timeIntervalSince(arrival) / 60)
        }
        let d2t = ctx.condition.baseDoorToTreatment * r.erLoad.factor + wait
        let risk = (1 - c.probability) * ctx.condition.retransferPenalty

        var soft = 0.0
        for cap in ctx.condition.preferred where c.hospital.capabilities.contains(cap) { soft -= 0.75 }
        if ctx.modifiers.preferGovernment {
            if c.hospital.ownership.isGovernment { soft -= 6 } else if c.hospital.schemes { soft -= 3 }
        }
        let total = eta.p75 / 60 + d2t + risk + soft
        return (total, d2t, wait, risk, soft)
    }

    func finalize(_ c: Candidate, eta: ETAEstimate, route: RoutePlan?, ctx: Context) -> Recommendation {
        let r = ctx.readiness[c.hospital.id] ?? Readiness()
        let s = score(c, eta: eta, readiness: r, ctx: ctx)
        var rec = Recommendation(
            hospital: c.hospital, checks: c.checks, readinessProbability: c.probability,
            confidence: c.confidence, reportAgeMinutes: c.ageMinutes, source: r.source, eta: eta,
            doorToTreatment: s.d2t, waitForResource: s.wait, riskMinutes: s.risk, softAdjustment: s.soft,
            score: s.score, reasons: [], route: route)
        rec.reasons = explain(rec, readiness: r, ctx: ctx)
        return rec
    }

    // MARK: Step 4: explain

    func explain(_ rec: Recommendation, readiness r: Readiness, ctx: Context) -> [Reason] {
        var out: [Reason] = []
        let ready = rec.checks.filter { $0.status == .ready }
        if !ready.isEmpty {
            out.append(Reason(symbol: "checkmark.seal.fill", text: ready.prefix(3).map(\.detail).joined(separator: " · "), kind: .good))
        }
        for c in rec.checks where c.status == .limited {
            out.append(Reason(symbol: "exclamationmark.triangle.fill", text: c.detail, kind: .warning))
        }
        if rec.isUnverified {
            out.append(Reason(symbol: "questionmark.circle.fill",
                              text: "Unverified — last report \(Self.ageText(rec.reportAgeMinutes)) ago. Call ahead.", kind: .warning))
        } else {
            out.append(Reason(symbol: "dot.radiowaves.left.and.right",
                              text: "Updated \(Self.ageText(rec.reportAgeMinutes)) ago · \(rec.source.rawValue)", kind: .info))
        }
        if r.erLoad >= .busy {
            out.append(Reason(symbol: "person.3.fill",
                              text: "ER \(r.erLoad.label.lowercased()) → +\(Int((rec.doorToTreatment - ctx.condition.baseDoorToTreatment).rounded())) min to treatment",
                              kind: .warning))
        }
        if rec.waitForResource > 1 {
            out.append(Reason(symbol: "clock.badge.exclamationmark", text: "Waits ~\(Int(rec.waitForResource)) min for cath lab", kind: .warning))
        }
        if !rec.eta.avoidedFloods.isEmpty {
            out.append(Reason(symbol: "water.waves", text: "Route avoids \(rec.eta.avoidedFloods.map(\.name).joined(separator: ", ")) (flooding)", kind: .good))
        }
        if !rec.eta.floodHits.isEmpty {
            out.append(Reason(symbol: "water.waves.and.arrow.trianglehead.up", text: "Route crosses \(rec.eta.floodHits.map(\.name).joined(separator: ", ")) — flood delay added", kind: .bad))
        }
        if ctx.modifiers.preferGovernment, rec.hospital.ownership.isGovernment || rec.hospital.schemes {
            out.append(Reason(symbol: "indianrupeesign.circle.fill",
                              text: rec.hospital.ownership.isGovernment ? "Government hospital · free care" : "MJPJAY / PM-JAY cashless", kind: .info))
        }
        return out
    }

    static func ageText(_ minutes: Double) -> String {
        if minutes < 1 { return "<1 min" }
        if minutes < 60 { return "\(Int(minutes)) min" }
        let h = minutes / 60
        return h < 10 ? String(format: "%.1f h", h) : "\(Int(h)) h"
    }

    // MARK: ETA estimate without routing (used for screening and offline fallback)

    static func estimate(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D, hour: Int,
                         rainFactor: Double, floods: [FloodHotspot]) -> ETAEstimate {
        let straight = CLLocation(latitude: a.latitude, longitude: a.longitude)
            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
        let road = straight * 1.38 + 400
        let congestion = MumbaiData.congestionByHour[hour % 24]
        // Free-flow ~38 km/h with siren, down to ~15 km/h at the worst peak.
        let speedKmh = 40 - 20 * congestion
        let p50 = road / 1000 / speedKmh * 3600 * rainFactor + 60
        let p90 = p50 * (1.2 + 0.18 * congestion + 0.5 * (rainFactor - 1))
        return ETAEstimate(p50: p50, p90: p90, distance: road, source: .estimated)
    }

    /// Converts an Apple Maps travel time into our Mumbai-aware p50/p90 range.
    static func adjust(appleSeconds: TimeInterval, distance: CLLocationDistance, hour: Int, rainFactor: Double,
                       floodHits: [FloodHotspot]) -> (p50: TimeInterval, p90: TimeInterval) {
        let congestion = MumbaiData.congestionByHour[hour % 24]
        // Apple's ETA is for a car; an ambulance with siren gains ~8% but Mumbai peaks are
        // under-represented, so we blend a modelled congestion factor on top.
        let siren = 0.92
        let mumbaiPeak = 1.0 + 0.22 * congestion
        let floodDelay = Double(floodHits.reduce(0) { $0 + $1.chronic }) * 4.5 * 60
        let p50 = appleSeconds * siren * mumbaiPeak * rainFactor + floodDelay
        let p90 = p50 * (1.2 + 0.18 * congestion + 0.5 * (rainFactor - 1)) + floodDelay * 0.8
        return (p50, p90)
    }
}
