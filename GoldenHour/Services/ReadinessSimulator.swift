import Foundation

/// Deterministic, seedable random number generator (SplitMix64) so demo runs are repeatable.
struct SeededRNG: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func chance(_ p: Double) -> Bool { Double.random(in: 0..<1, using: &self) < p }
    mutating func int(_ r: ClosedRange<Int>) -> Int { Int.random(in: r, using: &self) }
}

/// SIMULATED readiness feed.
///
/// There is no public, real-time feed of ICU beds, specialists on duty or blood stock for
/// Mumbai hospitals (BMC announced a civic-hospital bed dashboard in 2026 but no public API
/// exists). This simulator generates a believable feed that follows the documented
/// `Readiness` schema, with realistic rhythms: night-time stand-down of some cath-lab
/// teams, evening trauma peaks, busier civic hospitals, and stale data for hospitals with
/// no live feed.
struct ReadinessSimulator {

    static func isNight(_ hour: Int) -> Bool { hour >= 22 || hour < 8 }

    func snapshot(for h: Hospital, index: Int, hour: Int, now: Date, seed: UInt64) -> Readiness {
        var rng = SeededRNG(seed: seed &+ UInt64(index) &* 7919 &+ UInt64(hour) &* 104_729)
        let night = Self.isNight(hour)
        let municipal = h.ownership.isGovernment
        var r = Readiness()

        func beds(_ cap: Capability, tertiary: ClosedRange<Int>, secondary: ClosedRange<Int>) -> BedCount {
            guard h.capabilities.contains(cap) else { return BedCount(free: 0, total: 0) }
            let total = rng.int(h.tier == .secondary ? secondary : tertiary)
            let maxFree = max(1, total / (municipal ? 10 : 5))
            let free = rng.chance(municipal ? 0.38 : 0.15) ? 0 : rng.int(1...maxFree)
            return BedCount(free: min(free, total), total: total)
        }

        r.icu = beds(.icu, tertiary: 24...60, secondary: 6...12)
        r.iccu = beds(.iccu, tertiary: 10...22, secondary: 4...6)
        r.nicu = beds(.nicu, tertiary: 14...30, secondary: 6...10)
        r.picu = beds(.picu, tertiary: 8...16, secondary: 4...6)
        r.burns = beds(.burnsUnit, tertiary: 10...24, secondary: 4...8)
        r.ventilators = beds(.ventilator, tertiary: 14...30, secondary: 4...8)

        if h.capabilities.contains(.cathLab) {
            if night && h.nightGaps.contains(.cathLab) {
                r.cathLab = .offline
            } else if rng.chance(0.27) {
                r.cathLab = .busy
                r.cathLabFreeAt = now.addingTimeInterval(Double(rng.int(12...45)) * 60)
            } else {
                r.cathLab = .ready
            }
        }

        var duty = Set(Capability.specialists.filter { h.capabilities.contains($0) })
        if night { duty.subtract(h.nightGaps) }
        if night && h.tier == .secondary { duty.remove(.neurology); duty.remove(.cardiology) }
        for s in duty where rng.chance(h.tier == .secondary ? 0.12 : 0.04) { duty.remove(s) }
        r.onDuty = duty

        r.ctUp = h.capabilities.contains(.ct) ? rng.chance(0.94) : false
        r.otFree = h.capabilities.contains(.emergencyOT) ? (h.tier == .secondary ? rng.int(0...1) : rng.int(1...3)) : 0

        if h.capabilities.contains(.bloodBank) {
            for g in BloodGroup.allCases {
                let scale = h.tier == .secondary ? 0.4 : 1.0
                let base = g == .oNeg || g == .aNeg || g == .bNeg ? rng.int(h.tier == .secondary ? 0...3 : 1...6) : rng.int(3...22)
                r.blood[g] = Int(Double(base) * scale)
            }
        }
        r.antiVenomVials = h.capabilities.contains(.antiVenom) ? rng.int(municipal ? 20...80 : 0...30) : 0

        let peak = (18...23).contains(hour)
        switch (municipal, h.tier, peak) {
        case (true, .tertiary, true): r.erLoad = rng.chance(0.5) ? .saturated : .busy
        case (true, _, true), (false, .tertiary, true): r.erLoad = rng.chance(0.5) ? .busy : .moderate
        case (true, _, false): r.erLoad = rng.chance(0.4) ? .busy : .moderate
        default: r.erLoad = rng.chance(0.5) ? .calm : .moderate
        }
        r.diverting = r.erLoad == .saturated && rng.chance(0.15)

        switch h.feed {
        case .integrated:
            r.updatedAt = now.addingTimeInterval(-Double(rng.int(20...180)))
            r.source = .simulatedHIS
        case .erBoard:
            r.updatedAt = now.addingTimeInterval(-Double(rng.int(4...45)) * 60)
            r.source = .erBoard
        case .none:
            r.updatedAt = now.addingTimeInterval(-Double(rng.int(120...540)) * 60)
            r.source = .prior
        }
        return r
    }

    /// One step of the random walk for a hospital that has a live feed.
    func tick(_ r: inout Readiness, hospital h: Hospital, hour: Int, now: Date, rng: inout SeededRNG) {
        guard h.feed != .none else { return }
        let p = h.feed == .integrated ? 0.55 : 0.10
        guard rng.chance(p) else { return }

        func jitter(_ b: inout BedCount) {
            guard b.total > 0, rng.chance(0.35) else { return }
            b.free = min(b.total, max(0, b.free + (rng.chance(0.5) ? 1 : -1)))
        }
        jitter(&r.icu); jitter(&r.iccu); jitter(&r.nicu); jitter(&r.picu); jitter(&r.burns); jitter(&r.ventilators)

        if r.cathLab == .busy, let t = r.cathLabFreeAt, t < now { r.cathLab = .ready; r.cathLabFreeAt = nil }
        else if r.cathLab == .ready, rng.chance(0.05) {
            r.cathLab = .busy
            r.cathLabFreeAt = now.addingTimeInterval(Double(rng.int(15...40)) * 60)
        }
        if rng.chance(0.08) {
            let up = rng.chance(0.5)
            let next = ERLoad(rawValue: min(3, max(0, r.erLoad.rawValue + (up ? 1 : -1)))) ?? r.erLoad
            r.erLoad = next
        }
        if r.erLoad != .saturated { r.diverting = false }
        r.updatedAt = now
        r.source = h.feed == .integrated ? .simulatedHIS : .erBoard
    }

    /// Prior probability that a capability is available *right now* when we have no
    /// fresh report — learned from history in production; hand-set here (SIMULATED).
    static func prior(_ cap: Capability, hospital h: Hospital, hour: Int) -> Double {
        let night = isNight(hour)
        if h.nightGaps.contains(cap) && night { return 0.1 }
        switch cap {
        case .cardiology, .neurology, .neurosurgery, .traumaTeam, .obgyn, .paediatrics:
            switch h.tier {
            case .tertiary: return night ? 0.72 : 0.88
            case .specialty: return night ? 0.7 : 0.85
            case .secondary: return night ? 0.35 : 0.65
            }
        case .icu, .iccu, .picu, .nicu, .burnsUnit, .ventilator:
            return h.ownership.isGovernment ? 0.42 : 0.72
        case .cathLab: return night ? 0.55 : 0.68
        case .emergencyOT: return h.tier == .secondary ? 0.5 : 0.75
        case .ct, .mri: return 0.9
        case .bloodBank, .antiVenom, .thrombolysis: return 0.85
        }
    }
}
