import MapKit
import SwiftUI

// MARK: - Map palette

/// Route colours sampled from Apple Maps driving guidance, in Light and Dark Mode.
enum MapPalette {
    /// Active route: bright blue fill on a deeper blue casing.
    static let routeFill = Color(light: .init(red: 0.10, green: 0.53, blue: 1.00, alpha: 1), dark: .init(red: 0.22, green: 0.60, blue: 1.00, alpha: 1))
    static let routeCasing = Color(light: .init(red: 0.03, green: 0.33, blue: 0.80, alpha: 1), dark: .init(red: 0.02, green: 0.24, blue: 0.62, alpha: 1))
    /// A faint highlight down the middle of the line, which gives it Apple Maps' slightly raised look.
    static let routeSheen = Color.white.opacity(0.22)
    /// Alternative routes: paler, so the chosen route reads first.
    static let altFill = Color(light: .init(red: 0.62, green: 0.76, blue: 0.98, alpha: 1), dark: .init(red: 0.33, green: 0.45, blue: 0.66, alpha: 1))
    static let altCasing = Color(light: .init(red: 0.36, green: 0.52, blue: 0.80, alpha: 1), dark: .init(red: 0.18, green: 0.27, blue: 0.44, alpha: 1))
    /// Pin chrome.
    static let pinStroke = Color.white
    static let pinShadow = Color.black.opacity(0.45)
}

extension Color {
    /// A colour that follows the system appearance.
    init(light: UIColor, dark: UIColor) {
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }
}

// MARK: - Route

/// A route drawn the way Apple Maps draws one: casing, fill and a soft centre sheen, laid on the
/// road surface (above roads, beneath labels and buildings) so it follows the street.
struct RouteLine: MapContent {
    let coordinates: [CLLocationCoordinate2D]
    var active = true
    var width: CGFloat = 8
    /// `.aboveRoads` tucks the line under labels and buildings; navigation uses `.aboveLabels`
    /// so 3D buildings never hide the road ahead.
    var level: MKOverlayLevel = .aboveRoads

    var body: some MapContent {
        if coordinates.count > 1 {
            MapPolyline(coordinates: coordinates)
                .stroke(active ? MapPalette.routeCasing : MapPalette.altCasing,
                        style: StrokeStyle(lineWidth: width + 4, lineCap: .round, lineJoin: .round))
                .mapOverlayLevel(level: level)
            MapPolyline(coordinates: coordinates)
                .stroke(active ? MapPalette.routeFill : MapPalette.altFill,
                        style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
                .mapOverlayLevel(level: level)
            if active {
                MapPolyline(coordinates: coordinates)
                    .stroke(MapPalette.routeSheen, style: StrokeStyle(lineWidth: max(1.5, width * 0.28), lineCap: .round, lineJoin: .round))
                    .mapOverlayLevel(level: level)
            }
        }
    }
}

// MARK: - Pin shape

/// Teardrop pin: circular head with a tapered point. The point is at the bottom centre.
nonisolated struct PinShape: Shape {
    func path(in rect: CGRect) -> Path {
        let r = rect.width / 2
        let cx = rect.midX
        let cy = rect.minY + r
        let tip = CGPoint(x: cx, y: rect.maxY)
        // Angle where the tangent lines from the tip meet the circle.
        let d = tip.y - cy
        let a = asin(min(1, r / d))
        var p = Path()
        p.move(to: tip)
        p.addArc(center: CGPoint(x: cx, y: cy), radius: r,
                 startAngle: .radians(.pi / 2 + a), endAngle: .radians(.pi / 2 - a), clockwise: false)
        p.closeSubpath()
        return p
    }
}

/// Generic pin with a glyph or number in the head. Anchor the annotation at `.bottom`.
struct MapPin<Glyph: View>: View {
    var color: Color
    var size: CGFloat = 30
    @ViewBuilder var glyph: Glyph

