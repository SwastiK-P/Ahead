import CoreLocation
import SwiftUI

// Turn-by-turn chrome shown while the ambulance is driving, laid out like Maps on iPad and
// CarPlay: guidance top-left, trip summary bottom-left, actions down the trailing edge.

enum NavMetrics {
    /// Distance from the screen edge to every floating element, and between neighbours.
    static let margin: CGFloat = 16
    static let spacing: CGFloat = 12
    static let cardRadius: CGFloat = 30
    static let railButton: CGFloat = 56
}

// MARK: - Navigation panel (iPad)

/// The left panel while driving: turn-by-turn guidance at the top, then the trip at a glance
/// (arrival, minutes, distance, destination), then pre-alert, vitals and preparation.
struct NavigationPanel: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let crew = app.crew
        // Two glass cards: what to do next on top, the trip's details underneath.
        VStack(spacing: NavMetrics.spacing) {
            VStack(spacing: 0) {
                GuidanceHeader()
                    .padding(8)
                TripSummary()
                    .padding(.horizontal, 8)
            }
            .glassEffect(.panel, in: .rect(cornerRadius: NavMetrics.cardRadius, style: .continuous))

            EnRouteDetailsList()
                .scrollContentBackground(.hidden)
                .contentMargins(.horizontal, 8, for: .scrollContent)
                .contentMargins(.vertical, 8, for: .scrollContent)
                .listSectionSpacing(12)
                .clipShape(.rect(cornerRadius: NavMetrics.cardRadius, style: .continuous))
                .glassEffect(.panel, in: .rect(cornerRadius: NavMetrics.cardRadius, style: .continuous))
        }
        .animation(.smooth(duration: 0.3), value: crew.currentStep)
    }
}

/// Next manoeuvre in a solid route-coloured block, like the guidance banner in Maps.
private struct GuidanceHeader: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let crew = app.crew
        let step = crew.currentStep
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 16) {
                Image(systemName: Maneuver.symbol(for: step?.instruction ?? ""))
                    .font(.system(size: 46, weight: .bold))
                    .frame(width: 64, height: 64)
                    .contentTransition(.symbolEffect(.replace))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Maneuver.distanceText(crew.distanceToNextStep))
                        .font(.system(size: 38, weight: .bold, design: .rounded).monospacedDigit())
                        .contentTransition(.numericText(countsDown: true))
                        .animation(.snappy(duration: 0.35), value: Maneuver.distanceText(crew.distanceToNextStep))
                    Text(step?.instruction ?? "Head to the route")
                        .font(.title3.weight(.semibold))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .opacity(0.92)
                }
                Spacer(minLength: 0)
            }
            .padding(18)

            if let next = crew.followingStep {
                HStack(spacing: 10) {
                    Text("Then").opacity(0.75)
                    Image(systemName: Maneuver.symbol(for: next.instruction))
                    Text(next.instruction).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 18)
                .padding(.vertical, 11)
                .background(.black.opacity(0.14))
            }
        }
        .foregroundStyle(.white)
        .background(MapPalette.routeFill, in: .rect(cornerRadius: NavMetrics.cardRadius - 8, style: .continuous))
        .clipShape(.rect(cornerRadius: NavMetrics.cardRadius - 8, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Arrival, minutes and kilometres left, route progress and the destination's pre-alert state.
private struct TripSummary: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let crew = app.crew
        VStack(spacing: 14) {
            HStack(spacing: 0) {
                metric(crew.alert.map { $0.arrival.formatted(date: .omitted, time: .shortened) } ?? "–", "arrival")
                metric("\(crew.remainingETA.low)–\(crew.remainingETA.high)", "min", tint: Theme.ready)
                metric(String(format: "%.1f", crew.remainingDistance / 1000), "km")
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.fill.tertiary)
                    Capsule().fill(MapPalette.routeFill)
                        .frame(width: max(6, geo.size.width * min(1, max(0, crew.progress))))
                }
            }
            .frame(height: 6)
            .padding(.horizontal, 16)
            .accessibilityLabel("Route progress")
            .accessibilityValue("\(Int(crew.progress * 100)) percent")

            DestinationCard(name: crew.chosen?.hospital.shortName ?? "Hospital",
                            area: crew.chosen?.hospital.area,
                            alert: crew.alert, online: app.networkOnline, queued: app.queuedUpdates)
        }
        .padding(.top, 14)
        .padding(.bottom, 8)
    }

    private func metric(_ value: String, _ caption: String, tint: Color = .primary) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(.title2, design: .rounded, weight: .bold).monospacedDigit())
                .foregroundStyle(tint)
                .contentTransition(.numericText(countsDown: true))
                .animation(.snappy(duration: 0.35), value: value)
            Text(caption).font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Maneuver

