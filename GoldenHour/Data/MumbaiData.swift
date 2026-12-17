import CoreLocation
import Foundation

/// Mumbai City Pack.
///
/// REAL: hospital names, locations (OpenStreetMap / Nominatim lookup, Dec 2026; four marked
/// approximate) and broad capabilities (from public hospital information — verify before
/// operational use). Flood hotspot *locations* are BMC-reported chronic waterlogging spots
/// (coordinates approximate).
/// SIMULATED: everything about *live* availability lives in `ReadinessSimulator`.
enum MumbaiData {

    private static let tertiaryAll: Set<Capability> = [
        .cathLab, .cardiology, .iccu, .ct, .mri, .thrombolysis, .neurology, .neurosurgery,
        .traumaTeam, .emergencyOT, .bloodBank, .icu, .ventilator, .obgyn, .nicu, .paediatrics, .picu, .antiVenom,
    ]
    private static let secondaryMunicipal: Set<Capability> = [
        .ct, .traumaTeam, .emergencyOT, .bloodBank, .icu, .ventilator, .obgyn, .nicu, .paediatrics, .antiVenom,
    ]

    private static func c(_ lat: Double, _ lon: Double) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    static let hospitals: [Hospital] = [
        // South & Central — civic & state
        Hospital(id: "kem", name: "KEM Hospital", shortName: "KEM", area: "Parel", region: .southCentral,
                 coordinate: c(19.00155, 72.84218), ownership: .municipal, tier: .tertiary,
                 capabilities: tertiaryAll, feed: .erBoard, schemes: true, coordinateSource: .openStreetMap),
        Hospital(id: "sion", name: "LTMG Sion Hospital", shortName: "Sion Hospital", area: "Sion", region: .southCentral,
                 coordinate: c(19.03484, 72.85823), ownership: .municipal, tier: .tertiary,
                 capabilities: tertiaryAll.union([.burnsUnit]), feed: .erBoard, schemes: true, coordinateSource: .openStreetMap),
        Hospital(id: "nair", name: "BYL Nair Hospital", shortName: "Nair", area: "Mumbai Central", region: .southCentral,
                 coordinate: c(18.97302, 72.82191), ownership: .municipal, tier: .tertiary,
                 capabilities: tertiaryAll, feed: .erBoard, schemes: true, coordinateSource: .openStreetMap),
        Hospital(id: "jj", name: "Sir JJ Hospital", shortName: "JJ Hospital", area: "Byculla", region: .southCentral,
                 coordinate: c(18.96540, 72.83424), ownership: .state, tier: .tertiary,
                 capabilities: tertiaryAll.union([.burnsUnit]), feed: .erBoard, schemes: true, coordinateSource: .openStreetMap),
        Hospital(id: "stgeorge", name: "St George's Hospital", shortName: "St George's", area: "Fort", region: .southCentral,
                 coordinate: c(18.94241, 72.83811), ownership: .state, tier: .secondary,
                 capabilities: secondaryMunicipal.subtracting([.nicu]), feed: .none, schemes: true, coordinateSource: .openStreetMap),
        Hospital(id: "wadiamat", name: "Nowrosjee Wadia Maternity Hospital", shortName: "Wadia Maternity", area: "Parel", region: .southCentral,
                 coordinate: c(19.00394, 72.84239), ownership: .privateTrust, tier: .specialty,
                 capabilities: [.obgyn, .emergencyOT, .bloodBank, .nicu, .icu, .ventilator], feed: .erBoard, schemes: true, coordinateSource: .openStreetMap),
        Hospital(id: "wadiachild", name: "Bai Jerbai Wadia Hospital for Children", shortName: "Wadia Children's", area: "Parel", region: .southCentral,
                 coordinate: c(19.00290, 72.84330), ownership: .privateTrust, tier: .specialty,
                 capabilities: [.paediatrics, .picu, .nicu, .emergencyOT, .ct, .icu, .ventilator, .bloodBank], feed: .erBoard, schemes: true, coordinateSource: .approximate),
        Hospital(id: "masina", name: "Masina Hospital", shortName: "Masina", area: "Byculla", region: .southCentral,
                 coordinate: c(18.97504, 72.83593), ownership: .privateTrust, tier: .specialty,
                 capabilities: [.burnsUnit, .icu, .ventilator, .bloodBank, .emergencyOT, .ct], feed: .none, schemes: true, coordinateSource: .openStreetMap),

        // South & Central — private
        Hospital(id: "bombay", name: "Bombay Hospital", shortName: "Bombay Hospital", area: "Marine Lines", region: .southCentral,
                 coordinate: c(18.94076, 72.82824), ownership: .privateTrust, tier: .tertiary,
                 capabilities: tertiaryAll.subtracting([.picu]), feed: .integrated, schemes: false, coordinateSource: .openStreetMap),
        Hospital(id: "jaslok", name: "Jaslok Hospital", shortName: "Jaslok", area: "Pedder Road", region: .southCentral,
                 coordinate: c(18.97344, 72.80914), ownership: .privateTrust, tier: .tertiary,
                 capabilities: tertiaryAll.subtracting([.picu, .antiVenom]), feed: .integrated, schemes: false, coordinateSource: .openStreetMap),
        Hospital(id: "breachcandy", name: "Breach Candy Hospital", shortName: "Breach Candy", area: "Breach Candy", region: .southCentral,
                 coordinate: c(18.97257, 72.80427), ownership: .privateTrust, tier: .tertiary,
                 capabilities: tertiaryAll.subtracting([.traumaTeam, .picu, .antiVenom]), feed: .integrated, schemes: false, coordinateSource: .openStreetMap),
        Hospital(id: "hnr", name: "Sir H. N. Reliance Foundation Hospital", shortName: "H. N. Reliance", area: "Girgaon", region: .southCentral,
                 coordinate: c(18.95877, 72.82021), ownership: .privateTrust, tier: .tertiary,
                 capabilities: tertiaryAll, feed: .integrated, schemes: false, coordinateSource: .openStreetMap),
        Hospital(id: "saifee", name: "Saifee Hospital", shortName: "Saifee", area: "Charni Road", region: .southCentral,
                 coordinate: c(18.95252, 72.81819), ownership: .privateTrust, tier: .tertiary,
                 capabilities: tertiaryAll.subtracting([.traumaTeam, .picu]), feed: .erBoard, schemes: true, coordinateSource: .openStreetMap,
                 nightGaps: [.cardiology]),
        Hospital(id: "wockhardt", name: "Wockhardt Hospital", shortName: "Wockhardt", area: "Mumbai Central", region: .southCentral,
                 coordinate: c(18.97520, 72.82396), ownership: .privateTrust, tier: .tertiary,
                 capabilities: tertiaryAll.subtracting([.picu, .obgyn, .nicu]), feed: .integrated, schemes: false, coordinateSource: .openStreetMap),
        Hospital(id: "gleneagles", name: "Gleneagles Hospital", shortName: "Gleneagles", area: "Parel", region: .southCentral,
                 coordinate: c(18.99944, 72.84050), ownership: .privateTrust, tier: .tertiary,
                 capabilities: tertiaryAll.subtracting([.obgyn, .nicu, .picu]), feed: .integrated, schemes: false, coordinateSource: .openStreetMap),
        Hospital(id: "hinduja", name: "P. D. Hinduja Hospital", shortName: "Hinduja", area: "Mahim", region: .southCentral,
                 coordinate: c(19.03322, 72.83823), ownership: .privateTrust, tier: .tertiary,
                 capabilities: tertiaryAll, feed: .integrated, schemes: false, coordinateSource: .openStreetMap),

        // Western suburbs
        Hospital(id: "cooper", name: "HBT Medical College & Dr R. N. Cooper Hospital", shortName: "Cooper", area: "Vile Parle (W)", region: .western,
                 coordinate: c(19.10764, 72.83680), ownership: .municipal, tier: .tertiary,
                 capabilities: tertiaryAll.subtracting([.picu]), feed: .erBoard, schemes: true, coordinateSource: .openStreetMap,
                 nightGaps: [.cathLab, .cardiology]),
        Hospital(id: "trauma", name: "HBT Trauma Care Hospital", shortName: "Trauma Care Jogeshwari", area: "Jogeshwari (E)", region: .western,
                 coordinate: c(19.13550, 72.85700), ownership: .municipal, tier: .specialty,
                 capabilities: [.traumaTeam, .emergencyOT, .bloodBank, .ct, .icu, .ventilator, .neurosurgery], feed: .erBoard, schemes: true, coordinateSource: .approximate),
        Hospital(id: "bhabhabandra", name: "K. B. Bhabha Hospital, Bandra", shortName: "Bhabha Bandra", area: "Bandra (W)", region: .western,
                 coordinate: c(19.05739, 72.83345), ownership: .municipal, tier: .secondary,
                 capabilities: secondaryMunicipal, feed: .none, schemes: true, coordinateSource: .openStreetMap),
        Hospital(id: "lilavati", name: "Lilavati Hospital", shortName: "Lilavati", area: "Bandra (W)", region: .western,
                 coordinate: c(19.05094, 72.82917), ownership: .privateTrust, tier: .tertiary,
                 capabilities: tertiaryAll, feed: .integrated, schemes: false, coordinateSource: .openStreetMap),
        Hospital(id: "holyfamily", name: "Holy Family Hospital", shortName: "Holy Family", area: "Bandra (W)", region: .western,
                 coordinate: c(19.05484, 72.82789), ownership: .privateTrust, tier: .tertiary,
                 capabilities: tertiaryAll.subtracting([.neurosurgery, .picu, .traumaTeam]), feed: .erBoard, schemes: true, coordinateSource: .openStreetMap,
                 nightGaps: [.cathLab]),
        Hospital(id: "asianheart", name: "Asian Heart Institute", shortName: "Asian Heart", area: "BKC", region: .western,
                 coordinate: c(19.06536, 72.86088), ownership: .privateTrust, tier: .specialty,
                 capabilities: [.cathLab, .cardiology, .iccu, .icu, .ventilator, .ct, .bloodBank], feed: .integrated, schemes: false, coordinateSource: .openStreetMap),
        Hospital(id: "nanavati", name: "Nanavati Max Super Speciality Hospital", shortName: "Nanavati", area: "Vile Parle (W)", region: .western,
                 coordinate: c(19.09607, 72.83950), ownership: .privateTrust, tier: .tertiary,
                 capabilities: tertiaryAll, feed: .integrated, schemes: true, coordinateSource: .openStreetMap),
        Hospital(id: "kokilaben", name: "Kokilaben Dhirubhai Ambani Hospital", shortName: "Kokilaben", area: "Andheri (W)", region: .western,
                 coordinate: c(19.13124, 72.82455), ownership: .privateTrust, tier: .tertiary,
                 capabilities: tertiaryAll, feed: .integrated, schemes: false, coordinateSource: .openStreetMap),
        Hospital(id: "sevenhills", name: "SevenHills Hospital", shortName: "SevenHills", area: "Marol, Andheri (E)", region: .western,
                 coordinate: c(19.11773, 72.87797), ownership: .privateTrust, tier: .tertiary,
                 capabilities: tertiaryAll.subtracting([.picu]), feed: .integrated, schemes: true, coordinateSource: .openStreetMap),
        Hospital(id: "shatabdikandivali", name: "Shatabdi Hospital, Kandivali", shortName: "Shatabdi Kandivali", area: "Kandivali (W)", region: .western,
                 coordinate: c(19.20844, 72.85146), ownership: .municipal, tier: .secondary,
                 capabilities: secondaryMunicipal, feed: .none, schemes: true, coordinateSource: .openStreetMap),
        Hospital(id: "bhagwati", name: "Bhagwati Hospital", shortName: "Bhagwati", area: "Borivali (W)", region: .western,
                 coordinate: c(19.24048, 72.85466), ownership: .municipal, tier: .secondary,
                 capabilities: secondaryMunicipal, feed: .none, schemes: true, coordinateSource: .openStreetMap),

        // Eastern suburbs
        Hospital(id: "rajawadi", name: "Rajawadi Municipal Hospital", shortName: "Rajawadi", area: "Ghatkopar (E)", region: .eastern,
                 coordinate: c(19.07950, 72.90300), ownership: .municipal, tier: .secondary,
                 capabilities: secondaryMunicipal.union([.neurology]), feed: .erBoard, schemes: true, coordinateSource: .approximate),
        Hospital(id: "bhabhakurla", name: "K. B. Bhabha Hospital, Kurla", shortName: "Bhabha Kurla", area: "Kurla (W)", region: .eastern,
                 coordinate: c(19.07087, 72.87811), ownership: .municipal, tier: .secondary,
                 capabilities: secondaryMunicipal.subtracting([.ct]), feed: .none, schemes: true, coordinateSource: .openStreetMap),
        Hospital(id: "mtagarwal", name: "M. T. Agarwal Municipal Hospital", shortName: "M. T. Agarwal", area: "Mulund (W)", region: .eastern,
                 coordinate: c(19.17846, 72.94656), ownership: .municipal, tier: .secondary,
                 capabilities: secondaryMunicipal, feed: .none, schemes: true, coordinateSource: .openStreetMap),
        Hospital(id: "fortis", name: "Fortis Hospital, Mulund", shortName: "Fortis Mulund", area: "Mulund (W)", region: .eastern,
                 coordinate: c(19.16279, 72.94198), ownership: .privateTrust, tier: .tertiary,
                 capabilities: tertiaryAll, feed: .integrated, schemes: true, coordinateSource: .openStreetMap),
        Hospital(id: "hiranandani", name: "Dr L. H. Hiranandani Hospital", shortName: "Hiranandani", area: "Powai", region: .eastern,
                 coordinate: c(19.12015, 72.91693), ownership: .privateTrust, tier: .tertiary,
                 capabilities: tertiaryAll.subtracting([.picu, .traumaTeam]), feed: .integrated, schemes: false, coordinateSource: .openStreetMap,
                 nightGaps: [.cathLab]),
        Hospital(id: "shatabdigovandi", name: "Pt. M. M. Malaviya Shatabdi Hospital", shortName: "Shatabdi Govandi", area: "Govandi", region: .eastern,
                 coordinate: c(19.04944, 72.91096), ownership: .municipal, tier: .secondary,
                 capabilities: secondaryMunicipal, feed: .none, schemes: true, coordinateSource: .openStreetMap),

        // Thane & Navi Mumbai
        Hospital(id: "jupiter", name: "Jupiter Hospital, Thane", shortName: "Jupiter Thane", area: "Thane (W)", region: .thaneNavi,
                 coordinate: c(19.20947, 72.97252), ownership: .privateTrust, tier: .tertiary,
                 capabilities: tertiaryAll, feed: .integrated, schemes: false, coordinateSource: .openStreetMap),
        Hospital(id: "kalwa", name: "Chhatrapati Shivaji Maharaj Hospital, Kalwa", shortName: "CSM Kalwa", area: "Kalwa, Thane", region: .thaneNavi,
                 coordinate: c(19.19223, 72.98665), ownership: .municipal, tier: .tertiary,
                 capabilities: tertiaryAll.subtracting([.cathLab, .cardiology, .mri]), feed: .none, schemes: true, coordinateSource: .openStreetMap),
        Hospital(id: "mgm", name: "MGM New Bombay Hospital", shortName: "MGM Vashi", area: "Vashi", region: .thaneNavi,
                 coordinate: c(19.07264, 72.99387), ownership: .privateTrust, tier: .tertiary,
                 capabilities: tertiaryAll.subtracting([.picu]), feed: .erBoard, schemes: true, coordinateSource: .openStreetMap,
                 nightGaps: [.cathLab]),
        Hospital(id: "apollo", name: "Apollo Hospitals, Navi Mumbai", shortName: "Apollo Navi Mumbai", area: "CBD Belapur", region: .thaneNavi,
                 coordinate: c(19.02058, 73.02913), ownership: .privateTrust, tier: .tertiary,
                 capabilities: tertiaryAll, feed: .integrated, schemes: false, coordinateSource: .openStreetMap),
        Hospital(id: "dypatil", name: "Dr D. Y. Patil Hospital", shortName: "D. Y. Patil", area: "Nerul", region: .thaneNavi,
                 coordinate: c(19.04101, 73.02446), ownership: .privateTrust, tier: .tertiary,
                 capabilities: tertiaryAll.union([.burnsUnit]), feed: .erBoard, schemes: true, coordinateSource: .openStreetMap),
        Hospital(id: "nbc", name: "National Burns Centre", shortName: "National Burns Centre", area: "Airoli", region: .thaneNavi,
                 coordinate: c(19.15850, 72.99900), ownership: .privateTrust, tier: .specialty,
                 capabilities: [.burnsUnit, .icu, .ventilator, .bloodBank, .emergencyOT], feed: .erBoard, schemes: true, coordinateSource: .approximate),
    ]

