import MapKit
import SwiftUI

/// Camera values the navigation puck needs. Kept apart from `CrewView` so a moving camera
/// redraws only the puck, not the whole map.
@Observable
final class MapCameraState {
    var heading: Double = 0
    var pitch: Double = 0
}

/// The ambulance workspace, built like Maps on iPad: a full-bleed map with a floating
/// Liquid Glass panel that follows the case (triage → choose → handover). During transport
/// the panel gives way to turn-by-turn chrome: guidance and trip on the left, actions on the right.
struct CrewView: View {
    var isStandaloneWindow = false
    var onExit: (() -> Void)? = nil

    @Environment(AppModel.self) private var app
    @State private var position: MapCameraPosition = .region(MKCoordinateRegion(center: MumbaiData.incidentPresets[0].coordinate,
                                                                                 latitudinalMeters: 9000, longitudinalMeters: 14000))
    @State private var follow = true
    @State private var showSources = false
    @State private var showPanel = true
    @State private var showTripDetails = false
    @State private var camera = MapCameraState()
    /// Voice triage lives here so its card can float over the map, apart from the panel.
    @State private var voice = VoiceTriage()
    /// Shared by the map and the compass and pitch buttons, which live in our own control column.
    @Namespace private var mapScope
    /// Navigation path of the panel's ranking list; a map tap pushes the hospital's detail.
    @State private var rankingPath: [String] = []

    private var crew: CrewSession { app.crew }
    private var navigating: Bool { crew.phase == .enRoute }

    private enum Metrics {
        static let margin = NavMetrics.margin
        static let spacing = NavMetrics.spacing
        static let radius: CGFloat = NavMetrics.cardRadius
        static let compactWidth: CGFloat = 760
        static let controlHeight: CGFloat = 52
    }

    var body: some View {
        // Read here, outside the GeometryReader, so changes always reach the floating views.
        let island = (phase: crew.phase, searching: crew.isSearching, selected: crew.selected?.id, condition: crew.condition)
        let start = startCandidate
        GeometryReader { geo in
            let compact = geo.size.width < Metrics.compactWidth
            let chrome = chromeInsets(geo.safeAreaInsets)
            let full = CGSize(width: geo.size.width + geo.safeAreaInsets.leading + geo.safeAreaInsets.trailing,
                              height: geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom)
            // About 370 pt on an 11-inch iPad in landscape; never narrower than 340.
            let column = min(400, max(340, (full.width * 0.315).rounded()))
            ZStack(alignment: .topLeading) {
                CrewMap(position: $position, follow: $follow, showPanel: $showPanel,
                        rankingPath: $rankingPath, camera: camera, scope: mapScope)
                    .safeAreaPadding(mapInsets(compact: compact, size: full, chrome: chrome, column: column))

                Group {
                    if navigating {
                        navigationLayout(compact: compact, column: column)
                            .transition(.opacity)
                    } else if crew.phase == .arrived {
                        EmptyView()
                    } else if compact {
                        compactLayout(height: full.height - chrome.top - chrome.bottom, island: island, start: start)
                    } else {
                        regularLayout(column: column, island: island, start: start)
                    }
                }
                .padding(chrome)

                if compact && (crew.phase == .intake || crew.phase == .ranking) {
                    phonePanel(fullHeight: full.height - chrome.top - chrome.bottom)
                        .padding(.top, crew.phase == .intake ? 0 : geo.safeAreaInsets.top)
                }

                // Handover takes the whole screen: the drive is over, the map is no longer the point.
                if crew.phase == .arrived {
                    ArrivalScreen(compact: compact, insets: chrome)
                        .transition(.opacity)
                }
            }
            .mapScope(mapScope)
            .ignoresSafeArea()
        }
        .environment(voice)
        .environment(\.voiceCardFloats, !compactWidth)
        .onGeometryChange(for: Bool.self) { $0.size.width < Metrics.compactWidth } action: { compactWidth = $0 }
        .animation(.spring(duration: 0.5, bounce: 0.12), value: showPanel)
        .animation(.smooth(duration: 0.4), value: showTripDetails)
        .animation(.smooth(duration: 0.4), value: crew.phase)
        .animation(.spring(duration: 0.45, bounce: 0.15), value: crew.banner?.id)
        .sheet(isPresented: $showSources) { DataSourcesView().environment(app) }
        .onChange(of: crew.phase) { _, p in
            if p != .enRoute { showTripDetails = false }
            updateCamera(for: p)
        }
        .onChange(of: crew.selectedID) { _, _ in if crew.phase == .ranking { fitRanking(selectedOnly: true) } }
        .onChange(of: crew.recommendations.map(\.id)) { _, _ in if crew.phase == .ranking { fitRanking(selectedOnly: false) } }
        .onChange(of: crew.incidentName) { _, _ in if crew.phase == .intake { updateCamera(for: .intake) } }
        // iPad keeps the map's insets when the panel hides, so the map holds still while it slides.
        .onChange(of: showTripDetails) { _, _ in if !follow { showOverview() } }
    }

