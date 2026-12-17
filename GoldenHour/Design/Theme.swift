import Charts
import SwiftUI

// MARK: - Semantic colour

/// Ahead uses system colours only, so the app follows Light and Dark Mode,
/// Increase Contrast and Smart Invert without extra work. Colour carries meaning
/// (readiness, route, flooding); everything else uses the standard label hierarchy.
enum Theme {
    static let ready = Color.green
    static let limited = Color.orange
    static let critical = Color.red
    static let unverified = Color.gray
    static let flood = Color.cyan
    static let route = Color.blue
    static let modelled = Color.purple
    /// The Family role: warm, and apart from every status colour.
    static let family = Color.pink
    /// Brand colour, used only for the golden-hour clock.
    static let gold = Color(red: 0.957, green: 0.690, blue: 0.180)

    static func color(_ s: CapStatus) -> Color {
        switch s {
        case .ready: ready
        case .limited: limited
        case .unavailable: critical
        case .unknown: unverified
        }
    }

    static func symbol(_ s: CapStatus) -> String {
        switch s {
        case .ready: "checkmark.circle.fill"
        case .limited: "exclamationmark.circle.fill"
        case .unavailable: "xmark.circle.fill"
        case .unknown: "questionmark.circle"
        }
    }

    static func readinessColor(_ p: Double, confidence: Double) -> Color {
        if confidence < 0.35 { return unverified }
        switch p {
        case 0.75...: return ready
        case 0.4..<0.75: return limited
        default: return critical
        }
    }

    static func color(_ k: Reason.Kind) -> Color {
        switch k {
        case .good: ready
        case .warning: limited
        case .bad: critical
        case .info: .secondary
        }
    }
}

// MARK: - Status

/// A coloured dot followed by text: the standard way to show a state.
struct StatusLabel: View {
    let text: String
    let color: Color

    var body: some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: "circle.fill")
                .imageScale(.small)
                .scaleEffect(0.6)
                .foregroundStyle(color)
        }
        .labelStyle(.titleAndIcon)
    }
}

/// Small tinted capsule for a single status word, such as "New" or "Accepted".
struct StatusBadge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.15), in: .capsule)
    }
}

enum DataKind: String {
    case live = "Live", simulated = "Simulated", real = "Static", modelled = "Modelled", unavailable = "Unavailable"

    var color: Color {
        switch self {
        case .live: Theme.ready
        case .simulated: Theme.limited
        case .real: Theme.route
        case .modelled: Theme.modelled
        case .unavailable: Theme.unverified
        }
    }
}

struct DataBadge: View {
    let kind: DataKind
    var body: some View { StatusBadge(text: kind.rawValue, color: kind.color) }
}

// MARK: - Golden Hour clock

/// 60 minutes from the incident, drawn like a system activity ring.
/// Turns red in the last 15 minutes.
struct GoldenHourRing: View {
    var start: Date?
    var size: CGFloat = 56
    var lineWidth: CGFloat = 6
    var showsLabel = true

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let elapsed = start.map { ctx.date.timeIntervalSince($0) } ?? 0
            let frac = min(1, elapsed / 3600)
            let color = frac > 0.75 ? Theme.critical : Theme.gold
            ZStack {
                Circle().stroke(color.opacity(0.2), lineWidth: lineWidth)
                Circle()
                    .trim(from: 0, to: max(0.001, frac))
                    .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                if showsLabel {
                    Text(Duration.seconds(elapsed).formatted(.time(pattern: .minuteSecond)))
                        .font(.system(size: size * 0.24, weight: .semibold).monospacedDigit())
                        .foregroundStyle(start == nil ? .secondary : .primary)
                        .contentTransition(.numericText())
                }
            }
            .frame(width: size, height: size)
            .accessibilityElement()
            .accessibilityLabel("Golden hour")
            .accessibilityValue(start == nil ? "Not started" : "\(Int(elapsed / 60)) of 60 minutes elapsed")
        }
    }
}

// MARK: - Score breakdown

/// The score as a stacked bar: drive, door-to-treatment and readiness risk, in minutes.
struct ScoreChart: View {
    let rec: Recommendation

    private var parts: [(String, Double)] {
        [("Drive", rec.eta.p75 / 60), ("To treatment", rec.doorToTreatment), ("Risk", rec.riskMinutes)]
    }

