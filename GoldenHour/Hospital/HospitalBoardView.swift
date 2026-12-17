import MapKit
import SwiftUI

/// The emergency department's board: a summary of what is coming, a card per incoming
/// patient, and the hospital's own readiness in a trailing inspector.
struct HospitalBoardView: View {
    var isStandaloneWindow = false
    var onExit: (() -> Void)? = nil

    @Environment(AppModel.self) private var app
    @Environment(\.openWindow) private var openWindow
    @State private var showSources = false
    @State private var showReadiness = true

    var body: some View {
        NavigationStack {
            Group {
                if let h = app.boardHospital {
                    BoardContent(hospital: h, subtitle: app.boardHospitalID == nil ? "Emergency Department · following the demo patient" : "Emergency Department · \(h.area)") {
                        hospitalMenu
                    }
                    // The hospital's name lives in the page, so the bar stays a clean glass strip
                    // instead of collapsing a large title over the cards.
                    .navigationTitle(h.shortName)
                    .toolbarTitleDisplayMode(.inline)
                    .toolbar(removing: .title)
                        .inspector(isPresented: $showReadiness) {
                            ReadinessEditor(hospital: h)
                                .inspectorColumnWidth(min: 340, ideal: 380, max: 460)
                        }
                } else {
                    ContentUnavailableView("No Hospital Selected", systemImage: "cross.case")
                }
            }
            .toolbar {
                if let onExit {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Choose Role", systemImage: "chevron.backward", action: onExit)
                    }
                }
                WorkspaceToolbar(companionWindow: nil,
                                 companionTitle: "Open Ambulance View",
                                 openWindow: openWindow,
                                 showSources: { showSources = true })
                ToolbarSpacer(.fixed, placement: .primaryAction)
                ToolbarItem(placement: .primaryAction) {
                    Button("Readiness", systemImage: "sidebar.trailing") { showReadiness.toggle() }
                }
            }
        }
        .sheet(isPresented: $showSources) { DataSourcesView().environment(app) }
    }

    @ViewBuilder
    private var hospitalMenu: some View {
        Button {
            app.boardHospitalID = nil
        } label: {
            Label("Follow Demo Patient", systemImage: "dot.radiowaves.left.and.right")
        }
        ForEach(Region.allCases, id: \.self) { region in
            Section(region.rawValue) {
                ForEach(app.hospitals.filter { $0.region == region }) { hh in
                    Button(hh.shortName) { app.boardHospitalID = hh.id }
                }
            }
        }
    }
}

// MARK: - Board

/// Large page title shared by both columns, so "KEM" and "Readiness" sit on one line.
struct BoardTitle<Trailing: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title).font(.largeTitle.weight(.bold))
                trailing
            }
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(minHeight: 64, alignment: .topLeading)
        .padding(.top, 4)
    }
}

private struct BoardContent<HospitalMenu: View>: View {
    let hospital: Hospital
    let subtitle: String
    @ViewBuilder var hospitalMenu: HospitalMenu
    @Environment(AppModel.self) private var app

    private var header: some View {
        BoardTitle(title: hospital.shortName, subtitle: subtitle) {
            Menu { hospitalMenu } label: {
                Image(systemName: "chevron.down.circle.fill")
                    .font(.title2)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.secondary)
            }
            .accessibilityLabel("Choose Hospital")
        }
    }

    @Namespace private var mapSpace
    @State private var expandedID: UUID?

    var body: some View {
        let list = app.incoming(for: hospital.id)
        let expanded = list.first { $0.id == expandedID }
        ZStack {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                SummaryStrip(hospital: hospital, alerts: list)
                if list.isEmpty {
                    EmptyBoard(hospital: hospital)
                        .transition(.opacity)
                } else {
                    ForEach(list) { alert in
                        IncomingCard(alert: alert, hospital: hospital, mapSpace: mapSpace,
                                     mapExpanded: expandedID == alert.id,
                                     onExpandMap: { withAnimation(.spring(duration: 0.5, bounce: 0.12)) { expandedID = alert.id } })
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))

            if let expanded {
                Rectangle()
                    .fill(.black.opacity(0.25))
                    .ignoresSafeArea()
                    .onTapGesture(perform: collapse)
                    .transition(.opacity)
                ExpandedAlertMap(alert: expanded, hospital: hospital, onClose: collapse)
                    .matchedGeometryEffect(id: expanded.id, in: mapSpace)
                    .padding(20)
                    .zIndex(1)
            }
        }
        .animation(.smooth(duration: 0.35), value: list.map(\.id))
        .onChange(of: list.map(\.id)) { _, ids in
            if let e = expandedID, !ids.contains(e) { expandedID = nil }
        }
    }

    private func collapse() {
        withAnimation(.spring(duration: 0.45, bounce: 0.1)) { expandedID = nil }
    }
}