    var body: some View {
        ZStack(alignment: .top) {
            PinShape()
                .fill(color)
                .overlay(PinShape().stroke(MapPalette.pinStroke, lineWidth: 2))
            glyph
                .frame(width: size, height: size)
        }
        .frame(width: size, height: size * 1.32)
        .compositingGroup()
        .shadow(color: MapPalette.pinShadow, radius: 3, y: 2)
    }
}

// MARK: - Hospital markers

enum HospitalMarkerStyle: Equatable {
    /// Every hospital, before a case is triaged.
    case idle
    /// A ranked candidate.
    case ranked(rank: Int, color: Color, selected: Bool)
    /// Set aside: lacks a requirement or is confidently not ready.
    case excluded
    /// Not relevant to the current case.
    case background
    /// The chosen destination while en route.
    case destination
}

struct HospitalMarker: View {
    let style: HospitalMarkerStyle

    var body: some View {
        switch style {
        case .idle:
            glyphDot(size: 22, fill: Theme.critical, ring: .white, glyphColor: .white)
        case .background:
            Circle()
                .fill(Color.gray)
                .overlay(Circle().strokeBorder(.white, lineWidth: 1.5))
                .frame(width: 10, height: 10)
                .shadow(color: MapPalette.pinShadow, radius: 2, y: 1)
        case .excluded:
            ZStack {
                Circle().fill(.white)
                Circle().strokeBorder(Theme.critical, lineWidth: 1.5)
                Image(systemName: "xmark").font(.system(size: 7, weight: .heavy)).foregroundStyle(Theme.critical)
            }
            .frame(width: 16, height: 16)
            .shadow(color: MapPalette.pinShadow, radius: 2, y: 1)
        case .ranked(let rank, let color, let selected):
            MapPin(color: color, size: selected ? 38 : 28) {
                Text("\(rank)")
                    .font(.system(size: selected ? 16 : 13, weight: .bold).monospacedDigit())
                    .foregroundStyle(.white)
            }
            .animation(.snappy(duration: 0.2), value: selected)
        case .destination:
            MapPin(color: Theme.ready, size: 38) {
                Image(systemName: "cross.fill").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
            }
        }
    }

    private func glyphDot(size: CGFloat, fill: Color, ring: Color, glyphColor: Color) -> some View {
        ZStack {
            Circle().fill(fill)
            Circle().strokeBorder(ring, lineWidth: 1.5)
            Image(systemName: "cross.fill").font(.system(size: size * 0.42, weight: .bold)).foregroundStyle(glyphColor)
        }
        .frame(width: size, height: size)
        .shadow(color: MapPalette.pinShadow, radius: 2, y: 1)
    }

    /// Annotation anchor for this style: pins sit on their tip, dots on their centre.
    static func anchor(for style: HospitalMarkerStyle) -> UnitPoint {
        switch style {
        case .ranked, .destination: .bottom
        default: .center
        }
    }
}

// MARK: - Incident

struct IncidentMarker: View {
    var size: CGFloat = 34
    var body: some View {
        MapPin(color: Theme.critical, size: size) {
            Image(systemName: "staroflife.fill").font(.system(size: size * 0.4, weight: .bold)).foregroundStyle(.white)
        }
    }
}

/// Small inline glyph matching the incident pin, for use in lists.
struct IncidentGlyph: View {
    var body: some View {
        Image(systemName: "staroflife.fill")
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 22, height: 22)
            .background(Theme.critical, in: .circle)
            .overlay(Circle().strokeBorder(.white, lineWidth: 1.5))
    }
}

// MARK: - Ambulance

/// The navigation puck, modelled on Apple Maps driving guidance: a bevelled blue arrow with a
/// white rim, resting on a Liquid Glass disc that lies flat on the road and tilts with the camera.
struct AmbulanceMarker: View {
    /// Direction of travel, degrees from north.
    var heading: Double
    /// The camera's heading, so the arrow points along the road on a rotated map.
    var mapHeading: Double = 0
    /// The camera's pitch, so the puck lies on the ground like the route does.
    var pitch: Double = 0
    var size: CGFloat = 54

