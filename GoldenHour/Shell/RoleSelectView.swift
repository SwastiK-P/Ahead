import Charts
import MapKit
import SwiftUI

/// First screen: the city as it is right now (live traffic, rain, tide, flooding) with the
/// two ways into the app floating over it on Liquid Glass.
///
/// One layout adapts to every size: side by side when the screen is wider than tall
/// (iPad landscape, iPhone landscape), stacked at the bottom when it is taller (iPad
/// portrait, iPhone). Compact size classes get tighter metrics, not a different design.
struct RoleSelectView: View {
    @Binding var role: Role?
    @Environment(AppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showSources = false
    @State private var position: MapCameraPosition = .camera(Self.camera(distance: 70_000))
    @State private var appeared = false
    /// Room the floating cards take, so the map centres Mumbai in the part you can see
    /// and keeps the Apple Maps legal label uncovered.
    @State private var chrome = Chrome()

    /// On-screen edges of the floating cards, in global coordinates.
    private struct Chrome: Equatable {
        /// The map's own frame: its safe-area insets are measured from these edges.
        var map = CGRect.zero
        var wide = false
        var top: CGFloat = 0       // tall: bottom of the conditions card
        var bottom: CGFloat = 0    // tall: top of the role buttons
        var leading: CGFloat = 0   // wide: right edge of the roles column
        var trailing: CGFloat = 0  // wide: left edge of the conditions card

        var mapInsets: EdgeInsets {
            guard map != .zero else { return EdgeInsets() }
            let gap: CGFloat = 8
            return wide
                ? EdgeInsets(top: 0, leading: max(0, leading - map.minX) + gap, bottom: 0,
                             trailing: max(0, map.maxX - trailing) + gap)
                : EdgeInsets(top: max(0, top - map.minY) + gap, leading: 0,
                             bottom: max(0, map.maxY - bottom) + gap, trailing: 0)
        }
    }

    private static let mumbai = CLLocationCoordinate2D(latitude: 19.055, longitude: 72.875)
    private static func camera(distance: Double) -> MapCamera {
        MapCamera(centerCoordinate: mumbai, distance: distance, heading: 0, pitch: 0)
    }

    private var metrics: Metrics { (hSize == .compact || vSize == .compact) ? .compact : .regular }

    var body: some View {
        let m = metrics
        ZStack {
            // The full-screen frame the map's insets count from, measured on an empty layer
            // so the insets can't feed back into the measurement.
            Color.clear
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { chrome.map = $0 }
                .ignoresSafeArea()
            cityMap
                .safeAreaPadding(chrome.mapInsets)
                .ignoresSafeArea()

            GeometryReader { geo in
                let wide = geo.size.width > geo.size.height
                Group {
                    if wide {
                        wideLayout(width: geo.size.width - m.margin * 2)
                    } else {
                        tallLayout
                    }
                }
                .padding(m.margin)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .onChange(of: wide, initial: true) { chrome.wide = wide }
            }
            // Same distance from the bottom edge as from the sides: the cards sit over the home
            // indicator's strip, as in Maps, instead of a margin above it.
            .ignoresSafeArea(edges: .bottom)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared || reduceMotion ? 0 : 24)
        }
        .environment(\.metrics, m)
        .sensoryFeedback(.impact(weight: .medium), trigger: role)
        .sheet(isPresented: $showSources) { DataSourcesView().environment(app) }
        .task {
            withAnimation(.smooth(duration: 0.7).delay(0.15)) { appeared = true }
            let target = Self.camera(distance: m == .compact ? 58_000 : 36_000)
            if reduceMotion {
                position = .camera(target)
            } else {
                try? await Task.sleep(for: .milliseconds(200))
                withAnimation(.smooth(duration: 2.6)) { position = .camera(target) }
            }
        }
    }

    // MARK: Layouts

