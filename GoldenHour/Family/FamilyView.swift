import MapKit
import SwiftUI

/// What a relative sees: where the ambulance is, which hospital it is going to and when it gets
/// there, and the few things they can do about it (get there, call, tell the ER they're coming,
/// bring the right papers). Never anything clinical: that stays between the crew and the ER.
///
/// Built like the crew's map: a full-bleed map with Liquid Glass floating over it. iPad shows the
/// journey on the left and the checklist on the right; a phone stacks them under the map.
struct FamilyView: View {
    var isStandaloneWindow = false
    var onExit: (() -> Void)? = nil

    @Environment(AppModel.self) private var app
    @State private var position: MapCameraPosition = .region(FamilyView.city)
    @State private var showSources = false
    @State private var showChecklist = true
    /// Ticked checklist items, per case.
    @State private var packed: [String: Set<BringItem.ID>] = [:]

    private static let city = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 19.055, longitude: 72.875),
                                                 latitudinalMeters: 30_000, longitudinalMeters: 30_000)

    private enum Metrics {
        static let margin = NavMetrics.margin
        static let spacing = NavMetrics.spacing
        static let compactWidth: CGFloat = 760
        static let checklistWidth: CGFloat = 320
        static let control: CGFloat = 52
    }

    var body: some View {
        let alert = app.familyAlert
        let hospital = alert.flatMap { app.hospital($0.hospitalID) }
        GeometryReader { geo in
            let compact = geo.size.width < Metrics.compactWidth
            let safe = geo.safeAreaInsets
            let fullWidth = geo.size.width + safe.leading + safe.trailing
            let fullHeight = geo.size.height + safe.top + safe.bottom
            let chrome = EdgeInsets(top: max(Metrics.margin, safe.top + 6), leading: safe.leading + Metrics.margin,
                                    bottom: Metrics.margin, trailing: safe.trailing + Metrics.margin)
            let column = min(400, max(340, (fullWidth * 0.315).rounded()))
            let phonePanel = (fullHeight * 0.58).rounded()

            ZStack(alignment: .topLeading) {
                map(alert: alert, hospital: hospital)
                    .safeAreaPadding(mapInsets(compact: compact, chrome: chrome, column: column, phonePanel: phonePanel,
                                               following: alert != nil))

                if let alert, let hospital {
                    if compact {
                        compactLayout(alert: alert, hospital: hospital, chrome: chrome, panelHeight: phonePanel)
                    } else {
                        regularLayout(alert: alert, hospital: hospital, column: column,
                                      height: fullHeight - chrome.top - chrome.bottom)
                            .padding(chrome)
                    }
                } else {
                    WaitingView(onExit: onExit, onDemo: { FamilyDemo.start(app) }, showSources: { showSources = true })
                        .padding(chrome)
                }
            }
            .ignoresSafeArea()
        }
        .animation(.smooth(duration: 0.4), value: alert?.id)
        .animation(.spring(duration: 0.45, bounce: 0.12), value: showChecklist)
        .sheet(isPresented: $showSources) { DataSourcesView().environment(app) }
        .onChange(of: alert?.id, initial: true) { _, _ in frame(alert) }
        // Close to the hospital, stop fitting the shrinking route, which would zoom in to the buildings.
        .onChange(of: alert.map { $0.status == .arrived || $0.progress > 0.85 }) { _, _ in frame(alert) }
        .sensoryFeedback(.success, trigger: alert?.status == .accepted || alert?.status == .arrived)
    }

    // MARK: Layouts

    /// iPad: journey pinned to the top, hospital to the bottom, so both columns share the same
    /// top and bottom edges. Scrolls only when the cards are taller than the screen.
    private func regularLayout(alert: PreAlert, hospital: Hospital, column: CGFloat, height: CGFloat) -> some View {
        HStack(alignment: .top, spacing: Metrics.margin) {
            // Cards sit the usual spacing apart; the hospital picture takes the spare height so the
            // column ends on the same line as the checklist. Scrolls only if there's no room at all.
            ViewThatFits(in: .vertical) {
                VStack(spacing: Metrics.spacing) {
                    JourneyCard(alert: alert, hospital: hospital, onExit: onExit)
                    HospitalCard(alert: alert, hospital: hospital, hero: .fill)
                }
                VStack(spacing: Metrics.spacing) {
                    JourneyCard(alert: alert, hospital: hospital, onExit: onExit, fillsHeight: true)
                    HospitalCard(alert: alert, hospital: hospital, hero: .none)
                }
                ScrollView {
                    VStack(spacing: Metrics.spacing) {
                        JourneyCard(alert: alert, hospital: hospital, onExit: onExit)
                        HospitalCard(alert: alert, hospital: hospital)
                    }
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
            }
            .frame(width: column)

            Spacer(minLength: 0)

            VStack(alignment: .trailing, spacing: Metrics.spacing) {
                MapButtons(alert: alert, hospital: hospital,
                           onRecenter: { frame(alert) }, showSources: { showSources = true })
                Spacer(minLength: 0)
                checklist(alert: alert, hospital: hospital, collapsible: true)
                    .frame(width: Metrics.checklistWidth)
            }
        }
    }

    /// Phone, or a narrow iPad window: the map on top, the journey and everything to do below.
    private func compactLayout(alert: PreAlert, hospital: Hospital, chrome: EdgeInsets, panelHeight: CGFloat) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                if let onExit {
                    CircleGlassButton(title: "Choose Role", symbol: "chevron.backward", action: onExit)
                }
                Spacer(minLength: 0)
                MapButtons(alert: alert, hospital: hospital,
                           onRecenter: { frame(alert) }, showSources: { showSources = true })
            }
            .padding(.top, chrome.top)
            .padding(.horizontal, chrome.leading)
            Spacer(minLength: 0)
            ScrollView {
                VStack(spacing: Metrics.spacing) {
                    JourneyCard(alert: alert, hospital: hospital, onExit: nil)
                    HospitalCard(alert: alert, hospital: hospital)
                    checklist(alert: alert, hospital: hospital, collapsible: false)
                }
                .padding(Metrics.margin)
            }
            .scrollIndicators(.hidden)
            .frame(height: panelHeight)
            .background(Color(.systemGroupedBackground))
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous))
            .shadow(color: .black.opacity(0.12), radius: 16, y: -2)
        }
    }

    private func checklist(alert: PreAlert, hospital: Hospital, collapsible: Bool) -> some View {
        BringChecklist(hospital: hospital,
                       packed: Binding(get: { packed[alert.caseCode] ?? [] }, set: { packed[alert.caseCode] = $0 }),
                       expanded: collapsible ? $showChecklist : .constant(true),
                       collapsible: collapsible)
    }

    // MARK: Map

    private func map(alert: PreAlert?, hospital: Hospital?) -> some View {
        Map(position: $position, interactionModes: [.pan, .zoom, .rotate]) {
            if let alert, let hospital {
                if alert.status != .arrived, alert.remainingRoute.count > 1 {
                    RouteLine(coordinates: alert.remainingRoute, active: true, width: 7)
                }
                Annotation(hospital.shortName, coordinate: hospital.coordinate, anchor: .center) {
                    HospitalBadge(size: 36)
                }
                if alert.status != .arrived {
                    Annotation("Ambulance", coordinate: alert.ambulance, anchor: .center) {
                        AmbulanceMarker(heading: alert.heading, size: 40)
                    }
                    .annotationTitles(.hidden)
                }
            } else {
                ForEach(app.hospitals) { h in
                    Annotation(h.shortName, coordinate: h.coordinate, anchor: .center) {
                        HospitalMarker(style: .idle)
                    }
                    .annotationTitles(.hidden)
                }
            }
        }
        .mapStyle(.standard(elevation: .realistic, pointsOfInterest: .excludingAll, showsTraffic: true))
        .mapControlVisibility(.hidden)
    }

    /// Keeps the route in the part of the map no card covers.
    private func mapInsets(compact: Bool, chrome: EdgeInsets, column: CGFloat, phonePanel: CGFloat, following: Bool) -> EdgeInsets {
        guard following else { return EdgeInsets() }
        let gap: CGFloat = 24
        if compact {
            return EdgeInsets(top: chrome.top + Metrics.control + gap, leading: gap, bottom: phonePanel + gap, trailing: gap)
        }
        let trailing = showChecklist ? Metrics.checklistWidth : Metrics.control
        return EdgeInsets(top: chrome.top + gap, leading: chrome.leading + column + gap,
                          bottom: chrome.bottom + gap, trailing: chrome.trailing + trailing + gap)
    }

    /// Fits the route while the ambulance is on its way; near the end, and after it arrives, holds
    /// the hospital's neighbourhood instead.
    private func frame(_ alert: PreAlert?) {
        withAnimation(.smooth(duration: 1.2)) {
            guard let alert, let h = app.hospital(alert.hospitalID) else {
                position = .region(Self.city)
                return
            }
            if alert.status == .arrived || alert.progress > 0.85 {
                position = .region(MKCoordinateRegion(center: h.coordinate, latitudinalMeters: 3200, longitudinalMeters: 3200))
            } else {
                position = .automatic
            }
        }
    }
}

