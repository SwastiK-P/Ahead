import SwiftUI

// MARK: - En route

/// Panel version of the trip details, for the sidebar.
struct EnRoutePanel: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        EnRouteDetailsList()
            .navigationTitle(app.crew.chosen?.hospital.shortName ?? "En Route")
            .navigationSubtitle(app.crew.chosen.map { "En route · \($0.hospital.area)" } ?? "")
    }
}

/// Pre-alert timeline, vitals and requested preparation for the current trip.
struct EnRouteDetailsList: View {
    @Environment(AppModel.self) private var app
    @State private var confirmCancel = false
    private var crew: CrewSession { app.crew }

    var body: some View {
        List {
            Group {
                Section {
                    HStack(spacing: 14) {
                        GoldenHourRing(start: crew.incidentStart, size: 48, lineWidth: 5)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(crew.condition?.title ?? "Case").font(.headline)
                            Text("\(crew.caseCode) · \(crew.modifiers.age.title) \(crew.modifiers.sex.title)")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                    if crew.plan?.viaDetour == true {
                        Label("Route avoids flooding", systemImage: "water.waves")
                            .foregroundStyle(Theme.flood)
                    }
                }

                VitalsSection()

                if let asks = crew.alert?.resourceAsks, !asks.isEmpty {
                    let ready = (crew.alert?.status.stage ?? 0) >= 2
                    Section {
                        ForEach(asks, id: \.self) { PrepRow(text: $0, ready: ready) }
                    } header: {
                        Text("Requested Preparation")
                    } footer: {
                        Text(ready ? "The ER has accepted and is preparing these." : "Sent with the pre-alert. Marked ready once the ER accepts.")
                    }
                }

                // Case actions: one clear primary action, and cancel kept quiet below it.
                Section {
                    VStack(spacing: 6) {
                        Button { Task { await crew.rerankFromHere() } } label: {
                            Label("Re-rank from Here", systemImage: "arrow.triangle.2.circlepath")
                                .font(.body.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glass)
                        .controlSize(.large)

                        Button("Cancel Case", role: .destructive) { confirmCancel = true }
                            .font(.subheadline.weight(.medium))
                            .buttonStyle(.borderless)
                            .padding(.vertical, 8)
                            .confirmationDialog("Cancel this case?", isPresented: $confirmCancel, titleVisibility: .visible) {
                                Button("Cancel Case", role: .destructive) { withAnimation(.smooth) { crew.reset() } }
                                Button("Keep Going", role: .cancel) {}
                            } message: {
                                Text("The hospital is told the patient isn't coming, and the crew view resets.")
                            }
                    }
                    .frame(maxWidth: .infinity)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 0, trailing: 0))
                    .listRowBackground(Color.clear)
                }
            }
            .listRowBackground(GlassRowBackground())
        }
    }
}

// MARK: - Pre-alert timeline

struct PreAlertTimeline: View {
    let alert: PreAlert
    let online: Bool
    let queued: Int

    private var steps: [(String, Bool, Date?)] {
        let s = alert.status.stage
        return [
            ("Pre-alert sent", true, alert.sentAt),
            ("Seen by ER", s >= 1, nil),
            ("Accepted · \(alert.bay ?? "team assembling")", s >= 2, alert.acceptedAt),
            ("Arrived", s >= 3, nil),
        ]
    }