/// Four tiles across the top: what is coming, when, and the two things the ER most often runs out of.
private struct SummaryStrip: View {
    let hospital: Hospital
    let alerts: [PreAlert]
    @Environment(AppModel.self) private var app

    var body: some View {
        let r = app.readiness[hospital.id] ?? Readiness()
        let active = alerts.filter(\.status.isActive)
        let next = active.map(\.arrival).min()
        let newCount = alerts.filter { $0.status == .sent }.count
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 14)], spacing: 14) {
            SummaryTile(symbol: "light.beacon.max.fill", tint: Theme.critical, title: "Incoming") {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(active.count)").contentTransition(.numericText())
                    if newCount > 0 {
                        Text("\(newCount) new")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(Theme.critical, in: .capsule)
                    }
                }
            }
            SummaryTile(symbol: "timer", tint: Theme.route, title: "Next Arrival") {
                if let next {
                    Text(timerInterval: Date.now...max(Date.now.addingTimeInterval(1), next), countsDown: true)
                } else {
                    Text("—").foregroundStyle(.tertiary)
                }
            }
            SummaryTile(symbol: "bed.double.fill", tint: bedColor(r.icu), title: "ICU Beds") {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("\(r.icu.free)").foregroundStyle(r.icu.free == 0 ? Theme.critical : .primary)
                        .contentTransition(.numericText())
                    Text("of \(r.icu.total)").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                }
            }
            SummaryTile(symbol: r.diverting ? "arrow.uturn.right" : "waveform.path.ecg", tint: loadColor(r), title: "ER Load") {
                Text(r.diverting ? "Diverting" : r.erLoad.label)
                    .foregroundStyle(r.diverting ? Theme.critical : .primary)
            }
        }
    }

    private func bedColor(_ b: BedCount) -> Color {
        b.free == 0 ? Theme.critical : b.free == 1 ? Theme.limited : Theme.ready
    }

    private func loadColor(_ r: Readiness) -> Color {
        if r.diverting { return Theme.critical }
        return ERLoadGauge.color(r.erLoad)
    }
}