// MARK: - Journey

/// The answer to "where are they, and when do they get there?", then how far along it is.
private struct JourneyCard: View {
    let alert: PreAlert
    let hospital: Hospital
    var onExit: (() -> Void)?
    /// Stretch to the height on offer, spreading the content so the column has no gaps.
    var fillsHeight = false
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            // Spare height is shared out evenly, so no one band of the card looks empty.
            if fillsHeight { Spacer(minLength: 0) }
            VStack(alignment: .leading, spacing: 14) {
                hero
                if alert.status.isActive { tripStats }
            }
            if fillsHeight { Spacer(minLength: 0) }
            status
            if let from = app.familyDivertedFrom(alert) {
                changedNote(from: from.hospital, reason: from.reason)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil, alignment: .topLeading)
        .panelSurface(.rect(cornerRadius: NavMetrics.cardRadius, style: .continuous))
    }

    private var header: some View {
        HStack(spacing: 10) {
            if let onExit {
                Button("Choose Role", systemImage: "chevron.backward", action: onExit)
                    .labelStyle(.iconOnly)
                    .font(.body.weight(.semibold))
                    .frame(width: 36, height: 36)
                    .background(.fill.tertiary, in: .circle)
                    .buttonStyle(.plain)
            }
            Text(alert.status == .arrived ? "Journey" : "Following the Ambulance")
                .font(.headline)
            Spacer(minLength: 4)
            if alert.status.isActive {
                Label("Live", systemImage: "circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.ready)
                    .symbolEffect(.pulse, options: .repeating)
            }
        }
    }

    @ViewBuilder
    private var hero: some View {
        switch alert.status {
        case .arrived:
            HStack(spacing: 14) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(Theme.ready)
                    .symbolEffect(.bounce, value: alert.status)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Arrived").font(.largeTitle.weight(.bold))
                    Text("at \(hospital.name) · \(alert.arrival.formatted(date: .omitted, time: .shortened))")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
        case .diverted:
            HStack(spacing: 14) {
                ProgressView().controlSize(.large)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Changing Hospital").font(.title.weight(.bold))
                    Text("The crew is choosing the next ready one.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
        default:
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                VStack(alignment: .leading, spacing: 2) {
                    Text("Arriving in")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.route)
                    if alert.arrival > ctx.date.addingTimeInterval(20) {
                        Text(timerInterval: ctx.date...alert.arrival, countsDown: true)
                            .font(.system(size: 68, weight: .bold, design: .rounded).monospacedDigit())
                            .contentTransition(.numericText(countsDown: true))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    } else {
                        Text("Any moment")
                            .font(.system(size: 44, weight: .bold, design: .rounded))
                    }
                    Text("at **\(hospital.name)**")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    /// Three facts about the drive as one line of chips: when, how far, which ambulance.
    private var tripStats: some View {
        let points = [alert.ambulance] + alert.remainingRoute
        let metres = zip(points, points.dropFirst()).reduce(0.0) {
            $0 + CLLocation(latitude: $1.0.latitude, longitude: $1.0.longitude)
                .distance(from: CLLocation(latitude: $1.1.latitude, longitude: $1.1.longitude))
        }
        let km = metres / 1000
        let plate = alert.unit.components(separatedBy: " · ").last ?? alert.unit
        return HStack(spacing: 8) {
            chip("clock.fill", alert.arrival.formatted(date: .omitted, time: .shortened))
                .accessibilityLabel("Arrives at \(alert.arrival.formatted(date: .omitted, time: .shortened))")
            chip("point.topleft.down.to.point.bottomright.curvepath.fill", km < 10 ? String(format: "%.1f km", km) : "\(Int(km.rounded())) km")
                .accessibilityLabel("\(Int(km.rounded())) kilometres to go")
            chip("cross.case.fill", String(plate.suffix(4)))
                .accessibilityLabel("Ambulance \(plate)")
            Spacer(minLength: 0)
        }
    }

    private func chip(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.caption.weight(.bold))
                .foregroundStyle(Theme.route)
            Text(text)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .contentTransition(.numericText())
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .background(Theme.route.opacity(0.11), in: .capsule)
    }

    /// Where things stand: the current stage in a sentence, and a four-part bar for the whole trip.
    /// Finished parts are full; the part under way breathes, and the drive itself fills by distance.
    private var status: some View {
        let (title, text, symbol, color): (String, String, String, Color) = switch alert.status {
        case .sent: ("ER alerted", "The hospital has been told they're coming.", "bell.fill", Theme.route)
        case .seen: ("ER has seen it", "The emergency team is getting ready.", "eye.fill", Theme.route)
        case .accepted: ("Team ready", "Doctors are waiting for them.", "checkmark.seal.fill", Theme.ready)
        case .arrived: ("Arrived", "Doctors have taken over their care.", "stethoscope", Theme.ready)
        case .diverted: ("Changing hospital", "Nothing for you to do yet. This will update.", "arrow.triangle.branch", Theme.limited)
        }
        let done = max(0, alert.status.stage + 1)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(color.gradient, in: .circle)
                    .contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.headline)
                    Text(text)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            if alert.status.stage >= 0 {
                TripBar(done: done, progress: alert.progress, active: alert.status.isActive, color: color)
            }
        }
        .padding(14)
        .background(color.opacity(0.12), in: .rect(cornerRadius: 22, style: .continuous))
        .animation(.smooth(duration: 0.5), value: alert.status)
    }

    private func changedNote(from: Hospital, reason: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "arrow.uturn.right")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.limited)
                .frame(width: 32, height: 32)
                .background(Theme.limited.opacity(0.14), in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text("Changed from \(from.shortName)").font(.subheadline.weight(.semibold))
                Text("\(from.shortName) couldn't take them (\(reason.lowercased())), so the crew chose \(hospital.shortName), which is ready.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Four parts — picked up, ER alerted, team ready, drive — as one segmented capsule.
private struct TripBar: View {
    /// Parts complete (0–4).
    let done: Int
    /// Share of the drive covered, for the last part.
    let progress: Double
    let active: Bool
    let color: Color
    @State private var breathe = false

    private static let names = ["Picked up", "ER alerted", "Team ready", "On the road"]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<4) { i in
                segment(i)
            }
        }
        .frame(height: 8)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) { breathe = true }
        }
        .animation(.smooth(duration: 0.6), value: done)
        .animation(.smooth(duration: 1), value: progress)
        .accessibilityElement()
        .accessibilityLabel("Trip")
        .accessibilityValue(done >= 4 ? "Arrived" : "\(Self.names[min(3, done)]) under way, \(Int(progress * 100)) percent of the drive covered")
    }

    private func segment(_ i: Int) -> some View {
        // The drive is the last part, and it runs from the start: fill it by distance.
        let fraction: Double = i < done ? 1 : i == 3 ? min(1, max(0, progress)) : 0
        let current = active && i == min(3, done)
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(color.opacity(0.18))
                if current && i < 3 {
                    Capsule().fill(color.opacity(breathe ? 0.55 : 0.25))
                }
                Capsule().fill(color.gradient)
                    .frame(width: geo.size.width * fraction)
            }
        }
    }
}

