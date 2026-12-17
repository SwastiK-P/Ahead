import SwiftUI

// MARK: - Capabilities

/// Something a hospital can offer. Whether a hospital *has* it at all is static public
/// information; whether it is *available right now* comes from the readiness feed.
enum Capability: String, CaseIterable, Codable, Hashable, Identifiable {
    case cathLab, cardiology, iccu
    case ct, mri, thrombolysis, neurology, neurosurgery
    case traumaTeam, emergencyOT, bloodBank, icu, ventilator
    case obgyn, nicu, paediatrics, picu
    case burnsUnit, antiVenom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cathLab: "Cath lab"
        case .cardiology: "Interventional cardiologist"
        case .iccu: "ICCU bed"
        case .ct: "CT scanner"
        case .mri: "MRI"
        case .thrombolysis: "Thrombolysis"
        case .neurology: "Neurologist"
        case .neurosurgery: "Neurosurgeon"
        case .traumaTeam: "Trauma team"
        case .emergencyOT: "Emergency OT"
        case .bloodBank: "Blood bank"
        case .icu: "ICU bed"
        case .ventilator: "Ventilator"
        case .obgyn: "Obstetrician"
        case .nicu: "NICU cot"
        case .paediatrics: "Paediatrician"
        case .picu: "PICU bed"
        case .burnsUnit: "Burns unit bed"
        case .antiVenom: "Anti-snake venom"
        }
    }

    var short: String {
        switch self {
        case .cathLab: "Cath lab"
        case .cardiology: "Cardio"
        case .iccu: "ICCU"
        case .ct: "CT"
        case .mri: "MRI"
        case .thrombolysis: "tPA"
        case .neurology: "Neuro"
        case .neurosurgery: "Neurosurg"
        case .traumaTeam: "Trauma"
        case .emergencyOT: "OT"
        case .bloodBank: "Blood"
        case .icu: "ICU"
        case .ventilator: "Vent"
        case .obgyn: "OBGYN"
        case .nicu: "NICU"
        case .paediatrics: "Paeds"
        case .picu: "PICU"
        case .burnsUnit: "Burns"
        case .antiVenom: "ASV"
        }
    }

    var symbol: String {
        switch self {
        case .cathLab: "heart.circle"
        case .cardiology: "stethoscope"
        case .iccu: "bed.double"
        case .ct: "rays"
        case .mri: "circle.dashed"
        case .thrombolysis: "syringe"
        case .neurology: "brain"
        case .neurosurgery: "brain.head.profile"
        case .traumaTeam: "cross.case"
        case .emergencyOT: "medical.thermometer"
        case .bloodBank: "drop"
        case .icu: "bed.double"
        case .ventilator: "lungs"
        case .obgyn: "figure.and.child.holdinghands"
        case .nicu: "figure.child"
        case .paediatrics: "figure.child"
        case .picu: "bed.double"
        case .burnsUnit: "flame"
        case .antiVenom: "allergens"
        }
    }

    /// Specialists whose on-duty status is tracked in the readiness feed.
    static let specialists: [Capability] = [.cardiology, .neurology, .neurosurgery, .traumaTeam, .obgyn, .paediatrics]

    /// How quickly a report about this capability goes stale (minutes, τ in the decay).
    var freshnessTau: Double {
        switch self {
        case .icu, .iccu, .nicu, .picu, .burnsUnit, .ventilator, .emergencyOT, .cathLab: 25
        case .cardiology, .neurology, .neurosurgery, .traumaTeam, .obgyn, .paediatrics: 90
        case .bloodBank, .antiVenom: 240
        case .ct, .mri, .thrombolysis: 180
        }
    }
}

// MARK: - Emergency conditions