    /// Roles on the left, conditions on the right, map in between.
    private func wideLayout(width: CGFloat) -> some View {
        let m = metrics
        let leading = min(420, (width - m.margin) * 0.52)
        let trailing = min(380, width - leading - m.margin)
        return HStack(alignment: .bottom, spacing: m.margin) {
            VStack(alignment: .leading, spacing: m.margin) {
                BrandCard()
                Spacer(minLength: 0)
                roleStack
            }
            .frame(width: leading)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxX } action: { chrome.leading = $0 }

            Spacer(minLength: 0)

            VStack(alignment: .trailing, spacing: m.margin) {
                infoButton
                Spacer(minLength: 0)
                ConditionsCard()
                    .frame(width: trailing)
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minX } action: { chrome.trailing = $0 }
            }
        }
    }

    /// What's happening up top (brand, city conditions), what to do at the bottom within thumb
    /// reach, and the live map between them.
    private var tallLayout: some View {
        let m = metrics
        return VStack(alignment: .leading, spacing: m.stackSpacing) {
            HStack(alignment: .top) {
                BrandCard()
                Spacer(minLength: m.margin)
                infoButton
            }
            ConditionsCard()
                .frame(maxWidth: 560)
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { chrome.top = $0 }
            Spacer(minLength: m.margin)
            roleStack
                .frame(maxWidth: 560)
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { chrome.bottom = $0 }
        }
    }

    // MARK: Map

    private var cityMap: some View {
        Map(position: $position, interactionModes: [.pan, .zoom, .rotate, .pitch]) {
            ForEach(app.activeFloods) { spot in
                MapCircle(center: spot.coordinate, radius: spot.radius)
                    .foregroundStyle(Theme.flood.opacity(0.28))
                    .stroke(Theme.flood, lineWidth: 1.5)
            }
            ForEach(app.hospitals) { h in
                Annotation(h.shortName, coordinate: h.coordinate, anchor: .center) {
                    Circle()
                        .fill(Theme.critical)
                        .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                        .frame(width: 13, height: 13)
                        .shadow(color: MapPalette.pinShadow, radius: 2, y: 1)
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(elevation: .realistic, pointsOfInterest: .excludingAll, showsTraffic: true))
        .mapControlVisibility(.hidden)
    }

    // MARK: Pieces

    private var infoButton: some View {
        Button("Data Sources", systemImage: "info") { showSources = true }
            .labelStyle(.iconOnly)
            .font(metrics.infoFont)
            .frame(width: metrics.infoSize, height: metrics.infoSize)
            .contentShape(.circle)
            .glassEffect(.regular.interactive(), in: .circle)
            .buttonStyle(.plain)
    }

    private var roleStack: some View {
        GlassEffectContainer(spacing: 16) {
            VStack(spacing: metrics.stackSpacing) {
                RoleCard(title: "Ambulance Crew",
                         detail: "Triage, pick the ready hospital, navigate.",
                         symbol: "light.beacon.max.fill", color: Theme.critical) { role = .crew }
                RoleCard(title: "Emergency Department",
                         detail: "See who's coming and get the team ready.",
                         symbol: "cross.case.fill", color: Theme.route) { role = .hospital }
                RoleCard(title: "Family",
                         detail: "Follow the ambulance and get to the hospital.",
                         symbol: "figure.2.and.child.holdinghands", color: Theme.family) { role = .family }
            }
        }
    }
}

// MARK: - Metrics

/// Sizes for regular (iPad) and compact (iPhone, or iPad in a narrow window) layouts.
private struct Metrics: Equatable {
    var margin: CGFloat
    var stackSpacing: CGFloat
    var cardRadius: CGFloat
    var cardPadding: CGFloat
    var roleIcon: CGFloat
    var roleTitle: Font
    var brandIcon: CGFloat
    var brandTitle: Font
    var chartHeight: CGFloat
    var infoSize: CGFloat
    var infoFont: Font

    static let regular = Metrics(margin: 24, stackSpacing: 12, cardRadius: 28, cardPadding: 16, roleIcon: 60,
                                 roleTitle: .title3.weight(.semibold), brandIcon: 56, brandTitle: .title2.weight(.bold),
                                 chartHeight: 64, infoSize: 48, infoFont: .title3.weight(.semibold))
    static let compact = Metrics(margin: 16, stackSpacing: 10, cardRadius: 24, cardPadding: 14, roleIcon: 48,
                                 roleTitle: .headline, brandIcon: 44, brandTitle: .title3.weight(.bold),
                                 chartHeight: 44, infoSize: 44, infoFont: .body.weight(.semibold))
}

private struct MetricsKey: EnvironmentKey {
    static let defaultValue = Metrics.regular
}

private extension EnvironmentValues {
    var metrics: Metrics {
        get { self[MetricsKey.self] }
        set { self[MetricsKey.self] = newValue }
    }
}

// MARK: - Brand

private struct BrandCard: View {
    @Environment(AppModel.self) private var app
    @Environment(\.metrics) private var m

    var body: some View {
        HStack(spacing: m.cardPadding - 2) {
            Image("BrandIcon")
                .resizable()
                .frame(width: m.brandIcon, height: m.brandIcon)
                .clipShape(.rect(cornerRadius: m.brandIcon * 0.23, style: .continuous))
                .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Ahead")
                    .font(m.brandTitle)
                TimelineView(.everyMinute) { _ in
                    Label("Mumbai · \(app.clockText) IST", systemImage: "location.fill")
                        .font(m == .compact ? .footnote : .subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, m.cardPadding - 4)
        .padding(.leading, m.cardPadding - 4)
        .padding(.trailing, m.cardPadding + 6)
        .glassEffect(.regular, in: .rect(cornerRadius: m.cardRadius - 2, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Role card

private struct RoleCard: View {
    let title: String
    let detail: String
    let symbol: String
    let color: Color
    let action: () -> Void
    @Environment(\.metrics) private var m

    var body: some View {
        Button(action: action) {
            HStack(spacing: m.cardPadding) {
                Image(systemName: symbol)
                    .font(.system(size: m.roleIcon * 0.43, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: m.roleIcon, height: m.roleIcon)
                    .background(color.gradient, in: .circle)
                    .shadow(color: color.opacity(0.35), radius: 8, y: 4)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(m.roleTitle)
                        .foregroundStyle(.primary)
                    Text(detail)
                        .font(m == .compact ? .footnote : .subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Image(systemName: "arrow.right")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: m.roleIcon * 0.62, height: m.roleIcon * 0.62)
                    .background(.fill.tertiary, in: .circle)
            }
            .padding(m.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect(cornerRadius: m.cardRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: m.cardRadius, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(detail)
    }
}

// MARK: - Conditions

/// Traffic is the headline because it moves ETAs the most: today's congestion curve with
/// the current hour lit, what it does to an ambulance's travel time, and when it changes.
private struct ConditionsCard: View {
    @Environment(AppModel.self) private var app
    @Environment(\.metrics) private var m

    var body: some View {
        TimelineView(.everyMinute) { _ in
            VStack(alignment: .leading, spacing: m == .compact ? 12 : 16) {
                header
                traffic
                Divider()
                HStack(spacing: 0) {
                    stat(app.monsoonSimulation ? "cloud.heavyrain.fill" : "cloud.rain.fill", "Rain",
                         app.monsoonSimulation ? "Monsoon" : rainText,
                         tint: (app.live.cityRainMMh ?? 0) >= 5 || app.monsoonSimulation ? Theme.flood : nil)
                    stat("water.waves", "Tide", tideText,
                         tint: app.highTideNow ? Theme.flood : nil)
                    stat(app.activeFloods.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                         "Flooding", app.activeFloods.isEmpty ? "None" : "\(app.activeFloods.count) spots",
                         tint: app.activeFloods.isEmpty ? Theme.ready : Theme.flood)
                    stat("checkmark.seal.fill", "Verified", "\(app.live.verifiedCount)/\(app.hospitals.count)", tint: nil)
                }
            }
            .padding(m.cardPadding + 4)
            .glassEffect(.regular, in: .rect(cornerRadius: m.cardRadius, style: .continuous))
        }
    }

    private var header: some View {
        HStack {
            Text("City Now").font(m == .compact ? .subheadline.weight(.semibold) : .headline)
            Spacer()
            if app.hourOverride != nil {
                StatusBadge(text: "Scenario \(app.clockText)", color: Theme.limited)
            } else {
                Label("Live", systemImage: "circle.fill")
                    .labelStyle(.titleAndIcon)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.ready)
                    .symbolEffect(.pulse, options: .repeating)
            }
        }
    }

    // MARK: Traffic

    private var hour: Int { app.currentHour }
    private var congestion: Double { MumbaiData.congestionByHour[hour] }

    private var level: (name: String, color: Color) {
        switch congestion {
        case ..<0.3: ("Light traffic", Theme.ready)
        case ..<0.6: ("Moderate traffic", .yellow)
        case ..<0.85: ("Heavy traffic", Theme.limited)
        default: ("Peak hour", Theme.critical)
        }
    }

    /// Same model as `MatchingEngine.estimate`: siren speed falls from ~40 km/h free-flow to ~20 at peak,
    /// and rain slows it further.
    private var delayPercent: Int {
        let slowdown = 40 / (40 - 20 * congestion) * app.rainFactor
        return Int(((slowdown - 1) * 100).rounded())
    }

    /// The next hour the level changes band: when a peak eases, or when the next one builds.
    private var nextChange: String? {
        let busy = congestion >= 0.6
        for step in 1..<24 {
            let h = (hour + step) % 24
            let c = MumbaiData.congestionByHour[h]
            if busy, c < 0.6 { return "Eases around \(String(format: "%02d:00", h))" }
            if !busy, c >= 0.85 { return "Peak from \(String(format: "%02d:00", h))" }
        }
        return nil
    }

    private var traffic: some View {
        VStack(alignment: .leading, spacing: m == .compact ? 8 : 12) {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: "car.fill")
                    .foregroundStyle(level.color)
                VStack(alignment: .leading, spacing: 2) {
                    Text(level.name)
                        .font(m == .compact ? .headline : .title3.weight(.semibold))
                    if let nextChange {
                        Text(nextChange)
                            .font(m == .compact ? .footnote : .subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(delayPercent > 0 ? "+\(delayPercent)%" : "Free flow")
                        .font(m == .compact ? .headline : .title3.weight(.semibold))
                        .foregroundStyle(level.color)
                        .contentTransition(.numericText())
                    Text("travel time")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .monospacedDigit()

            Chart(Array(MumbaiData.congestionByHour.enumerated()), id: \.offset) { item in
                BarMark(x: .value("Hour", item.offset), y: .value("Congestion", item.element),
                        width: .fixed(m == .compact ? 5 : 7))
                    .foregroundStyle(item.offset == hour ? level.color : Color.primary.opacity(0.16))
                    .cornerRadius(m == .compact ? 2 : 3)
            }
            .chartYScale(domain: 0...1)
            .chartYAxis(.hidden)
            .chartXScale(domain: -0.5...23.5)
            .chartXAxis {
                AxisMarks(values: [0, 6, 12, 18, 23]) { value in
                    AxisValueLabel {
                        if let h = value.as(Int.self) {
                            Text(h == 23 ? "24" : String(format: "%02d", h))
                        }
                    }
                }
            }
            .frame(height: m.chartHeight)
            .accessibilityLabel("Traffic through the day")
            .accessibilityValue("\(level.name) now, travel times \(delayPercent) percent longer than free flow")
        }
    }

    // MARK: Small stats

    private var rainText: String { app.live.cityRainMMh.map { String(format: "%.1f mm", $0) } ?? "—" }
    private var tideText: String { app.live.tideNow.map { String(format: "%.1f m", $0.height) } ?? "—" }

    private func stat(_ symbol: String, _ title: String, _ value: String, tint: Color?) -> some View {
        VStack(spacing: m == .compact ? 2 : 4) {
            Image(systemName: symbol)
                .font(m == .compact ? .body : .title3)
                .foregroundStyle(tint ?? .secondary)
                .frame(height: m == .compact ? 20 : 24)
            Text(value)
                .font(m == .compact ? .footnote.weight(.semibold) : .subheadline.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(title)
                .font(m == .compact ? .caption2 : .caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}