    var body: some View {
        Section {
            ForEach(Array(steps.enumerated()), id: \.offset) { _, step in
                Label {
                    HStack {
                        Text(step.0).foregroundStyle(step.1 ? .primary : .secondary)
                        Spacer()
                        if let d = step.2, step.1 {
                            Text(d, style: .time).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                } icon: {
                    Image(systemName: step.1 ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(step.1 ? Theme.ready : Color.secondary)
                }
            }
        } header: {
            Text("Hospital Pre-Alert")
        } footer: {
            if !online {
                Label("Offline. \(queued) updates queued; they send when signal returns.", systemImage: "wifi.slash")
                    .foregroundStyle(Theme.limited)
            } else if case .diverted(let r) = alert.status {
                Label("Diverted: \(r)", systemImage: "arrow.uturn.right")
                    .foregroundStyle(Theme.critical)
            }
        }
        .animation(.snappy, value: alert.status.stage)
    }
}

// MARK: - Vitals

struct VitalsSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let crew = app.crew
        let v = crew.vitals
        let h = crew.vitalsHistory
        Section {
            VitalRow(label: "Heart Rate", value: "\(v.hr)", unit: "bpm", critical: v.hrCritical,
                     history: h.map { Double($0.hr) }) { d in var n = v; n.hr += d * 5; crew.setVitals(n) }
            VitalRow(label: "Blood Pressure", value: v.bpText, unit: "mmHg", critical: v.bpCritical,
                     history: h.map { Double($0.sys) }) { d in var n = v; n.sys += d * 5; n.dia += d * 3; crew.setVitals(n) }
            VitalRow(label: "SpO₂", value: "\(v.spo2)", unit: "%", critical: v.spo2Critical,
                     history: h.map { Double($0.spo2) }) { d in var n = v; n.spo2 = min(100, n.spo2 + d); crew.setVitals(n) }
            VitalRow(label: "Respiratory Rate", value: "\(v.rr)", unit: "/min", critical: v.rr > 30 || v.rr < 10,
                     history: h.map { Double($0.rr) }) { d in var n = v; n.rr += d * 2; crew.setVitals(n) }
            VitalRow(label: "GCS", value: "\(v.gcs)", unit: "/15", critical: v.gcsCritical,
                     history: h.map { Double($0.gcs) }) { d in var n = v; n.gcs = max(3, min(15, n.gcs + d)); crew.setVitals(n) }
        } header: {
            Text("Vitals")
        } footer: {
            Text("Shared live with the ER. Values are simulated for the demo.")
        }
    }
}

struct VitalRow: View {
    let label: String
    let value: String
    let unit: String
    let critical: Bool
    let history: [Double]
    let change: (Int) -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(label).font(.subheadline).foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(value)
                        .font(.title3.weight(.semibold).monospacedDigit())
                        .foregroundStyle(critical ? Theme.critical : .primary)
                        .lineLimit(1)
                        .fixedSize()
                        .contentTransition(.numericText())
                    Text(unit).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    if critical {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(Theme.critical)
                            .accessibilityLabel("Critical")
                    }
                }
            }
            Spacer(minLength: 4)
            if history.count > 2 {
                Sparkline(values: Array(history.suffix(16)), color: critical ? Theme.critical : .secondary)
                    .frame(width: 56, height: 24)
                    .layoutPriority(-1)
            }
            Stepper(label, onIncrement: { change(1) }, onDecrement: { change(-1) })
                .labelsHidden()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
        .accessibilityValue("\(value) \(unit)")
        .accessibilityAdjustableAction { dir in
            switch dir {
            case .increment: change(1)
            case .decrement: change(-1)
            @unknown default: break
            }
        }
    }
}

// MARK: - Banners

/// A suggestion that floats over the map. The app never switches destination by itself.
struct CrewBannerView: View {
    let banner: CrewBanner
    @Environment(AppModel.self) private var app

    @Environment(\.openURL) private var openURL

    var body: some View {
        let crew = app.crew
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(color)
                    .symbolEffect(.pulse, options: .repeating, isActive: isEscalation)
                    .frame(width: 44, height: 44)
                    .background(color.opacity(0.18), in: .circle)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(eyebrow)
                        .font(.caption.weight(.bold))
                        .textCase(.uppercase)
                        .foregroundStyle(color)
                    Text(title)
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                    if !message.isEmpty {
                        Text(message).font(.subheadline).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
                Button("Dismiss", systemImage: "xmark") { crew.dismissBanner() }
                    .labelStyle(.iconOnly)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 30, height: 30)
                    .background(.fill.tertiary, in: .circle)
                    .buttonStyle(.plain)
            }