private struct SummaryTile<Value: View>: View {
    let symbol: String
    let tint: Color
    let title: String
    @ViewBuilder var value: Value

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 42, height: 42)
                .background(tint.opacity(0.14), in: .circle)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.subheadline).foregroundStyle(.secondary)
                value.font(.title2.weight(.bold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

private struct EmptyBoard: View {
    let hospital: Hospital

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "dot.radiowaves.left.and.right")
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(Theme.route)
                .symbolEffect(.variableColor.iterative.dimInactiveLayers, options: .repeating)
                .frame(width: 104, height: 104)
                .background(Theme.route.opacity(0.12), in: .circle)
            VStack(spacing: 6) {
                Text("No Patients on the Way").font(.title2.weight(.bold))
                Text("When a crew chooses \(hospital.shortName), the patient, arrival time and what to prepare appear here and on the Lock Screen.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 72)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 28, style: .continuous))
    }
}

// MARK: - Incoming card

struct IncomingCard: View {
    let alert: PreAlert
    let hospital: Hospital
    var mapSpace: Namespace.ID
    var mapExpanded = false
    var onExpandMap: () -> Void = {}
    @Environment(AppModel.self) private var app
    @State private var showHandover = false

    private var tint: Color { alert.condition.tint }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 16) {
                    miniMap.frame(width: 280, height: 236)
                    vitals
                }
                VStack(alignment: .leading, spacing: 16) {
                    miniMap.frame(height: 200)
                    vitals
                }
            }
            prepare
            handover
            actions
        }
        .padding(20)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 28, style: .continuous))
        .overlay {
            if alert.status == .sent {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .strokeBorder(Theme.critical, lineWidth: 2.5)
            }
        }
        .opacity(isDone ? 0.55 : 1)
        .animation(.smooth(duration: 0.3), value: alert.status)
        .task {
            try? await Task.sleep(for: .seconds(4))
            app.markSeen(alert.id)
        }
    }

    private var isDone: Bool {
        switch alert.status { case .arrived, .diverted: true; default: false }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: alert.condition.symbol)
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 56, height: 56)
                .background(tint.gradient, in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(alert.condition.title).font(.title2.weight(.bold))
                    statusBadge
                }
                Text(alert.patientSummary + (alert.modifiers.conscious ? " · conscious" : " · unresponsive"))
                    .font(.body)
                    .foregroundStyle(.secondary)
                Text("\(alert.caseCode) · \(alert.unit) · pre-alert \(alert.sentAt.formatted(.relative(presentation: .named)))")
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
                if let f = alert.familyArrival {
                    Label("Family arriving about \(f.formatted(date: .omitted, time: .shortened))",
                          systemImage: "figure.2.and.child.holdinghands")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.family)
                        .transition(.opacity)
                }
            }
            Spacer(minLength: 12)
            if alert.status.isActive {
                VStack(alignment: .trailing, spacing: 0) {
                    Text("Arrives in").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                    Text(timerInterval: Date.now...max(Date.now.addingTimeInterval(1), alert.arrival), countsDown: true)
                        .font(.system(size: 46, weight: .bold).monospacedDigit())
                        .foregroundStyle(tint)
                        .multilineTextAlignment(.trailing)
                        .frame(minWidth: 140, alignment: .trailing)
                    Text("\(alert.arrival.formatted(date: .omitted, time: .shortened)) · range \(alert.etaLow)–\(alert.etaHigh) min")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var statusBadge: some View {
        let (text, color): (String, Color) = switch alert.status {
        case .sent: ("New", Theme.critical)
        case .seen: ("Seen", Theme.limited)
        case .accepted: ("Accepted", Theme.ready)
        case .arrived: ("Arrived", Theme.ready)
        case .diverted: ("Diverted", Theme.unverified)
        }
        return StatusBadge(text: text, color: color)
    }

    // MARK: Map

    /// The card's map. Tapping it grows it into a large interactive map (matched geometry);
    /// a placeholder keeps the card's layout still while the map is out.
    @ViewBuilder
    private var miniMap: some View {
        if mapExpanded {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(.tertiarySystemGroupedBackground))
        } else {
            AlertMap(alert: alert, hospital: hospital, interactive: false)
                .overlay(alignment: .topTrailing) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 32, height: 32)
                        .glassEffect(.regular, in: .circle)
                        .padding(8)
                }
                .clipShape(.rect(cornerRadius: 20, style: .continuous))
                .matchedGeometryEffect(id: alert.id, in: mapSpace)
                .contentShape(.rect(cornerRadius: 20))
                .onTapGesture(perform: onExpandMap)
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("Expand map")
        }
    }

    // MARK: Vitals

    private var vitals: some View {
        let v = alert.vitals
        let h = alert.vitalsHistory
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Vitals").font(.headline)
                Spacer()
                TimelineView(.periodic(from: .now, by: 15)) { _ in
                    Text("Updated \(v.time.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated)))")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                VitalTile(symbol: "heart.fill", label: "Heart Rate", value: "\(v.hr)", unit: "bpm", critical: v.hrCritical, history: h.map { Double($0.hr) })
                VitalTile(symbol: "waveform.path.ecg", label: "BP", value: v.bpText, unit: "mmHg", critical: v.bpCritical, history: h.map { Double($0.sys) })
                VitalTile(symbol: "drop.fill", label: "SpO₂", value: "\(v.spo2)", unit: "%", critical: v.spo2Critical, history: h.map { Double($0.spo2) })
                VitalTile(symbol: "lungs.fill", label: "Resp.", value: "\(v.rr)", unit: "/min", critical: v.rr > 30 || v.rr < 10, history: h.map { Double($0.rr) })
                VitalTile(symbol: "brain.head.profile.fill", label: "GCS", value: "\(v.gcs)", unit: "/15", critical: v.gcsCritical, history: h.map { Double($0.gcs) })
                goldenHourTile
            }
        }
    }

    private var goldenHourTile: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let minutes = Int(ctx.date.timeIntervalSince(alert.incidentStart) / 60)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Image(systemName: "hourglass").font(.caption.weight(.bold)).foregroundStyle(Theme.gold)
                    Text("Golden Hour").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                HStack(alignment: .center, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text("\(minutes)")
                            .font(.title2.weight(.bold).monospacedDigit())
                            .contentTransition(.numericText())
                        Text("min").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    GoldenHourRing(start: alert.incidentStart, size: 30, lineWidth: 4, showsLabel: false)
                }
                Color.clear.frame(height: 14)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.gold.opacity(0.13), in: .rect(cornerRadius: 16, style: .continuous))
        }
    }

    // MARK: Prepare

    private var prepare: some View {
        let ready = alert.status.stage >= 2
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Prepare Now").font(.headline)
                Spacer()
                if ready {
                    Label("Team assembling", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.ready)
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 10)], spacing: 10) {
                ForEach(Array(alert.resourceAsks.enumerated()), id: \.offset) { _, ask in
                    PrepareTile(text: ask, ready: ready)
                }
            }
        }
    }

    // MARK: Handover

    private var handover: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(.smooth(duration: 0.3)) { showHandover.toggle() }
            } label: {
                HStack {
                    Image(systemName: "list.clipboard.fill").foregroundStyle(Theme.route)
                    Text("ATMIST Handover").font(.headline).foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(showHandover ? 0 : -90))
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

            if showHandover {
                VStack(spacing: 0) {
                    ForEach(Array(alert.atmist.enumerated()), id: \.offset) { i, row in
                        HStack(alignment: .center, spacing: 12) {
                            Text(row.0)
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(Theme.route)
                                .frame(width: 26, height: 26)
                                .background(Theme.route.opacity(0.14), in: .circle)
                            Text(row.1)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .frame(width: 140, alignment: .leading)
                            Text(row.2)
                                .font(.subheadline.weight(.medium))
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 9)
                        if i < alert.atmist.count - 1 { Divider().padding(.leading, 38) }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 4)
                .background(Color(.tertiarySystemGroupedBackground), in: .rect(cornerRadius: 16, style: .continuous))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    // MARK: Actions

    @ViewBuilder
    private var actions: some View {
        switch alert.status {
        case .sent, .seen:
            HStack(spacing: 12) {
                Menu {
                    ForEach(["No ICU bed", "Cath lab busy", "CT down", "ER saturated", "Specialist unavailable"], id: \.self) { r in
                        Button(r) { withAnimation(.smooth) { app.divert(alert.id, reason: r) } }
                    }
                } label: {
                    Label("Divert", systemImage: "arrow.uturn.right")
                        .frame(minWidth: 140)
                }
                .buttonStyle(.glass)
                .tint(Theme.critical)
                Button {
                    withAnimation(.smooth) { app.accept(alert.id) }
                } label: {
                    Label("Accept and Assemble Team", systemImage: "checkmark")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .tint(Theme.ready)
            }
            .controlSize(.extraLarge)
            .fontWeight(.semibold)
        case .accepted:
            outcome(title: "Accepted · \(alert.bay ?? "bay pending")",
                    detail: "The crew can see the team is assembling.",
                    symbol: "checkmark.seal.fill", color: Theme.ready)
        case .arrived:
            outcome(title: "Patient arrived",
                    detail: "Complete handover at \(alert.bay ?? "triage").",
                    symbol: "figure.walk.arrival", color: Theme.ready)
        case .diverted(let r):
            outcome(title: "Diverted · \(r)", detail: "The crew was re-routed to the next ready hospital.",
                    symbol: "arrow.uturn.right.circle.fill", color: Theme.unverified)
        }
    }

    private func outcome(title: String, detail: String, symbol: String, color: Color) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(color)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(color.opacity(0.12), in: .rect(cornerRadius: 18, style: .continuous))
    }
}

// MARK: - Pieces

/// How far the ambulance has come: a filled track with the hospital at the end.
private struct JourneyBar: View {
    let progress: Double
    let tint: Color

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "light.beacon.max.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(tint)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.primary.opacity(0.12))
                    Capsule().fill(tint.gradient)
                        .frame(width: max(8, geo.size.width * min(1, max(0, progress))))
                }
            }
            .frame(height: 6)
            Image(systemName: "cross.circle.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.ready)
            Text("\(Int(progress * 100))%")
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 34, alignment: .trailing)
        }
        .animation(.smooth, value: progress)
        .accessibilityElement()
        .accessibilityLabel("Journey")
        .accessibilityValue("\(Int(progress * 100)) percent of the way")
    }
}