/// Next manoeuvre: big arrow, distance, instruction, and the one after it.
struct ManeuverCard: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let crew = app.crew
        let step = crew.currentStep
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 16) {
                Image(systemName: Maneuver.symbol(for: step?.instruction ?? ""))
                    .font(.system(size: 44, weight: .bold))
                    .foregroundStyle(MapPalette.routeFill)
                    .frame(width: 64, height: 64)
                    .contentTransition(.symbolEffect(.replace))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Maneuver.distanceText(crew.distanceToNextStep))
                        .font(.system(size: 36, weight: .bold, design: .rounded).monospacedDigit())
                        .contentTransition(.numericText(countsDown: true))
                        .animation(.snappy(duration: 0.35), value: Maneuver.distanceText(crew.distanceToNextStep))
                    Text(step?.instruction ?? "Head to the route")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(20)

            if let next = crew.followingStep {
                Divider().padding(.horizontal, 20)
                HStack(spacing: 10) {
                    Text("Then").foregroundStyle(.secondary)
                    Image(systemName: Maneuver.symbol(for: next.instruction))
                    Text(next.instruction).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
        }
        .animation(.smooth(duration: 0.3), value: step)
        .glassEffect(.floating, in: .rect(cornerRadius: NavMetrics.cardRadius, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

enum Maneuver {
    static func distanceText(_ d: Double) -> String {
        if d >= 1000 { return String(format: "%.1f km", d / 1000) }
        let rounded = d >= 100 ? (d / 50).rounded() * 50 : (d / 10).rounded() * 10
        return "\(Int(rounded)) m"
    }

    static func symbol(for instruction: String) -> String {
        let t = instruction.lowercased()
        if t.contains("destination") || t.contains("arrive") { return "mappin.and.ellipse" }
        if t.contains("u-turn") { return "arrow.uturn.down" }
        if t.contains("roundabout") { return "arrow.triangle.turn.up.right.circle" }
        if t.contains("slight left") || t.contains("keep left") || t.contains("bear left") { return "arrow.up.left" }
        if t.contains("slight right") || t.contains("keep right") || t.contains("bear right") { return "arrow.up.right" }
        if t.contains("left") { return "arrow.turn.up.left" }
        if t.contains("right") { return "arrow.turn.up.right" }
        if t.contains("merge") || t.contains("exit") { return "arrow.merge" }
        return "arrow.up"
    }
}

// MARK: - Trip card

/// Arrival, minutes and distance remaining, plus the destination and pre-alert status.
/// Tapping it shows the trip details (pre-alert, vitals, preparation).
struct TripCard: View {
    @Binding var showDetails: Bool
    @Environment(AppModel.self) private var app

    var body: some View {
        let crew = app.crew
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                metric(value: crew.alert.map { $0.arrival.formatted(date: .omitted, time: .shortened) } ?? "–",
                       caption: "arrival")
                metric(value: "\(crew.remainingETA.low)–\(crew.remainingETA.high)", caption: "min", tint: Theme.ready)
                metric(value: String(format: "%.1f", crew.remainingDistance / 1000), caption: "km")
            }
            .padding(.top, 18)
            .padding(.bottom, 14)

            ProgressView(value: min(1, max(0, crew.progress)))
                .tint(MapPalette.routeFill)
                .padding(.horizontal, 20)
                .accessibilityLabel("Route progress")

            Button {
                withAnimation(.spring(duration: 0.4, bounce: 0.15)) { showDetails.toggle() }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "cross.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(.red, in: .circle)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(crew.chosen?.hospital.shortName ?? "Hospital")
                            .font(.headline)
                        PreAlertStatusText(alert: crew.alert, online: app.networkOnline, queued: app.queuedUpdates)
                            .font(.subheadline)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 8)
                    GoldenHourRing(start: crew.incidentStart, size: 34, lineWidth: 4, showsLabel: false)
                    Image(systemName: "chevron.up")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(showDetails ? 180 : 0))
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(showDetails ? "Hide Trip Details" : "Show Trip Details")
        }
        .glassEffect(.floating, in: .rect(cornerRadius: NavMetrics.cardRadius, style: .continuous))
    }

    private func metric(value: String, caption: String, tint: Color = .primary) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(.title2, design: .rounded, weight: .bold).monospacedDigit())
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText())
            Text(caption)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// One line describing where the pre-alert stands, coloured by state.
struct PreAlertStatusText: View {
    let alert: PreAlert?
    let online: Bool
    let queued: Int

    var body: some View {
        if !online {
            Label("Offline · \(queued) queued", systemImage: "wifi.slash").foregroundStyle(Theme.limited)
        } else if let alert {
            switch alert.status {
            case .sent: Label("Pre-alert sent", systemImage: "paperplane.fill").foregroundStyle(.secondary)
            case .seen: Label("Seen by ER", systemImage: "eye.fill").foregroundStyle(Theme.limited)
            case .accepted: Label("Accepted · \(alert.bay ?? "team ready")", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.ready)
            case .arrived: Label("Arrived", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.ready)
            case .diverted(let r): Label("Diverted · \(r)", systemImage: "arrow.uturn.right").foregroundStyle(Theme.critical)
            }
        }
    }
}

// MARK: - Details