            HStack(spacing: 10) {
                switch banner.kind {
                case .betterOption(let rec, _, _), .diverted(_, .some(let rec)):
                    Button { crew.dismissBanner() } label: { Text("Keep Route").frame(maxWidth: .infinity) }
                        .buttonStyle(.glass)
                    Button { Task { await crew.switchTo(rec) } } label: {
                        Text("Switch to \(rec.hospital.shortName)").lineLimit(1).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                case .escalation(_, let phone):
                    Button { crew.dismissBanner() } label: { Text("Keep Waiting").frame(maxWidth: .infinity) }
                        .buttonStyle(.glass)
                    if let phone, let url = URL(string: "tel:\(phone.filter { $0.isNumber || $0 == "+" })") {
                        Button { openURL(url) } label: {
                            Label("Call ER", systemImage: "phone.fill").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(Theme.ready)
                    }
                default:
                    Button { crew.dismissBanner() } label: { Text("OK").frame(maxWidth: .infinity) }
                        .buttonStyle(.glass)
                }
            }
            .controlSize(.large)

            if !isInfo {
                Label("Suggestion only. The crew decides.", systemImage: "hand.raised")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .frame(maxWidth: 460)
        .glassEffect(.floating.tint(color.opacity(0.12)), in: .rect(cornerRadius: 28, style: .continuous))
    }

    private var isInfo: Bool {
        if case .info = banner.kind { true } else { false }
    }

    private var isEscalation: Bool {
        if case .escalation = banner.kind { true } else { false }
    }

    private var eyebrow: String {
        switch banner.kind {
        case .betterOption: "Faster option"
        case .diverted: "Diverted"
        case .escalation: "No response · 90 s"
        case .info: "Update"
        }
    }

    private var symbol: String {
        switch banner.kind {
        case .betterOption: "arrow.triangle.branch"
        case .diverted: "arrow.uturn.right"
        case .escalation: "phone.fill"
        case .info: "info"
        }
    }

    private var color: Color {
        switch banner.kind {
        case .betterOption: Theme.route
        case .diverted: Theme.critical
        case .escalation: Theme.limited
        case .info: .gray
        }
    }

    private var title: String {
        switch banner.kind {
        case .betterOption(let rec, let saved, _): "\(rec.hospital.shortName) is about \(saved) min sooner"
        case .diverted(_, let next): next.map { "Diverted. \($0.hospital.shortName) is ready" } ?? "Diverted. No alternative is ready"
        case .escalation(let name, _): "\(name) hasn't acknowledged the pre-alert"
        case .info(let t): t
        }
    }

    private var message: String {
        switch banner.kind {
        case .betterOption(let rec, _, let cause): "\(cause). \(rec.hospital.shortName): \(rec.eta.lowMinutes)–\(rec.eta.highMinutes) min, \(Int(rec.readinessProbability * 100))% likely ready."
        case .diverted(let reason, let next): "Reason: \(reason).\(next.map { " \($0.hospital.shortName) is \($0.eta.lowMinutes)–\($0.eta.highMinutes) min from here." } ?? "")"
        case .escalation(_, let phone): "Call the ER directly\(phone.map { " on \($0)" } ?? "") or ask dispatch to confirm."
        case .info: ""
        }
    }
}

// MARK: - Arrived

struct ArrivedPanel: View {
    @Environment(AppModel.self) private var app
    @State private var hasLookAround = true

    var body: some View {
        let crew = app.crew
        List {
            Group {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 44))
                            .foregroundStyle(Theme.ready)
                        Text("Arrived at \(crew.chosen?.hospital.shortName ?? "hospital")")
                            .font(.title2.weight(.bold))
                        if let bay = crew.alert?.bay {
                            Text("Proceed to \(bay). The team is waiting.")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 6)
                }

                if let start = crew.incidentStart, let end = crew.arrivedAt {
                    Section {
                        LabeledContent("Incident to Door", value: "\(Int(end.timeIntervalSince(start) / 60)) min")
                        LabeledContent("Pre-Alert Lead Time",
                                       value: "\(crew.alert.map { Int(end.timeIntervalSince($0.sentAt) / 60) } ?? 0) min")
                    } header: {
                        Text("Times")
                    } footer: {
                        Text("Scenario time at \(Int(app.simulationSpeed))× playback.")
                    }
                    .monospacedDigit()
                }

                if let h = crew.chosen?.hospital, hasLookAround {
                    Section("Entrance") {
                        LookAroundCard(hospital: h, height: 180) { hasLookAround = $0 }.listRowInsets(EdgeInsets())
                    }
                }

                if let a = crew.alert {
                    Section("ATMIST Handover") {
                        ForEach(Array(a.atmist.enumerated()), id: \.offset) { _, row in
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(row.0) · \(row.1)").font(.subheadline).foregroundStyle(.secondary)
                                Text(row.2)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
            .listRowBackground(GlassRowBackground())
        }
        .navigationTitle("Handover")
        .navigationSubtitle(crew.caseCode)
        .safeAreaBar(edge: .bottom) {
            VStack(spacing: 10) {
                Button {
                    withAnimation(.smooth) { crew.reset() }
                } label: {
                    Text("Start New Case").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                Button {
                    Task { await crew.turnedAway() }
                } label: {
                    Text("Turned Away? Find the Next Hospital").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
            }
            .controlSize(.large)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
    }
}

/// ATMIST handover laid out as a two-column grid, for use outside a list.
struct ATMISTGrid: View {
    let rows: [(String, String, String)]

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 10) {
            ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                GridRow {
                    Text(row.1).font(.subheadline).foregroundStyle(.secondary)
                    Text(row.2).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                }
                if i < rows.count - 1 { Divider() }
            }
        }
    }
}

/// One requested preparation: a tinted symbol, the item, and whether the ER has it ready.
private struct PrepRow: View {
    let text: String
    let ready: Bool

    private var symbol: String {
        let t = text.lowercased()
        if t.contains("venom") { return "cross.vial.fill" }
        if t.contains("ventilat") || t.contains("airway") { return "lungs.fill" }
        if t.contains("cath") || t.contains("cardi") { return "heart.fill" }
        if t.contains("blood") || t.contains("transfus") { return "drop.fill" }
        if t.contains("ct") || t.contains("stroke") || t.contains("neuro") { return "brain.head.profile" }
        if t.contains("theatre") || t.contains("surg") { return "scissors" }
        if t.contains("burn") { return "flame.fill" }
        return "stethoscope"
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(Theme.route.gradient, in: .rect(cornerRadius: 8, style: .continuous))
                .accessibilityHidden(true)
            Text(text)
            Spacer(minLength: 8)
            Text(ready ? "Ready" : "Requested")
                .font(.caption.weight(.semibold))
                .foregroundStyle(ready ? Theme.ready : .secondary)
                .contentTransition(.interpolate)
        }
        .animation(.snappy, value: ready)
    }
}

// MARK: - Arrival (full screen)

/// Shown over a dimmed map when the ambulance reaches the hospital: what happened, where to go,
/// the handover to read out, and what to do next.
struct ArrivalScreen: View {
    var compact = false
    /// Status bar and home indicator, since the screen draws edge to edge.
    var insets = EdgeInsets()
    @Environment(AppModel.self) private var app
    @State private var hasLookAround = true

    var body: some View {
        let crew = app.crew
        ZStack {
            Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()

            ScrollView {
                VStack(spacing: 24) {
                    header(crew)
                    stats(crew)
                    if compact {
                        VStack(spacing: 16) { handover(crew); entrance(crew) }
                    } else {
                        HStack(alignment: .top, spacing: 16) {
                            handover(crew).frame(maxWidth: .infinity)
                            entrance(crew).frame(maxWidth: .infinity)
                        }
                    }
                }
                .frame(maxWidth: 900)
                .padding(.horizontal, 24)
                .padding(.top, 32 + insets.top)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .safeAreaBar(edge: .bottom) { actions(crew) }
        }
    }

    private func header(_ crew: CrewSession) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 64))
                .foregroundStyle(.white, Theme.ready)
                .symbolEffect(.bounce, options: .nonRepeating)
            Text("Arrived at \(crew.chosen?.hospital.shortName ?? "Hospital")")
                .font(.largeTitle.weight(.bold))
                .multilineTextAlignment(.center)
            Text(crew.alert?.bay.map { "Proceed to \($0). The team is waiting." } ?? "Hand over to the ER team.")
                .font(.title3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Text("\(crew.caseCode) · \(crew.condition?.title ?? "Case")")
                .font(.subheadline.weight(.medium).monospacedDigit())
                .padding(.horizontal, 12).padding(.vertical, 5)
                .background(.fill.tertiary, in: .capsule)
        }
    }