// MARK: - Hospital

/// Where they are going, and the things a relative can do about it.
private struct HospitalCard: View {
    let alert: PreAlert
    let hospital: Hospital
    enum HeroSize { case fixed, fill, none }
    /// `.fill` lets the picture take whatever height the column has spare.
    var hero: HeroSize = .fixed
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if hero != .none {
                HospitalHero(hospital: hospital)
                    .frame(minHeight: 110, idealHeight: 110, maxHeight: hero == .fill ? .infinity : 140)
                    .clipShape(.rect(cornerRadius: 20, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(hospital.name)
                    .font(.title3.weight(.bold))
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(hospital.area) · \(hospital.ownership.isGovernment ? "Government hospital" : "Private hospital")")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                FlowLayout(spacing: 6) {
                    if hospital.ownership.isGovernment {
                        StatusBadge(text: "Free or low-cost care", color: Theme.ready)
                    } else {
                        StatusBadge(text: "Deposit usually needed", color: Theme.limited)
                    }
                    if hospital.schemes {
                        StatusBadge(text: "Ayushman Bharat: cashless", color: Theme.route)
                    }
                }
            }
            actions
            Divider()
            deskCode
            Divider()
            comingRow
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panelSurface(.rect(cornerRadius: NavMetrics.cardRadius, style: .continuous))
    }