enum EmergencyCondition: String, CaseIterable, Identifiable, Codable {
    case cardiac, stroke, trauma, obstetric, paediatric, burns, respiratory, poisoning, other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cardiac: "Cardiac · STEMI"
        case .stroke: "Stroke"
        case .trauma: "Major Trauma"
        case .obstetric: "Obstetric"
        case .paediatric: "Paediatric"
        case .burns: "Burns"
        case .respiratory: "Respiratory"
        case .poisoning: "Poison · Snakebite"
        case .other: "Other Critical"
        }
    }

    var shortTitle: String {
        switch self {
        case .cardiac: "STEMI"
        case .stroke: "Stroke"
        case .trauma: "Trauma"
        case .obstetric: "Obstetric"
        case .paediatric: "Paediatric"
        case .burns: "Burns"
        case .respiratory: "Respiratory"
        case .poisoning: "Poisoning"
        case .other: "Critical"
        }
    }

    var subtitle: String {
        switch self {
        case .cardiac: "Chest pain, ECG changes, arrest"
        case .stroke: "FAST positive, sudden weakness"
        case .trauma: "RTA, fall, assault, crush"
        case .obstetric: "PPH, eclampsia, obstructed labour"
        case .paediatric: "Critically ill child"
        case .burns: "Thermal, electrical, chemical"
        case .respiratory: "Severe breathlessness, failure"
        case .poisoning: "Snakebite, OP, overdose"
        case .other: "Sepsis, shock, unknown"
        }
    }

    var symbol: String {
        switch self {
        case .cardiac: "heart.fill"
        case .stroke: "brain.head.profile.fill"
        case .trauma: "figure.fall"
        case .obstetric: "figure.and.child.holdinghands"
        case .paediatric: "figure.child"
        case .burns: "flame.fill"
        case .respiratory: "lungs.fill"
        case .poisoning: "allergens.fill"
        case .other: "cross.case.fill"
        }
    }

    var tint: Color {
        switch self {
        case .cardiac: Color(hex: "F2465A")
        case .stroke: Color(hex: "B07CFF")
        case .trauma: Color(hex: "FF8A3D")
        case .obstetric: Color(hex: "FF6FB5")
        case .paediatric: Color(hex: "4FD1C5")
        case .burns: Color(hex: "FF5E3A")
        case .respiratory: Color(hex: "5AC8FA")
        case .poisoning: Color(hex: "9BE15D")
        case .other: Color(hex: "A0AEC0")
        }
    }

    var tintHex: String {
        switch self {
        case .cardiac: "F2465A"
        case .stroke: "B07CFF"
        case .trauma: "FF8A3D"
        case .obstetric: "FF6FB5"
        case .paediatric: "4FD1C5"
        case .burns: "FF5E3A"
        case .respiratory: "5AC8FA"
        case .poisoning: "9BE15D"
        case .other: "A0AEC0"
        }
    }

    /// Hard requirements — a hospital lacking any of these cannot definitively treat.
    func required(_ m: CaseModifiers) -> [Capability] {
        var caps: [Capability]
        switch self {
        case .cardiac: caps = [.cathLab, .cardiology, .iccu]
        case .stroke: caps = [.ct, .thrombolysis, .neurology]
        case .trauma: caps = [.traumaTeam, .emergencyOT, .bloodBank, .ct, .icu]
        case .obstetric: caps = [.obgyn, .emergencyOT, .bloodBank]
        case .paediatric: caps = [.paediatrics, .picu]
        case .burns: caps = [.burnsUnit, .icu]
        case .respiratory: caps = [.icu, .ventilator]
        case .poisoning: caps = [.antiVenom, .icu, .ventilator]
        case .other: caps = [.icu]
        }
        if m.headInjury, self == .trauma { caps.append(.neurosurgery) }
        if m.preterm, self == .obstetric { caps.append(.nicu) }
        if m.age == .child, self == .trauma || self == .burns { caps.append(.paediatrics) }
        return caps
    }

    /// Nice-to-haves that add a small bonus.
    var preferred: [Capability] {
        switch self {
        case .stroke: [.mri, .neurosurgery, .icu]
        case .cardiac: [.icu, .ventilator]
        case .trauma: [.neurosurgery, .ventilator]
        case .obstetric: [.nicu, .icu]
        case .paediatric: [.nicu, .ventilator]
        default: []
        }
    }

    /// Typical minutes from arrival at the door to start of definitive treatment
    /// when the hospital is under normal load (door-to-balloon, door-to-needle, etc.).
    var baseDoorToTreatment: Double {
        switch self {
        case .cardiac: 28
        case .stroke: 25
        case .trauma: 14
        case .obstetric: 12
        case .paediatric: 12
        case .burns: 18
        case .respiratory: 8
        case .poisoning: 12
        case .other: 12
        }
    }

    /// Minutes lost if the crew arrives and has to move on to another hospital.
    var retransferPenalty: Double {
        switch self {
        case .cardiac, .stroke, .trauma, .obstetric: 40
        default: 32
        }
    }

    /// What the receiving team is asked to prepare.
    func resourceAsks(_ m: CaseModifiers) -> [String] {
        var asks: [String]
        switch self {
        case .cardiac: asks = ["Activate cath lab", "Cardiologist to ER", "ICCU bed"]
        case .stroke: asks = ["Stroke code", "CT on arrival", "Neurologist to ER"]
        case .trauma: asks = ["Trauma team activation", "OT on standby", "O-neg × 2 units"]
        case .obstetric: asks = ["Obstetrician to ER", "OT on standby", "Blood cross-match"]
        case .paediatric: asks = ["Paediatrician to ER", "PICU bed"]
        case .burns: asks = ["Burns unit bed", "Fluid resuscitation"]
        case .respiratory: asks = ["Ventilator ready", "ICU bed"]
        case .poisoning: asks = ["Anti-snake venom ready", "Ventilator standby"]
        case .other: asks = ["Resus bay", "ICU review"]
        }
        if m.headInjury { asks.append("Neurosurgeon to ER") }
        if m.preterm { asks.append("NICU cot") }
        if m.severeBleeding, !asks.contains(where: { $0.contains("O-neg") }) { asks.append("O-neg × 2 units") }
        return asks
    }

    var defaultVitals: Vitals {
        switch self {
        case .cardiac: Vitals(hr: 112, sys: 98, dia: 64, spo2: 93, rr: 22, gcs: 15)
        case .stroke: Vitals(hr: 88, sys: 184, dia: 104, spo2: 96, rr: 18, gcs: 12)
        case .trauma: Vitals(hr: 126, sys: 92, dia: 58, spo2: 94, rr: 26, gcs: 13)
        case .obstetric: Vitals(hr: 118, sys: 94, dia: 60, spo2: 97, rr: 22, gcs: 15)
        case .paediatric: Vitals(hr: 148, sys: 88, dia: 52, spo2: 91, rr: 38, gcs: 14)
        case .burns: Vitals(hr: 122, sys: 104, dia: 68, spo2: 95, rr: 24, gcs: 15)
        case .respiratory: Vitals(hr: 116, sys: 132, dia: 84, spo2: 84, rr: 34, gcs: 14)
        case .poisoning: Vitals(hr: 58, sys: 96, dia: 60, spo2: 90, rr: 12, gcs: 11)
        case .other: Vitals(hr: 120, sys: 86, dia: 50, spo2: 92, rr: 26, gcs: 14)
        }
    }

    var mechanismText: String {
        switch self {
        case .cardiac: "Sudden crushing chest pain, sweating. ECG: ST elevation V1–V4."
        case .stroke: "Sudden right-sided weakness and slurred speech. FAST positive."
        case .trauma: "Two-wheeler vs truck, unhelmeted rider thrown ~5 m."
        case .obstetric: "Post-partum haemorrhage after home delivery, ~1 L blood loss."
        case .paediatric: "Child with high fever, lethargy and laboured breathing."
        case .burns: "LPG cylinder flash burn, face and upper limbs ~30% TBSA."
        case .respiratory: "Acute severe breathlessness, unable to complete sentences."
        case .poisoning: "Bitten by snake (suspected krait) while sleeping on the floor."
        case .other: "Collapsed at home, cold peripheries, low BP."
        }
    }

    var treatmentText: String {
        switch self {
        case .cardiac: "Aspirin 325 mg, O₂, IV access, ECG transmitted."
        case .stroke: "Glucose checked (128), O₂, IV access, onset time recorded."
        case .trauma: "C-collar, pelvic binder, pressure dressing, 2 large-bore IVs."
        case .obstetric: "Uterine massage, IV fluids, oxytocin given."
        case .paediatric: "O₂ by mask, IV access, paracetamol."
        case .burns: "Cooled with water, cling-film dressing, IV fluids."
        case .respiratory: "Nebulisation, O₂ 15 L, propped up."
        case .poisoning: "Limb immobilised, airway monitored, IV access."
        case .other: "IV fluids, O₂, glucose checked."
        }
    }
}