    // MARK: Layout

    @State private var compactWidth = false

    private typealias IslandState = (phase: CrewSession.Phase, searching: Bool, selected: String?, condition: EmergencyCondition?)

    /// The hospital the Start card offers: the selected one, once the ranking has settled.
    private var startCandidate: Recommendation? {
        guard crew.phase == .ranking, !crew.isSearching else { return nil }
        return crew.selected
    }

    /// The same distance from every screen edge. The top sits just under the status bar,
    /// the bottom ignores the home indicator, as in Maps.
    private func chromeInsets(_ safe: EdgeInsets) -> EdgeInsets {
        EdgeInsets(top: max(Metrics.margin, safe.top + 6),
                   leading: safe.leading + Metrics.margin,
                   bottom: Metrics.margin,
                   trailing: safe.trailing + Metrics.margin)
    }

    private func regularLayout(column: CGFloat, island: IslandState, start: Recommendation?) -> some View {
        HStack(alignment: .top, spacing: Metrics.margin) {
            // The panel slides out to the leading edge; a small glass button takes its place.
            ZStack(alignment: .topLeading) {
                if showPanel {
                    panel
                        .frame(width: column)
                        .frame(maxHeight: .infinity)
                        .transition(.asymmetric(
                            insertion: .offset(x: -(column + Metrics.margin * 2)).combined(with: .opacity),
                            removal: .offset(x: -(column + Metrics.margin * 2)).combined(with: .opacity)))
                } else {
                    showPanelButton
                        .transition(.scale(scale: 0.6, anchor: .topLeading).combined(with: .opacity))
                }
            }
            .frame(width: showPanel ? column : Metrics.controlHeight, alignment: .topLeading)
            mapOverlay(compact: false, island: island, start: start)
        }
    }

    /// iPhone. Triage is a full screen of its own; choosing a hospital splits the screen into
    /// the routes map above and an opaque list below. No sheet, nothing layered on glass.
    @ViewBuilder
    private func compactLayout(height: CGFloat, island: IslandState, start: Recommendation?) -> some View {
        if crew.phase == .ranking {
            VStack(spacing: 0) {
                mapOverlay(compact: true, island: island, start: nil)
                    .padding(.bottom, Metrics.spacing)
                Color.clear.frame(height: phoneListHeight(height))
            }
        }
    }

    /// Height of the iPhone hospital list: a little over half the screen, so three routes
    /// stay readable on the map above it.
    private func phoneListHeight(_ height: CGFloat) -> CGFloat {
        (height * 0.56).rounded()
    }