    var body: some View {
        Chart(parts, id: \.0) { part in
            BarMark(x: .value("Minutes", part.1), y: .value("Score", "Score"))
                .foregroundStyle(by: .value("Part", part.0))
        }
        .chartForegroundStyleScale(["Drive": Theme.route, "To treatment": Color.gray, "Risk": Theme.critical])
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { v in
                AxisGridLine()
                AxisValueLabel { if let m = v.as(Double.self) { Text("\(Int(m)) min") } }
            }
        }
        .chartLegend(position: .bottom, alignment: .leading)
        .frame(height: 84)
        .accessibilityLabel("Score breakdown")
        .accessibilityValue(parts.map { "\($0.0) \(Int($0.1.rounded())) minutes" }.joined(separator: ", "))
    }
}

// MARK: - Sparkline

struct Sparkline: View {
    let values: [Double]
    var color: Color = .secondary

    var body: some View {
        Chart(Array(values.enumerated()), id: \.offset) { item in
            LineMark(x: .value("t", item.offset), y: .value("v", item.element))
                .foregroundStyle(color)
                .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                .interpolationMethod(.monotone)
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartYScale(domain: (values.min() ?? 0) - 4 ... (values.max() ?? 1) + 4)
        .accessibilityHidden(true)
    }
}

// MARK: - Layout

/// Wrapping layout for short items.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 400
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, maxX: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > width, x > 0 { x = 0; y += rowH + spacing; rowH = 0 }
            x += s.width + spacing
            maxX = max(maxX, x)
            rowH = max(rowH, s.height)
        }
        return CGSize(width: proposal.width ?? maxX, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowH = max(rowH, s.height)
        }
    }
}

/// A filled circle holding a white symbol: sits naturally inside capsules and glass.
struct CircleIcon: View {
    let symbol: String
    var color: Color = .accentColor
    var size: CGFloat = 32

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.44, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color, in: .circle)
            .accessibilityHidden(true)
    }
}

/// A rounded, filled square holding a white symbol, like the icons in Settings.
struct IconTile: View {
    let symbol: String
    var color: Color = .accentColor
    var size: CGFloat = 30

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color, in: .rect(cornerRadius: size * 0.24, style: .continuous))
            .accessibilityHidden(true)
    }
}

// MARK: - Floating glass

extension Glass {
    /// Liquid Glass for everything that floats over the map: clear enough to see the streets
    /// through it, with the system's adaptive tinting keeping text legible.
    static var floating: Glass { .regular }

    /// The large content panel uses the same translucent glass, so the map shows through it.
    static var panel: Glass { .regular }
}

/// Row background for lists that sit on glass: a faint veil instead of an opaque card,
/// so rows read as grouped while the glass and map stay visible behind them.
struct GlassRowBackground: View {
    var selected = false
    var body: some View {
        Rectangle().fill(selected ? AnyShapeStyle(Color.accentColor.opacity(0.18)) : AnyShapeStyle(.white.opacity(0.0001)))
            .background(Color(.systemBackground).opacity(selected ? 0.25 : 0.32))
    }
}

extension View {
    /// Lists and forms placed on Liquid Glass: no opaque backdrop, translucent rows.
    func glassList() -> some View {
        scrollContentBackground(.hidden)
    }
}

// MARK: - Panel cards

/// A card inside the crew panel. On iPad the panel floats over the map and its cards are
/// Liquid Glass. On iPhone the panel is a sheet, which is already glass, so its cards are
/// flat system fills instead: glass never sits on glass.
struct PanelSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    var tint: Color?
    var interactive: Bool
    @Environment(\.horizontalSizeClass) private var sizeClass

    func body(content: Content) -> some View {
        if sizeClass == .compact {
            content.background {
                if let tint { shape.fill(tint) } else { shape.fill(Color(.secondarySystemGroupedBackground)) }
            }
        } else {
            let glass: Glass = tint.map { Glass.regular.tint($0) } ?? .regular
            content.glassEffect(interactive ? glass.interactive() : glass, in: shape)
        }
    }
}

extension View {
    func panelSurface(_ shape: some InsettableShape, tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(PanelSurface(shape: shape, tint: tint, interactive: interactive))
    }
}