    @ViewBuilder
    private func stats(_ crew: CrewSession) -> some View {
        if let start = crew.incidentStart, let end = crew.arrivedAt {
            HStack(spacing: 12) {
                stat("\(Int(end.timeIntervalSince(start) / 60))", "min", "Incident to door",
                     tint: end.timeIntervalSince(start) < 3600 ? Theme.ready : Theme.critical)
                stat("\(crew.alert.map { Int(end.timeIntervalSince($0.sentAt) / 60) } ?? 0)", "min", "Pre-alert lead", tint: Theme.route)
                stat(crew.alert?.bay ?? "–", "", "Bay", tint: .primary)
            }
        }
    }

    private func stat(_ value: String, _ unit: String, _ caption: String, tint: Color) -> some View {
        VStack(spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.system(.title, design: .rounded, weight: .bold).monospacedDigit())
                    .foregroundStyle(tint)
                    .lineLimit(1).minimumScaleFactor(0.6)
                if !unit.isEmpty { Text(unit).font(.headline).foregroundStyle(.secondary) }
            }
            Text(caption).font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .glassEffect(.regular, in: .rect(cornerRadius: 22, style: .continuous))
    }

    @ViewBuilder
    private func handover(_ crew: CrewSession) -> some View {
        if let a = crew.alert {
            card("ATMIST Handover", symbol: "list.clipboard") {
                ATMISTGrid(rows: a.atmist)
            }
        }
    }

    @ViewBuilder
    private func entrance(_ crew: CrewSession) -> some View {
        if let h = crew.chosen?.hospital, hasLookAround {
            card("Entrance", symbol: "binoculars") {
                LookAroundCard(hospital: h, height: 220) { hasLookAround = $0 }
                    .clipShape(.rect(cornerRadius: 14, style: .continuous))
            }
        }
    }

    private func card<Content: View>(_ title: String, symbol: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(title, systemImage: symbol).font(.headline)
            content()
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 24, style: .continuous))
    }

    private func actions(_ crew: CrewSession) -> some View {
        HStack(spacing: 12) {
            Button { Task { await crew.turnedAway() } } label: {
                Label("Turned Away? Find Next", systemImage: "arrow.uturn.right").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            Button { withAnimation(.smooth) { crew.reset() } } label: {
                Label("Start New Case", systemImage: "plus").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
        }
        .controlSize(.extraLarge)
        .frame(maxWidth: 640)
        .padding(.horizontal, 24)
        .padding(.bottom, 12 + insets.bottom)
    }
}