    // MARK: Flood hotspots

    static let floodHotspots: [FloodHotspot] = [
        FloodHotspot(id: "hindmata", name: "Hindmata", area: "Dadar (E) / Parel", coordinate: c(19.00930, 72.84360), radius: 380, chronic: 3),
        FloodHotspot(id: "gandhimarket", name: "Gandhi Market", area: "King's Circle", coordinate: c(19.02900, 72.85600), radius: 350, chronic: 3),
        FloodHotspot(id: "sion", name: "Sion Road", area: "Sion", coordinate: c(19.04350, 72.86200), radius: 320, chronic: 2),
        FloodHotspot(id: "milan", name: "Milan Subway", area: "Santacruz", coordinate: c(19.08860, 72.84250), radius: 300, chronic: 3),
        FloodHotspot(id: "andheri", name: "Andheri Subway", area: "Andheri", coordinate: c(19.11700, 72.84500), radius: 300, chronic: 3),
        FloodHotspot(id: "kurla", name: "Kurla LBS Marg", area: "Kurla", coordinate: c(19.06600, 72.88000), radius: 420, chronic: 2),
        FloodHotspot(id: "chunabhatti", name: "Chunabhatti", area: "Sion (E)", coordinate: c(19.05200, 72.87200), radius: 300, chronic: 2),
        FloodHotspot(id: "masjid", name: "Masjid Bunder", area: "Masjid", coordinate: c(18.95100, 72.83800), radius: 300, chronic: 2),
        FloodHotspot(id: "jjflyover", name: "Below JJ Flyover", area: "Pydhonie", coordinate: c(18.95900, 72.83300), radius: 260, chronic: 2),
        FloodHotspot(id: "wadala", name: "Wadala Bhakti Park", area: "Wadala", coordinate: c(19.01700, 72.86500), radius: 360, chronic: 2),
        FloodHotspot(id: "dadartt", name: "Dadar TT", area: "Dadar", coordinate: c(19.01800, 72.84700), radius: 260, chronic: 2),
        FloodHotspot(id: "malad", name: "Malad Subway", area: "Malad", coordinate: c(19.18700, 72.84900), radius: 280, chronic: 2),
        FloodHotspot(id: "khar", name: "Khar Subway", area: "Khar", coordinate: c(19.07000, 72.84000), radius: 260, chronic: 2),
        FloodHotspot(id: "kalanagar", name: "Kala Nagar", area: "Bandra (E)", coordinate: c(19.05900, 72.84800), radius: 300, chronic: 1),
        FloodHotspot(id: "metro", name: "Metro Cinema Junction", area: "Marine Lines", coordinate: c(18.94300, 72.82900), radius: 240, chronic: 1),
        FloodHotspot(id: "sakinaka", name: "Sakinaka Junction", area: "Andheri (E)", coordinate: c(19.10300, 72.88800), radius: 280, chronic: 1),
    ]