/// Trip details shown above the trip card: pre-alert timeline, vitals and requested preparation.
struct TripDetailsPanel: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        EnRouteDetailsList()
            .scrollContentBackground(.hidden)
            .contentMargins(.top, 8, for: .scrollContent)
            .clipShape(.rect(cornerRadius: NavMetrics.cardRadius, style: .continuous))
            .glassEffect(.panel, in: .rect(cornerRadius: NavMetrics.cardRadius, style: .continuous))
    }
}

// MARK: - Actions

/// Trailing column of navigation actions, with End at the bottom where a thumb rests.
struct NavigationActionRail: View {
    @Binding var follow: Bool
    @Binding var showDetails: Bool
    var showsDetailsToggle = true
    /// iPhone: just recenter and End, to keep the map clear.
    var compact = false
    var onOverview: () -> Void
    var onRecenter: () -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var confirmEnd = false

    var body: some View {
        let crew = app.crew
        GlassEffectContainer(spacing: NavMetrics.spacing) {
            VStack(spacing: NavMetrics.spacing) {
                railButton(follow ? "Route Overview" : "Recenter",
                           symbol: follow ? "point.topleft.down.to.point.bottomright.curvepath.fill" : "location.north.line.fill") {
                    if follow { onOverview() } else { onRecenter() }
                }
                if showsDetailsToggle {
                    railButton(showDetails ? "Hide Details" : "Trip Details",
                               symbol: showDetails ? "list.bullet.rectangle.fill" : "list.bullet.rectangle") {
                        withAnimation(.spring(duration: 0.4, bounce: 0.15)) { showDetails.toggle() }
                    }
                }
                if !compact, let phone = crew.chosen?.hospital.phone, let url = URL(string: "tel:\(phone.filter { $0.isNumber || $0 == "+" })") {
                    railButton("Call ER", symbol: "phone.fill") { openURL(url) }
                }
                if !compact, let h = crew.chosen?.hospital {
                    AppleMapsButton(hospital: h, from: crew.ambulance, iconOnly: true)
                        .buttonStyle(.plain)
                        .frame(width: NavMetrics.railButton, height: NavMetrics.railButton)
                        .glassEffect(.floating.interactive(), in: .circle)
                }

                Button {
                    confirmEnd = true
                } label: {
                    Text("End")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(width: NavMetrics.railButton, height: NavMetrics.railButton)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.tint(.red).interactive(), in: .circle)
                .accessibilityLabel("End Route")
                .confirmationDialog("End this route?", isPresented: $confirmEnd, titleVisibility: .visible) {
                    Button("Re-rank Hospitals from Here") { Task { await crew.rerankFromHere() } }
                    Button("Cancel Case", role: .destructive) { withAnimation(.smooth) { crew.reset() } }
                    Button("Keep Driving", role: .cancel) {}
                } message: {
                    Text("Re-ranking keeps the case open. Cancelling tells \(crew.chosen?.hospital.shortName ?? "the hospital") the patient isn't coming.")
                }
            }
        }
    }

    private func railButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.primary)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: NavMetrics.railButton, height: NavMetrics.railButton)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.floating.interactive(), in: .circle)
        .accessibilityLabel(title)
        .help(title)
    }
}

// MARK: - Destination

/// Where the crew is going and how far the hospital has got with the pre-alert:
/// name and area, the current state in words, and four steps that fill as the ER responds.
private struct DestinationCard: View {
    let name: String
    let area: String?
    let alert: PreAlert?
    let online: Bool
    let queued: Int

    private static let steps = ["Sent", "Seen", "Accepted", "Arrived"]

    var body: some View {
        let stage = alert?.status.stage ?? -1
        let diverted = stage < 0 && alert != nil
        let tint: Color = diverted ? Theme.critical : (stage >= 2 ? Theme.ready : Theme.limited)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "cross.case.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(Theme.critical.gradient, in: .rect(cornerRadius: 12, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).font(.title3.weight(.semibold))
                    if let area { Text(area).font(.subheadline).foregroundStyle(.secondary) }
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                HStack(spacing: 6) {
                    Circle().fill(tint).frame(width: 7, height: 7)
                    PreAlertStatusText(alert: alert, online: online, queued: queued)
                        .labelStyle(.titleOnly)
                }
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(tint.opacity(0.16), in: .capsule)
                    .contentTransition(.interpolate)
            }

            HStack(spacing: 6) {
                ForEach(Array(Self.steps.enumerated()), id: \.offset) { i, step in
                    VStack(alignment: .leading, spacing: 5) {
                        Capsule()
                            .fill(i <= stage ? AnyShapeStyle(tint) : AnyShapeStyle(.fill.tertiary))
                            .frame(height: 5)
                        Text(step)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(i <= stage ? .primary : .secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Pre-alert progress")
            .accessibilityValue(stage >= 0 ? Self.steps[min(stage, 3)] : "Diverted")
        }
        .padding(14)
        .background(.fill.quinary, in: .rect(cornerRadius: 20, style: .continuous))
        .animation(.snappy, value: stage)
    }
}