    /// The iPhone panel, laid out edge to edge (outside the chrome padding).
    @ViewBuilder
    private func phonePanel(fullHeight: CGFloat) -> some View {
        switch crew.phase {
        case .intake:
            CrewSidebar(path: $rankingPath, onExit: onExit, onHide: nil)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        case .ranking:
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                CrewSidebar(path: $rankingPath, onExit: onExit, onHide: nil)
                    .frame(height: phoneListHeight(fullHeight) + Metrics.margin)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous))
                    .shadow(color: .black.opacity(0.12), radius: 16, y: -2)
            }
            .ignoresSafeArea(edges: .bottom)
            .transition(.move(edge: .bottom))
        default:
            EmptyView()
        }
    }

    private func presentSources() { showSources = true }

    /// Turn-by-turn. iPad: one panel on the left with guidance on top and the trip below,
    /// actions on the right. iPhone: guidance on top, trip card at the bottom.
    @ViewBuilder
    private func navigationLayout(compact: Bool, column: CGFloat) -> some View {
        if compact {
            // Guidance across the top, trip across the bottom, both full width as in Maps on
            // iPhone. Overview and End sit just above the trip card, at the trailing edge.
            VStack(spacing: Metrics.spacing) {
                ManeuverCard()
                if let b = crew.banner {
                    CrewBannerView(banner: b)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                if showTripDetails {
                    TripDetailsPanel()
                        .frame(maxHeight: .infinity)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else {
                    Spacer(minLength: 0)
                    HStack {
                        Spacer(minLength: 0)
                        NavigationActionRail(follow: $follow, showDetails: $showTripDetails, showsDetailsToggle: false,
                                             compact: true, onOverview: showOverview, onRecenter: recenter)
                    }
                    .transition(.opacity)
                }
                TripCard(showDetails: $showTripDetails)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            HStack(alignment: .top, spacing: Metrics.margin) {
                NavigationPanel()
                    .frame(width: column)
                    .frame(maxHeight: .infinity)

                VStack(alignment: .trailing, spacing: Metrics.spacing) {
                    HStack(alignment: .top, spacing: Metrics.spacing) {
                        if let b = crew.banner {
                            CrewBannerView(banner: b)
                                .transition(.move(edge: .top).combined(with: .opacity))
                        }
                        Spacer(minLength: 0)
                        MapControlCluster(scope: mapScope, showSources: { showSources = true })
                    }
                    Spacer(minLength: 0)
                    NavigationActionRail(follow: $follow, showDetails: $showTripDetails, showsDetailsToggle: false,
                                         onOverview: showOverview, onRecenter: recenter)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
            }
        }
    }

    private var panel: some View {
        CrewSidebar(path: $rankingPath, onExit: onExit, onHide: { withAnimation(.spring(duration: 0.5, bounce: 0.12)) { showPanel = false } })
            .clipShape(.rect(cornerRadius: Metrics.radius, style: .continuous))
            // A neutral tint keeps the panel legible over water and parks, where clear glass picks up colour.
            .glassEffect(.panel, in: .rect(cornerRadius: Metrics.radius, style: .continuous))
    }

    private var showPanelButton: some View {
        Button { withAnimation(.spring(duration: 0.5, bounce: 0.12)) { showPanel = true } } label: {
            Image(systemName: "sidebar.left")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(.primary)
                .frame(width: Metrics.controlHeight, height: Metrics.controlHeight)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.floating.interactive(), in: .circle)
        .accessibilityLabel("Show Panel")
    }

    /// Everything that floats over the visible part of the map.
    private func mapOverlay(compact: Bool, island: IslandState, start: Recommendation?) -> some View {
        VStack(spacing: Metrics.spacing) {
            HStack(alignment: .top, spacing: Metrics.spacing) {
                if !compact {
                    Spacer(minLength: 0)
                    CaseIsland(phase: island.phase, isSearching: island.searching,
                               selectedID: island.selected, condition: island.condition)
                }
                Spacer(minLength: 0)
                MapControlCluster(scope: mapScope, showSources: presentSources)
            }
            if let b = crew.banner {
                CrewBannerView(banner: b)
                    .transition(.move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.96, anchor: .top)))
            }
            Spacer(minLength: 0)
            if !compact && voice.isActive && crew.phase == .intake {
                VoiceTriageFloatingCard(voice: voice, onFinish: {
                    Task { await voice.finish(applyingTo: app.crew) }
                }, onRetry: { Task { await voice.start(autoFinishing: app.crew) } })
                .frame(maxWidth: 640)
                .padding(.horizontal, 8)
                .transition(.move(edge: .bottom).combined(with: .opacity).combined(with: .scale(scale: 0.96, anchor: .bottom)))
            } else {
                MapBottomAccessory(compact: compact, candidate: start)
            }
        }
        .frame(maxWidth: .infinity)
        .animation(.spring(duration: 0.5, bounce: 0.15), value: voice.isActive)
    }

    /// Insets that keep map controls and camera framing clear of the floating chrome.
    private func mapInsets(compact: Bool, size: CGSize, chrome: EdgeInsets, column: CGFloat) -> EdgeInsets {
        let top = chrome.top + Metrics.controlHeight + Metrics.spacing
        let bottom = chrome.bottom + 44 + Metrics.spacing
        if navigating {
            if compact {
                return EdgeInsets(top: size.height * 0.3, leading: chrome.leading,
                                  bottom: size.height * 0.25, trailing: chrome.trailing)
            }
            // Balanced so the puck sits in the middle of the open map between the column and the rail.
            let leading = chrome.leading + column + Metrics.margin
            let rail = chrome.trailing + NavMetrics.railButton + Metrics.margin
            return EdgeInsets(top: chrome.top, leading: leading, bottom: chrome.bottom, trailing: rail)
        }
        let choosing = crew.phase == .ranking
        let trailing = chrome.trailing + (choosing && !compact ? 320 + Metrics.margin : 0)
        if compact {
            let list = choosing ? phoneListHeight(size.height - chrome.top - chrome.bottom) + Metrics.margin : 0
            return EdgeInsets(top: top, leading: chrome.leading,
                              bottom: list + Metrics.spacing, trailing: chrome.trailing)
        }
        return EdgeInsets(top: top, leading: chrome.leading + column + Metrics.margin, bottom: bottom, trailing: trailing)
    }

    // MARK: Camera

    private func updateCamera(for phase: CrewSession.Phase) {
        switch phase {
        case .intake:
            withAnimation(.smooth(duration: 1.2)) {
                position = .camera(MapCamera(centerCoordinate: crew.incident, distance: 16_000, heading: 0, pitch: 40))
            }
        case .ranking:
            fitRanking(selectedOnly: false)
        case .enRoute:
            follow = false
            withAnimation(.smooth(duration: 1.0)) { position = .camera(navigationCamera) }
            Task { try? await Task.sleep(for: .milliseconds(1050)); if crew.phase == .enRoute { follow = true } }
        case .arrived:
            guard let h = crew.chosen?.hospital else { return }
            withAnimation(.smooth(duration: 2)) {
                position = .camera(MapCamera(centerCoordinate: h.coordinate, distance: 700, heading: crew.heading + 30, pitch: 65))
            }
        }
    }

    private func refitAfterLayoutChange() {
        switch crew.phase {
        case .ranking: fitRanking(selectedOnly: rankingPath.isEmpty == false)
        case .intake: updateCamera(for: .intake)
        default: break
        }
    }

    /// Frames the pickup and candidate routes. The map's safe-area insets keep them clear of the panel.
    private func fitRanking(selectedOnly: Bool) {
        let origin = crew.searchOrigin ?? crew.incident
        var coords = [origin]
        if selectedOnly, let sel = crew.selected {
            coords.append(contentsOf: sel.route?.coordinates ?? [sel.hospital.coordinate])
        } else {
            coords.append(contentsOf: crew.recommendations.prefix(3).map(\.hospital.coordinate))
            coords.append(contentsOf: crew.selected?.route?.coordinates ?? [])
        }
        fit(coords)
    }

    private func fit(_ coords: [CLLocationCoordinate2D]) {
        guard coords.count > 1 else { return }
        var rect = MKMapRect.null
        for c in coords {
            let p = MKMapPoint(c)
            rect = rect.union(MKMapRect(x: p.x, y: p.y, width: 0, height: 0))
        }
        rect = rect.insetBy(dx: -(rect.size.width * 0.12 + 800), dy: -(rect.size.height * 0.12 + 800))
        withAnimation(.smooth(duration: 1.0)) { position = .rect(rect) }
    }

    private var navigationCamera: MapCamera { CrewMap.navigationCamera(crew, heading: crew.heading) }

    private func showOverview() {
        follow = false
        guard let plan = crew.plan else { return }
        fit([crew.ambulance] + plan.remainingCoordinates(from: crew.traveled))
    }

    private func recenter() {
        withAnimation(.smooth(duration: 0.8)) { position = .camera(navigationCamera) }
        // Resume per-frame following once the glide back has landed.
        Task { try? await Task.sleep(for: .milliseconds(850)); follow = true }
    }
}

/// The crew map. Its own view, so the ambulance moving 60 times a second redraws only the map.
private struct CrewMap: View {
    @Binding var position: MapCameraPosition
    @Binding var follow: Bool
    @Binding var showPanel: Bool
    @Binding var rankingPath: [String]
    let camera: MapCameraState
    let scope: Namespace.ID

    @Environment(AppModel.self) private var app
    /// Camera heading, eased more slowly than the puck so the map turns gently and the puck leads.
    @State private var cameraHeading: Double = 0
    @State private var lastFrame = Date.now

    private var crew: CrewSession { app.crew }
    private var navigating: Bool { crew.phase == .enRoute }

    /// Driving camera: the ambulance sits at the centre of the open map, looking along the road.
    static func navigationCamera(_ crew: CrewSession, heading: Double) -> MapCamera {
        MapCamera(centerCoordinate: crew.ambulance, distance: 700, heading: heading, pitch: drivingPitch)
    }

    static let drivingPitch: Double = 58

    var body: some View {
        MapReader { proxy in
            Map(position: $position, interactionModes: .all, selection: mapSelection, scope: scope) {
                ForEach(app.activeFloods) { f in FloodZone(hotspot: f) }

                if crew.phase == .ranking {
                    // Alternatives first so the selected route draws on top.
                    ForEach(crew.recommendations.prefix(3).filter { $0.id != crew.selected?.id }) { rec in
                        if let r = rec.route { RouteLine(coordinates: r.coordinates, active: false, width: 6) }
                    }
                    if let sel = crew.selected, let r = sel.route {
                        RouteLine(coordinates: r.coordinates, active: true, width: 8)
                    }
                }

                // As in Maps, the road already driven drops away behind the puck.
                if crew.phase == .enRoute, let plan = crew.plan {
                    RouteLine(coordinates: plan.remainingCoordinates(from: crew.routeTrim), active: true, width: 11,
                              level: .aboveLabels)
                }

                ForEach(app.hospitals) { h in hospitalContent(h) }

                if crew.phase == .intake || crew.phase == .ranking {
                    Marker("Pickup", systemImage: "staroflife.fill", coordinate: crew.searchOrigin ?? crew.incident)
                        .tint(Theme.critical)
                }

                if crew.phase == .enRoute || crew.phase == .arrived {
                    Annotation("Ambulance", coordinate: crew.ambulance, anchor: .center) {
                        PuckAnnotation(camera: camera)
                    }
                    .annotationTitles(.hidden)
                }
            }
            // Guidance mutes the base map so the route and puck stand out, as in Maps.
            .mapStyle(.standard(elevation: .realistic, emphasis: navigating ? .muted : .automatic,
                                pointsOfInterest: navigating ? .including([.hospital]) : .excludingAll,
                                showsTraffic: true))
            .mapControls {
                MapScaleView()
            }
            .onMapCameraChange(frequency: .continuous) { ctx in
                // While following, the puck reads the heading we set, not this callback,
                // which lands a frame late and made the arrow wobble.
                guard !(follow && navigating) else { return }
                camera.heading = ctx.camera.heading
                camera.pitch = ctx.camera.pitch
            }
            .onTapGesture { pt in
                guard crew.phase == .intake, let c = proxy.convert(pt, from: .local) else { return }
                withAnimation(.bouncy) {
                    crew.setIncident(c, name: String(format: "Dropped pin %.4f, %.4f", c.latitude, c.longitude))
                }
            }
            .onChange(of: crew.traveled) { _, _ in followAmbulance() }
            .onChange(of: follow) { _, on in if on { cameraHeading = crew.heading; lastFrame = .now } }
        }
    }

    /// Every frame while following: lock the camera on the ambulance, without animation,
    /// so the puck stays put in the middle and the map glides beneath it.
    private func followAmbulance() {
        guard follow, navigating else { return }
        // A pan or pinch by the crew stops follow mode, as in Maps.
        if position.positionedByUser { follow = false; return }
        let now = Date.now
        let dt = min(0.1, now.timeIntervalSince(lastFrame))
        lastFrame = now
        let delta = (crew.heading - cameraHeading + 540).truncatingRemainder(dividingBy: 360) - 180
        cameraHeading = (cameraHeading + delta * (1 - exp(-dt / 0.6)) + 360).truncatingRemainder(dividingBy: 360)
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) {
            position = .camera(Self.navigationCamera(crew, heading: cameraHeading))
            camera.heading = cameraHeading
            camera.pitch = Self.drivingPitch
        }
    }

    private var mapSelection: Binding<String?> {
        Binding {
            crew.phase == .ranking ? crew.selected?.id : nil
        } set: { id in
            guard crew.phase == .ranking, let id, crew.recommendations.contains(where: { $0.id == id }) else { return }
            crew.selectedID = id
            showPanel = true
            rankingPath = [id]
        }
    }

    @MapContentBuilder
    private func hospitalContent(_ h: Hospital) -> some MapContent {
        if crew.phase == .ranking, let idx = crew.recommendations.firstIndex(where: { $0.id == h.id }) {
            let rec = crew.recommendations[idx]
            Marker(idx < 3 ? "\(h.shortName) · \(rec.eta.lowMinutes)–\(rec.eta.highMinutes) min" : h.shortName,
                   monogram: Text("\(idx + 1)"), coordinate: h.coordinate)
                .tint(Theme.readinessColor(rec.readinessProbability, confidence: rec.confidence))
                .tag(h.id)
        } else if (crew.phase == .enRoute || crew.phase == .arrived), crew.chosen?.id == h.id {
            Marker(h.shortName, systemImage: "cross.fill", coordinate: h.coordinate)
                .tint(.red)
        } else if crew.phase != .enRoute {
            let style: HospitalMarkerStyle = switch crew.phase {
            case .intake: .idle
            case .ranking: crew.exclusions.contains(where: { $0.id == h.id }) ? .excluded : .background
            case .enRoute, .arrived: .background
            }
            Annotation(h.shortName, coordinate: h.coordinate, anchor: .center) {
                HospitalMarker(style: style)
            }
            .annotationTitles(.hidden)
        }
    }
}

