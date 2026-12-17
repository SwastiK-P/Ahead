import SwiftUI

// MARK: - Case island

/// Floating status bar at the top of the map. It always answers "where is this case?".
/// During transport the turn-by-turn chrome replaces it.
struct CaseIsland: View {
    /// Passed in by the parent so the island always redraws when these change.
    var phase: CrewSession.Phase
    var isSearching: Bool
    var selectedID: String?
    var condition: EmergencyCondition?
    @Environment(AppModel.self) private var app

    private var crew: CrewSession { app.crew }

    var body: some View {
        summary
            .glassEffect(.floating, in: .capsule)
    }

    private var summary: some View {
        HStack(spacing: 12) {
            icon
                .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .contentTransition(.interpolate)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .contentTransition(.interpolate)
            }
            .lineLimit(1)
            if let start = crew.incidentStart {
                Divider().frame(height: 26)
                HStack(spacing: 8) {
                    GoldenHourRing(start: start, size: 26, lineWidth: 4, showsLabel: false)
                    Text(start, style: .timer)
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .frame(minWidth: 42, alignment: .leading)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Golden hour elapsed")
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, 18)
        .frame(height: 52)
        .lineLimit(1)
        .animation(.smooth(duration: 0.3), value: title)
    }

    @ViewBuilder
    private var icon: some View {
        switch crew.phase {
        case .intake:
            CircleIcon(symbol: crew.condition?.symbol ?? "staroflife.fill", color: Theme.critical, size: 36)
        case .ranking:
            if crew.isSearching {
                ProgressView()
                    .frame(width: 36, height: 36)
                    .background(.fill.tertiary, in: .circle)
            } else if let rec = crew.selected {
                let rank = (crew.recommendations.firstIndex { $0.id == rec.id } ?? 0) + 1
                Text("\(rank)")
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(Theme.readinessColor(rec.readinessProbability, confidence: rec.confidence), in: .circle)
            }
        case .enRoute, .arrived:
            CircleIcon(symbol: "checkmark", color: Theme.ready, size: 36)
        }
    }

    private var title: String {
        switch crew.phase {
        case .intake: crew.condition?.title ?? "New Case"
        case .ranking:
            crew.isSearching ? "Finding ready hospitals" : (crew.selected?.hospital.shortName ?? "No hospital ready")
        case .enRoute, .arrived: "Arrived at \(crew.chosen?.hospital.shortName ?? "hospital")"
        }
    }

    private var subtitle: String {
        switch crew.phase {
        case .intake:
            return crew.incidentName
        case .ranking:
            if crew.isSearching { return "Checking \(app.hospitals.count) hospitals" }
            guard let r = crew.selected else { return "Widen the search or call dispatch" }
            return "\(r.eta.lowMinutes)–\(r.eta.highMinutes) min · \(Int(r.readinessProbability * 100))% ready"
        case .enRoute, .arrived:
            return crew.alert?.bay.map { "Proceed to \($0)" } ?? "Hand over to the ER team"
        }
    }
}

// MARK: - Conditions

/// Live conditions that change routing. A compact glass capsule that expands into a detail card.
struct ConditionsBar: View {
    @Environment(AppModel.self) private var app
    @State private var expanded = false
    @Namespace private var glass

    var body: some View {
        GlassEffectContainer {
            if expanded {
                card
                    .glassEffect(.floating, in: .rect(cornerRadius: 26, style: .continuous))
                    .glassEffectID("conditions", in: glass)
            } else {
                Button { toggle() } label: { compact }
                    .buttonStyle(.plain)
                    .glassEffect(.floating.interactive(), in: .capsule)
                    .glassEffectID("conditions", in: glass)
                    .accessibilityHint("Shows live conditions")
            }
        }
    }

    private func toggle() {
        withAnimation(.spring(duration: 0.45, bounce: 0.2)) { expanded.toggle() }
    }

    private var compact: some View {
        HStack(spacing: 14) {
            item(app.hourOverride == nil ? "clock" : "clock.badge.exclamationmark", app.clockText,
                 tint: app.hourOverride == nil ? nil : Theme.limited)
            item(app.monsoonSimulation ? "cloud.heavyrain.fill" : "cloud.rain", rainText,
                 tint: app.monsoonSimulation ? Theme.flood : nil)
            item("water.waves", tideText, tint: app.highTideNow ? Theme.flood : nil)
            if !app.activeFloods.isEmpty {
                item("exclamationmark.triangle.fill", "\(app.activeFloods.count)", tint: Theme.flood)
            }
            if !app.networkOnline {
                item("wifi.slash", "Offline", tint: Theme.limited)
            }
        }
        .font(.subheadline.weight(.medium).monospacedDigit())
        .padding(.horizontal, 16)
        .frame(height: 44)
        .contentShape(.capsule)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Conditions").font(.headline)
                Spacer()
                Button { toggle() } label: {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .background(.fill.tertiary, in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 12) {
                row("clock", app.hourOverride == nil ? "Time (IST)" : "Scenario time", app.clockText,
                    tint: app.hourOverride == nil ? nil : Theme.limited)
                row(app.monsoonSimulation ? "cloud.heavyrain.fill" : "cloud.rain", "Rainfall",
                    app.monsoonSimulation ? "Monsoon simulation" : rainText,
                    tint: app.monsoonSimulation ? Theme.flood : nil)
                row("water.waves", "Tide", tideText + (app.highTideNow ? ", high" : ""),
                    tint: app.highTideNow ? Theme.flood : nil)
                row("car.fill", "Traffic", trafficText, tint: nil)
                row("exclamationmark.triangle", "Flooding",
                    app.activeFloods.isEmpty ? "No hotspots flooded" : app.activeFloods.map(\.name).joined(separator: ", "),
                    tint: app.activeFloods.isEmpty ? nil : Theme.flood)
                row(app.networkOnline ? "antenna.radiowaves.left.and.right" : "wifi.slash", "Network",
                    app.networkOnline ? "Online" : "Offline, \(app.queuedUpdates) queued",
                    tint: app.networkOnline ? nil : Theme.limited)
            }
            Text("Routes avoid flooded hotspots and include peak-hour delay.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(width: 320)
    }

    private var rainText: String { app.live.cityRainMMh.map { String(format: "%.1f mm/h", $0) } ?? "—" }
    private var tideText: String { app.live.tideNow.map { String(format: "%.1f m", $0.height) } ?? "—" }

    private var trafficText: String {
        let index = MumbaiData.congestionByHour[app.currentHour]
        return switch index {
        case ..<0.3: "Light"
        case ..<0.6: "Moderate"
        case ..<0.85: "Heavy"
        default: "Peak hour"
        }
    }

    private func item(_ symbol: String, _ text: String, tint: Color?) -> some View {
        Label(text, systemImage: symbol)
            .labelStyle(.titleAndIcon)
            .foregroundStyle(tint ?? .primary)
    }

    private func row(_ symbol: String, _ title: String, _ value: String, tint: Color?) -> some View {
        GridRow {
            Image(systemName: symbol)
                .foregroundStyle(tint ?? .secondary)
                .frame(width: 22)
            Text(title).foregroundStyle(.secondary)
            Text(value)
                .foregroundStyle(tint ?? .primary)
                .fixedSize(horizontal: false, vertical: true)
                .gridColumnAlignment(.trailing)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
    }
}

extension View {
    /// Label layout for a floating capsule button: 44-point tall, comfortable side padding.
    func floatingPill() -> some View {
        font(.subheadline.weight(.semibold))
            .foregroundStyle(.primary)
            .padding(.horizontal, 16)
            .frame(height: 44)
            .contentShape(.capsule)
    }
}