    // MARK: Incident presets

    static let incidentPresets: [IncidentPreset] = [
        IncidentPreset(name: "Ghatkopar (E)", coordinate: c(19.0790, 72.9120)),
        IncidentPreset(name: "Andheri (W)", coordinate: c(19.1197, 72.8365)),
        IncidentPreset(name: "Dadar (E)", coordinate: c(19.0165, 72.8490)),
        IncidentPreset(name: "Kurla (W)", coordinate: c(19.0726, 72.8826)),
        IncidentPreset(name: "Chembur", coordinate: c(19.0522, 72.9005)),
        IncidentPreset(name: "Borivali (W)", coordinate: c(19.2307, 72.8567)),
        IncidentPreset(name: "Mankhurd", coordinate: c(19.0480, 72.9330)),
        IncidentPreset(name: "Vashi", coordinate: c(19.0771, 73.0000)),
        IncidentPreset(name: "Colaba", coordinate: c(18.9067, 72.8147)),
        IncidentPreset(name: "Powai", coordinate: c(19.1176, 72.9060)),
    ]

    static let scenarios: [DemoScenario] = [
        DemoScenario(title: "Night STEMI", detail: "Ghatkopar · 23:10", symbol: "moon.stars.fill",
                     condition: .cardiac, location: c(19.0790, 72.9120), hour: 23, monsoon: false,
                     modifiers: CaseModifiers(age: .adult, sex: .male)),
        DemoScenario(title: "Monsoon trauma", detail: "Dadar · 19:00 · heavy rain", symbol: "cloud.heavyrain.fill",
                     condition: .trauma, location: c(19.0165, 72.8490), hour: 19, monsoon: true,
                     modifiers: CaseModifiers(age: .adult, sex: .male, headInjury: true, severeBleeding: true)),
        DemoScenario(title: "Peak-hour stroke", detail: "Andheri · 18:30", symbol: "car.2.fill",
                     condition: .stroke, location: c(19.1197, 72.8365), hour: 18, monsoon: false,
                     modifiers: CaseModifiers(age: .elderly, sex: .female)),
        DemoScenario(title: "Obstetric bleed", detail: "Mankhurd · 02:40", symbol: "figure.and.child.holdinghands",
                     condition: .obstetric, location: c(19.0480, 72.9330), hour: 2, monsoon: false,
                     modifiers: CaseModifiers(age: .adult, sex: .female, severeBleeding: true, preterm: true)),
    ]