    private var actions: some View {
        HStack(spacing: 10) {
            Button {
                hospital.mapItem.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
            } label: {
                Label("Directions", systemImage: "car.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .tint(Theme.route)

            if let url = callURL {
                Link(destination: url) {
                    Label("Call", systemImage: "phone.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
            }
        }
        .controlSize(.large)
        .fontWeight(.semibold)
    }

    private var callURL: URL? {
        hospital.phone.flatMap { URL(string: "tel:\($0.filter { $0.isNumber || $0 == "+" })") }
    }

    /// What to say at the desk: the case number links the relative to the patient without a name.
    private var deskCode: some View {
        HStack(spacing: 12) {
            IconTile(symbol: "person.text.rectangle.fill", color: .indigo, size: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text("At the desk, give this number")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text(alert.caseCode)
                    .font(.title3.weight(.bold).monospaced())
                    .textSelection(.enabled)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    /// Lets the ER know someone is coming, so a nurse can look out for them.
    private var comingRow: some View {
        HStack(spacing: 12) {
            IconTile(symbol: "figure.walk.arrival", color: alert.familyArrival == nil ? .gray : Theme.family, size: 36)
            VStack(alignment: .leading, spacing: 1) {
                if let f = alert.familyArrival {
                    Text("The ER expects you")
                        .font(.subheadline.weight(.semibold))
                    Text("Around \(f.formatted(date: .omitted, time: .shortened))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Going there?")
                        .font(.subheadline.weight(.semibold))
                    Text("Let the ER look out for you.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            Menu {
                Section("I'll be there in") {
                    ForEach([15, 30, 45, 60, 90], id: \.self) { m in
                        Button("About \(m) min") {
                            withAnimation(.smooth) { app.familyComing(alert.id, at: .now.addingTimeInterval(Double(m) * 60)) }
                        }
                    }
                }
                if alert.familyArrival != nil {
                    Button("I'm Not Coming Yet", systemImage: "xmark", role: .destructive) {
                        withAnimation(.smooth) { app.familyComing(alert.id, at: nil) }
                    }
                }
            } label: {
                Text(alert.familyArrival == nil ? "Tell ER" : "Change")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 4)
            }
            .buttonStyle(.glass)
            .disabled(!alert.status.isActive && alert.status != .arrived)
        }
        .sensoryFeedback(.success, trigger: alert.familyArrival)
    }
}

// MARK: - Checklist

struct BringItem: Identifiable {
    let id: String
    let symbol: String
    let color: Color
    let title: String
    let detail: String
}

/// What to bring, adjusted to the hospital (cashless schemes, deposits). Ticked items stay
/// ticked for the case; a collapsed checklist becomes a small pill with the count.
private struct BringChecklist: View {
    let hospital: Hospital
    @Binding var packed: Set<BringItem.ID>
    @Binding var expanded: Bool
    var collapsible: Bool
    @Namespace private var glass

    private var items: [BringItem] {
        [
            BringItem(id: "id", symbol: "person.text.rectangle.fill", color: .indigo,
                      title: "Photo ID", detail: "Aadhaar or any ID, yours and theirs"),
            BringItem(id: "card", symbol: "creditcard.fill", color: Theme.route,
                      title: hospital.schemes ? "Ayushman or insurance card" : "Insurance card",
                      detail: hospital.schemes ? "Treatment here can be cashless" : "For the insurance desk"),
            BringItem(id: "meds", symbol: "pills.fill", color: .pink,
                      title: "Their medicines", detail: "The strips, or a photo of each"),
            BringItem(id: "reports", symbol: "doc.text.fill", color: .teal,
                      title: "Old reports", detail: "Prescriptions, ECGs, discharge papers"),
            BringItem(id: "money", symbol: "indianrupeesign", color: Theme.ready,
                      title: "Some money", detail: hospital.ownership.isGovernment ? "For small costs and food" : "Private hospitals ask for a deposit"),
            BringItem(id: "charger", symbol: "battery.100percent.bolt", color: .gray,
                      title: "Phone and charger", detail: "It can be a long wait"),
        ]
    }

    var body: some View {
        GlassEffectContainer(spacing: 12) {
            if expanded {
                card
                    .glassEffectID("checklist", in: glass)
            } else {
                pill
                    .glassEffectID("checklist", in: glass)
            }
        }
    }

    private var count: String { "\(packed.count) of \(items.count)" }

    private var card: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ProgressRing(fraction: Double(packed.count) / Double(items.count))
                VStack(alignment: .leading, spacing: 0) {
                    Text("What to Bring").font(.headline)
                    Text(packed.count == items.count ? "All packed" : "\(count) packed")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                }
                Spacer(minLength: 0)
                if collapsible {
                    Button("Hide", systemImage: "chevron.down") { expanded = false }
                        .labelStyle(.iconOnly)
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 32, height: 32)
                        .background(.fill.tertiary, in: .circle)
                        .buttonStyle(.plain)
                }
            }
            VStack(spacing: 2) {
                ForEach(items) { item in
                    row(item)
                }
            }
        }
        .padding(16)
        .panelSurface(.rect(cornerRadius: NavMetrics.cardRadius, style: .continuous))
    }

    private func row(_ item: BringItem) -> some View {
        let on = packed.contains(item.id)
        return Button {
            withAnimation(.snappy) {
                if on { packed.remove(item.id) } else { packed.insert(item.id) }
            }
        } label: {
            HStack(spacing: 12) {
                IconTile(symbol: item.symbol, color: item.color, size: 32)
                    .opacity(on ? 0.45 : 1)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title)
                        .font(.subheadline.weight(.semibold))
                        .strikethrough(on, color: .secondary)
                        .foregroundStyle(on ? .secondary : .primary)
                    Text(item.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                Spacer(minLength: 4)
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(on ? Theme.ready : Color.secondary.opacity(0.5))
                    .contentTransition(.symbolEffect(.replace))
            }
            .padding(.vertical, 6)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: on)
        .accessibilityValue(on ? "Packed" : "Not packed")
    }

    private var pill: some View {
        Button { expanded = true } label: {
            HStack(spacing: 10) {
                ProgressRing(fraction: Double(packed.count) / Double(items.count), size: 26)
                Text("What to Bring").font(.subheadline.weight(.semibold))
                Text(count).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                Image(systemName: "chevron.up").font(.footnote.weight(.bold)).foregroundStyle(.secondary)
            }
            .padding(.leading, 10)
            .padding(.trailing, 16)
            .frame(height: 52)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
    }
}

private struct ProgressRing: View {
    let fraction: Double
    var size: CGFloat = 36

    var body: some View {
        ZStack {
            Circle().stroke(Theme.ready.opacity(0.2), lineWidth: size * 0.14)
            Circle()
                .trim(from: 0, to: max(0.001, fraction))
                .stroke(Theme.ready, style: StrokeStyle(lineWidth: size * 0.14, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if fraction >= 1 {
                Image(systemName: "checkmark")
                    .font(.system(size: size * 0.38, weight: .bold))
                    .foregroundStyle(Theme.ready)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .frame(width: size, height: size)
        .animation(.smooth, value: fraction)
        .accessibilityHidden(true)
    }
}

// MARK: - Map buttons

/// Share, re-centre and data sources, stacked in one glass capsule like the Maps controls.
private struct MapButtons: View {
    let alert: PreAlert
    let hospital: Hospital
    var onRecenter: () -> Void
    var showSources: () -> Void

    private var shareText: String {
        let link = "https://maps.apple.com/?ll=\(hospital.coordinate.latitude),\(hospital.coordinate.longitude)&q=\(hospital.name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")"
        let when = alert.status == .arrived
            ? "They've reached \(hospital.name), \(hospital.area)."
            : "The ambulance is taking them to \(hospital.name), \(hospital.area), arriving about \(alert.arrival.formatted(date: .omitted, time: .shortened))."
        return "\(when) At the desk, give case number \(alert.caseCode).\n\(link)"
    }

    var body: some View {
        VStack(spacing: 0) {
            ShareLink(item: shareText) {
                Image(systemName: "square.and.arrow.up")
                    .offset(y: -1)
                    .frame(width: 52, height: 50)
            }
            .accessibilityLabel("Share with Family")
            Divider().frame(width: 28)
            Button(action: onRecenter) {
                Image(systemName: "location.fill").frame(width: 52, height: 50)
            }
            .accessibilityLabel("Show Whole Route")
            Divider().frame(width: 28)
            Button(action: showSources) {
                Image(systemName: "info").frame(width: 52, height: 50)
            }
            .accessibilityLabel("Data Sources")
        }
        .font(.title3.weight(.medium))
        .foregroundStyle(.primary)
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
    }
}

private struct CircleGlassButton: View {
    let title: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(title, systemImage: symbol, action: action)
            .labelStyle(.iconOnly)
            .font(.title3.weight(.semibold))
            .frame(width: 52, height: 52)
            .contentShape(.circle)
            .glassEffect(.regular.interactive(), in: .circle)
            .buttonStyle(.plain)
    }
}

// MARK: - Privacy

// MARK: - Waiting

/// Before any ambulance has a hospital: the city's hospitals on the map, and a calm explanation.
private struct WaitingView: View {
    var onExit: (() -> Void)?
    var onDemo: () -> Void
    var showSources: () -> Void

    var body: some View {
        VStack {
            HStack {
                if let onExit {
                    CircleGlassButton(title: "Choose Role", symbol: "chevron.backward", action: onExit)
                }
                Spacer()
                CircleGlassButton(title: "Data Sources", symbol: "info", action: showSources)
            }
            Spacer()
            VStack(spacing: 18) {
                Image(systemName: "figure.2.and.child.holdinghands")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 84, height: 84)
                    .background(Theme.family.gradient, in: .circle)
                    .shadow(color: Theme.family.opacity(0.35), radius: 10, y: 5)
                VStack(spacing: 6) {
                    Text("Waiting for the Ambulance")
                        .font(.title2.weight(.bold))
                    Text("When the crew picks a hospital, you'll see where they're going, when they'll arrive and what to bring.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button(action: onDemo) {
                    Label("Play a Demo Journey", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .tint(Theme.family)
                .controlSize(.large)
                .fontWeight(.semibold)
            }
            .padding(28)
            .frame(maxWidth: 420)
            .glassEffect(.regular, in: .rect(cornerRadius: NavMetrics.cardRadius + 4, style: .continuous))
            Spacer()
        }
    }
}

/// A picture of the hospital: Look Around where Apple has street imagery, otherwise a tilted
/// 3D map of the building with its badge.
private struct HospitalHero: View {
    let hospital: Hospital
    @State private var scene: MKLookAroundScene?

    var body: some View {
        ZStack {
            Map(initialPosition: .camera(MapCamera(centerCoordinate: hospital.coordinate, distance: 650, heading: 20, pitch: 60)),
                interactionModes: []) {
                Annotation(hospital.shortName, coordinate: hospital.coordinate, anchor: .center) {
                    HospitalBadge(size: 32)
                }
                .annotationTitles(.hidden)
            }
            .mapStyle(.standard(elevation: .realistic, pointsOfInterest: .excludingAll))
            .mapControlVisibility(.hidden)

            if let scene {
                LookAroundPreview(initialScene: scene, allowsNavigation: true, showsRoadLabels: true,
                                  pointsOfInterest: .including([.hospital]), badgePosition: .bottomTrailing)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity)
        .animation(.smooth, value: scene != nil)
        .task(id: hospital.id) {
            scene = try? await MKLookAroundSceneRequest(coordinate: hospital.coordinate).scene
        }
    }
}