    var body: some View {
        // Flattened by the camera's pitch so it lies on the road; a plain scale, not a 3D
        // transform, so it redraws cheaply every frame and never shimmers.
        let squash = cos(min(70, max(0, pitch)) * .pi / 180) * 0.45 + 0.55
        ZStack {
            Circle()
                .fill(.white)
                .shadow(color: .black.opacity(0.3), radius: size * 0.08, y: size * 0.04)
            Circle()
                .fill(Color.accentColor.gradient)
                .padding(size * 0.08)
            Image(systemName: "location.north.fill")
                .font(.system(size: size * 0.4, weight: .semibold))
                .foregroundStyle(.white)
                .rotationEffect(.degrees(heading - mapHeading))
        }
        .frame(width: size, height: size)
        .scaleEffect(x: 1, y: squash)
        .drawingGroup()
        .frame(width: size * 1.2, height: size * 1.2)
        .accessibilityElement()
        .accessibilityLabel("Ambulance")
    }
}

/// Bevelled navigation arrow: the left half lit, the right half in shade, outlined in white.
struct NavigationArrow: View {
    var size: CGFloat = 28

    var body: some View {
        ZStack {
            NavArrow()
                .fill(.white)
                .frame(width: size, height: size)
                .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
            NavArrow()
                .fill(MapPalette.routeFill)
                .frame(width: size * 0.74, height: size * 0.74)
                .offset(y: size * 0.025)
            NavArrowHalf()
                .fill(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.1)], startPoint: .top, endPoint: .bottom))
                .frame(width: size * 0.74, height: size * 0.74)
                .offset(y: size * 0.025)
        }
        .frame(width: size, height: size)
    }
}

/// Navigation arrow with a notched tail, like `location.north.fill`.
nonisolated struct NavArrow: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - r.width * 0.08, y: r.maxY - r.height * 0.04))
        p.addQuadCurve(to: CGPoint(x: r.midX, y: r.maxY - r.height * 0.26),
                       control: CGPoint(x: r.midX + r.width * 0.12, y: r.maxY - r.height * 0.2))
        p.addQuadCurve(to: CGPoint(x: r.minX + r.width * 0.08, y: r.maxY - r.height * 0.04),
                       control: CGPoint(x: r.midX - r.width * 0.12, y: r.maxY - r.height * 0.2))
        p.closeSubpath()
        return p
    }
}

/// Left half of `NavArrow`, used for the lit side of the bevel.
nonisolated struct NavArrowHalf: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addLine(to: CGPoint(x: r.midX, y: r.maxY - r.height * 0.26))
        p.addQuadCurve(to: CGPoint(x: r.minX + r.width * 0.08, y: r.maxY - r.height * 0.04),
                       control: CGPoint(x: r.midX - r.width * 0.12, y: r.maxY - r.height * 0.2))
        p.closeSubpath()
        return p
    }
}

// MARK: - Flooding

struct FloodTag: View {
    let name: String
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "water.waves").font(.caption2.weight(.bold)).foregroundStyle(Theme.flood)
            Text(name).font(.caption2.weight(.semibold)).foregroundStyle(.primary)
        }
        .padding(.horizontal, 8)
        .frame(height: 22)
        .background(.regularMaterial, in: .capsule)
        .shadow(color: MapPalette.pinShadow, radius: 2, y: 1)
    }
}

/// Flood hotspot overlay: tinted area, dashed edge, labelled.
struct FloodZone: MapContent {
    let hotspot: FloodHotspot

    var body: some MapContent {
        MapCircle(center: hotspot.coordinate, radius: hotspot.radius)
            .foregroundStyle(Theme.flood.opacity(0.16))
            .stroke(Theme.flood.opacity(0.85), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
        Annotation(hotspot.name, coordinate: hotspot.coordinate) {
            FloodTag(name: hotspot.name)
        }
        .annotationTitles(.hidden)
    }
}