private struct PrepareTile: View {
    let text: String
    let ready: Bool

    private var symbol: String {
        let t = text.lowercased()
        let words = Set(t.split(whereSeparator: { !$0.isLetter }).map(String.init))
        if t.contains("trauma") { return "cross.case.fill" }
        if t.contains("venom") { return "cross.vial.fill" }
        if t.contains("ventilat") || t.contains("airway") { return "lungs.fill" }
        if t.contains("cath") || t.contains("cardi") { return "heart.fill" }
        if t.contains("blood") || t.contains("transfus") || t.contains("neg") { return "drop.fill" }
        if words.contains("ct") || t.contains("stroke") || t.contains("neuro") { return "brain.head.profile.fill" }
        if t.contains("theatre") || t.contains("surg") || words.contains("ot") { return "scissors" }
        if t.contains("burn") { return "flame.fill" }
        if t.contains("icu") || t.contains("bed") { return "bed.double.fill" }
        return "stethoscope"
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background((ready ? Theme.ready : Theme.route).gradient, in: .rect(cornerRadius: 10, style: .continuous))
                .accessibilityHidden(true)
            Text(text)
                .font(.subheadline.weight(.medium))
                .lineLimit(2)
            Spacer(minLength: 6)
            Image(systemName: ready ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(ready ? Theme.ready : Color.secondary.opacity(0.5))
                .contentTransition(.symbolEffect(.replace))
        }
        .padding(10)
        .background(Color(.tertiarySystemGroupedBackground), in: .rect(cornerRadius: 16, style: .continuous))
        .animation(.snappy, value: ready)
        .accessibilityElement(children: .combine)
        .accessibilityValue(ready ? "Ready" : "Requested")
    }
}