// MARK: - Case modifiers

enum AgeBand: String, CaseIterable, Identifiable, Codable {
    case child, adult, elderly
    var id: String { rawValue }
    var title: String {
        switch self { case .child: "Child"; case .adult: "Adult"; case .elderly: "65+" }
    }
    var summary: String {
        switch self { case .child: "~8 y"; case .adult: "~42 y"; case .elderly: "~71 y" }
    }
}

enum Sex: String, CaseIterable, Identifiable, Codable {
    case male = "M", female = "F", unknown = "U"
    var id: String { rawValue }
    var title: String {
        switch self { case .male: "Male"; case .female: "Female"; case .unknown: "Unknown" }
    }
}

struct CaseModifiers: Equatable, Codable {
    var age: AgeBand = .adult
    var sex: Sex = .male
    var conscious = true
    var headInjury = false
    var severeBleeding = false
    var preterm = false
    var preferGovernment = false
}

// MARK: - Vitals

struct Vitals: Equatable, Codable {
    var hr: Int
    var sys: Int
    var dia: Int
    var spo2: Int
    var rr: Int
    var gcs: Int
    var time: Date = .now

    var bpText: String { "\(sys)/\(dia)" }

    /// Very small "is this worrying" flag used for colouring tiles.
    var hrCritical: Bool { hr > 130 || hr < 50 }
    var bpCritical: Bool { sys < 90 || sys > 180 }
    var spo2Critical: Bool { spo2 < 90 }
    var gcsCritical: Bool { gcs <= 8 }
}