/// The ambulance puck, reading the camera on its own so only it redraws as the map turns.
private struct PuckAnnotation: View {
    let camera: MapCameraState
    @Environment(AppModel.self) private var app

    var body: some View {
        AmbulanceMarker(heading: app.crew.heading, mapHeading: camera.heading, pitch: camera.pitch)
    }
}

// MARK: - Floating controls

/// Top-trailing cluster of map buttons, grouped in one glass capsule like the controls in Maps.
struct MapControlCluster: View {
    var scope: Namespace.ID? = nil
    var showSources: () -> Void

    var body: some View {
        VStack(alignment: .trailing, spacing: NavMetrics.spacing) {
            cluster
            // Compass and 2D/3D sit under the cluster, never on top of it.
            if let scope {
                VStack(spacing: NavMetrics.spacing) {
                    MapPitchToggle(scope: scope)
                    MapCompass(scope: scope)
                }
                .mapControlVisibility(.visible)
                .padding(.trailing, 4)
            }
        }
    }

    private var cluster: some View {
        HStack(spacing: 0) {
            ScenarioMenu()
            Button(action: showSources) {
                Label("Data Sources", systemImage: "info.circle")
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(ClusterButtonStyle())
        .menuStyle(.button)
        .font(.system(size: 17, weight: .medium))
        .foregroundStyle(.primary)
        .padding(.horizontal, 4)
        .glassEffect(.floating.interactive(), in: .capsule)
    }
}

/// Icon button sized to the 44-point minimum hit target, with a soft pressed state.
struct ClusterButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: 48, height: 52)
            .contentShape(.rect)
            .opacity(configuration.isPressed ? 0.5 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

// MARK: - Panel

/// Panel content for the current phase, in its own navigation stack so a hospital's
/// detail can be pushed from the ranked list.
struct CrewSidebar: View {
    @Binding var path: [String]
    var onExit: (() -> Void)?
    var onHide: (() -> Void)?
    @Environment(AppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var crew: CrewSession { app.crew }

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                phaseContent
                    .id(crew.phase)
                    .transition(.blurReplace)
            }
            .animation(.smooth(duration: 0.4), value: crew.phase)
            .containerBackground(sizeClass == .compact ? Color(.systemGroupedBackground) : .clear, for: .navigation)
            // iPhone: triage keeps a large title beside Close; the hospital list uses a small one.
            .toolbarTitleDisplayMode(sizeClass == .compact ? (crew.phase == .intake ? .inlineLarge : .inline) : .large)
            .toolbar {
                if let onExit {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Choose Role", systemImage: sizeClass == .compact ? "xmark" : "chevron.backward", action: onExit)
                    }
                }
                // Hiding lives on the panel itself, not with the map controls.
                if let onHide, sizeClass == .regular {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Hide Panel", systemImage: "sidebar.left", action: onHide)
                    }
                }
            }
            .navigationDestination(for: String.self) { id in
                RecommendationDetail(id: id)
                    .containerBackground(sizeClass == .compact ? Color(.systemGroupedBackground) : .clear, for: .navigation)
            }
        }
        .scrollContentBackground(.hidden)
        .onChange(of: path) { _, p in
            if let id = p.last { crew.selectedID = id }
        }
        .onChange(of: crew.phase) { _, _ in path = [] }
    }

    @ViewBuilder
    private var phaseContent: some View {
        switch crew.phase {
        case .intake: IntakePanel()
        case .ranking: RankingPanel()
        case .enRoute: EnRoutePanel()
        case .arrived: ArrivedPanel()
        }
    }
}