    /// Relative congestion index by hour of day (0 = free flow, 1 = worst) for Mumbai arterials.
    /// SIMULATED / modelled: a stand-in until calibrated with real trip data.
    static let congestionByHour: [Double] = [
        0.10, 0.05, 0.03, 0.03, 0.05, 0.12, 0.30, 0.55, 0.85, 0.95, 0.85, 0.70,
        0.62, 0.60, 0.62, 0.68, 0.78, 0.90, 1.00, 0.98, 0.85, 0.62, 0.40, 0.22,
    ]

    /// Mumbai mean sea level above chart datum (Apollo Bunder), used to turn modelled
    /// sea-surface height into the "tide height" Mumbaikars know (≈ 4.5 m+ = risky high tide).
    static let chartDatumOffset = 2.51

    static let cityCenter = c(19.0600, 72.8800)
}

struct FloodHotspot: Identifiable, Hashable {
    let id: String
    let name: String
    let area: String
    let coordinate: CLLocationCoordinate2D
    let radius: Double  // metres
    /// 1 = occasional, 3 = floods nearly every heavy spell.
    let chronic: Int

    static func == (a: FloodHotspot, b: FloodHotspot) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

struct IncidentPreset: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let coordinate: CLLocationCoordinate2D
    static func == (a: IncidentPreset, b: IncidentPreset) -> Bool { a.name == b.name }
    func hash(into h: inout Hasher) { h.combine(name) }
}

struct DemoScenario: Identifiable {
    var id: String { title }
    let title: String
    let detail: String
    let symbol: String
    let condition: EmergencyCondition
    let location: CLLocationCoordinate2D
    let hour: Int
    let monsoon: Bool
    let modifiers: CaseModifiers
}