struct VitalTile: View {
    let symbol: String
    let label: String
    let value: String
    let unit: String
    let critical: Bool
    let history: [Double]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(critical ? Theme.critical : .secondary)
                Text(label).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if critical {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption2)
                        .foregroundStyle(Theme.critical)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.title2.weight(.bold).monospacedDigit())
                    .foregroundStyle(critical ? Theme.critical : .primary)
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(unit).font(.caption).foregroundStyle(.secondary)
            }
            if history.count > 2 {
                Sparkline(values: Array(history.suffix(20)), color: critical ? Theme.critical : Theme.route)
                    .frame(height: 18)
            } else {
                Color.clear.frame(height: 18)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(critical ? AnyShapeStyle(Theme.critical.opacity(0.12)) : AnyShapeStyle(Color(.tertiarySystemGroupedBackground)),
                    in: .rect(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityValue(critical ? "\(value) \(unit), critical" : "\(value) \(unit)")
    }
}

// MARK: - Alert map

/// The route, the hospital and the ambulance, with the journey bar along the bottom.
private struct AlertMap: View {
    let alert: PreAlert
    let hospital: Hospital
    var interactive: Bool

    var body: some View {
        Map(initialPosition: .automatic, interactionModes: interactive ? .all : []) {
            if alert.remainingRoute.count > 1 {
                RouteLine(coordinates: alert.remainingRoute, active: true, width: interactive ? 8 : 5)
            }
            Annotation(hospital.shortName, coordinate: hospital.coordinate, anchor: .center) {
                HospitalBadge(size: interactive ? 34 : 26)
            }
            .annotationTitles(interactive ? .automatic : .hidden)
            Annotation("Ambulance", coordinate: alert.ambulance, anchor: .center) {
                AmbulanceMarker(heading: alert.heading, size: interactive ? 40 : 28)
            }
            .annotationTitles(.hidden)
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll, showsTraffic: true))
        .mapControls { if interactive { MapCompass(); MapScaleView() } }
        // Frame the route above the journey bar so neither end hides under it.
        .safeAreaPadding(.bottom, interactive ? 84 : 56)
        .safeAreaPadding(.top, 12)
        .overlay(alignment: .bottom) {
            JourneyBar(progress: alert.progress, tint: Theme.route)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .glassEffect(.regular, in: .rect(cornerRadius: 16, style: .continuous))
                .frame(maxWidth: interactive ? 420 : .infinity)
                .padding(interactive ? 16 : 8)
        }
    }
}