/// Hands the route to Maps for turn-by-turn guidance.
struct AppleMapsButton: View {
    let hospital: Hospital
    var from: CLLocationCoordinate2D? = nil
    var pill = false
    var iconOnly = false

    var body: some View {
        Button {
            let dest = hospital.mapItem
            var items = [dest]
            if let from {
                let src = MKMapItem(location: CLLocation(latitude: from.latitude, longitude: from.longitude), address: nil)
                src.name = "Ambulance"
                items.insert(src, at: 0)
            }
            MKMapItem.openMaps(with: items, launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
        } label: {
            if iconOnly {
                Image(systemName: "arrow.triangle.turn.up.right.diamond.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(.circle)
            } else if pill {
                Label("Open in Maps", systemImage: "arrow.triangle.turn.up.right.diamond").floatingPill()
            } else {
                Label("Open in Maps", systemImage: "arrow.triangle.turn.up.right.diamond")
            }
        }
        .accessibilityLabel("Open in Maps")
    }
}

/// Bottom of the open map: the Start card while choosing a hospital, live conditions otherwise.
/// Its own view so it re-renders as soon as the ranking settles.
private struct MapBottomAccessory: View {
    let compact: Bool
    let candidate: Recommendation?

    private var startCandidate: Recommendation? { candidate }

    var body: some View {
        HStack(alignment: .bottom, spacing: NavMetrics.spacing) {
            Spacer(minLength: 0)
            if let rec = startCandidate {
                StartNavigationCard(rec: rec, compact: compact)
                    .frame(maxWidth: compact ? .infinity : nil)
                    .transition(.asymmetric(insertion: .move(edge: compact ? .bottom : .trailing).combined(with: .opacity),
                                            removal: .opacity))
            } else if !compact {
                ConditionsBar()
                    .transition(.opacity)
            }
        }
        .animation(.spring(duration: 0.45, bounce: 0.15), value: startCandidate?.id)
    }
}