/// Hospital destination on the board's maps: a round white-rimmed badge with a cross,
/// like a hospital point of interest in Apple Maps.
struct HospitalBadge: View {
    var size: CGFloat = 26

    var body: some View {
        Image(systemName: "cross.fill")
            .font(.system(size: size * 0.46, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Theme.critical.gradient, in: .circle)
            .overlay(Circle().strokeBorder(.white, lineWidth: max(2, size * 0.09)))
            .shadow(color: .black.opacity(0.3), radius: 3, y: 1.5)
            .accessibilityLabel("Hospital")
    }
}

/// The card's map grown to fill the board, with the patient and arrival on top.
private struct ExpandedAlertMap: View {
    let alert: PreAlert
    let hospital: Hospital
    let onClose: () -> Void

    var body: some View {
        AlertMap(alert: alert, hospital: hospital, interactive: true)
            .overlay(alignment: .top) {
                HStack(alignment: .top) {
                    HStack(spacing: 12) {
                        Image(systemName: alert.condition.symbol)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .background(alert.condition.tint.gradient, in: .circle)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(alert.condition.title).font(.headline)
                            Text("\(alert.unit) → \(hospital.shortName)")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        if alert.status.isActive {
                            Divider().frame(height: 32).padding(.horizontal, 4)
                            Text(timerInterval: Date.now...max(Date.now.addingTimeInterval(1), alert.arrival), countsDown: true)
                                .font(.title2.weight(.bold).monospacedDigit())
                                .foregroundStyle(alert.condition.tint)
                        }
                    }
                    .padding(.leading, 8).padding(.trailing, 18).padding(.vertical, 8)
                    .glassEffect(.regular, in: .capsule)
                    Spacer()
                    Button(action: onClose) {
                        Image(systemName: "arrow.down.right.and.arrow.up.left")
                            .font(.system(size: 17, weight: .semibold))
                            .frame(width: 48, height: 48)
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .accessibilityLabel("Minimise map")
                }
                .padding(16)
            }
            .clipShape(.rect(cornerRadius: 28, style: .continuous))
            .shadow(color: .black.opacity(0.2), radius: 24, y: 8)
    }
}
