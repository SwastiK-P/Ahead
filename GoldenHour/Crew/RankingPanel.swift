import MapKit
import SwiftUI

/// Ranked hospitals for the case. The best match gets a hero card; the alternatives sit in one
/// grouped list, like search results in Maps. Tapping selects (the map and Start card follow);
/// the info button opens the full breakdown.
struct RankingPanel: View {
    @Environment(AppModel.self) private var app
    /// iPhone: Start lives at the bottom of the sheet instead of floating over the map.
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var crew: CrewSession { app.crew }

    var body: some View {
        ScrollView {
            GlassEffectContainer(spacing: 10) {
                VStack(alignment: .leading, spacing: 20) {
                    if crew.isSearching && crew.recommendations.isEmpty {
                        SearchingCard(count: app.hospitals.count)
                            .transition(.blurReplace)
                    } else {
                        if let headline = crew.headline {
                            Label {
                                Text(headline).fixedSize(horizontal: false, vertical: true)
                            } icon: {
                                Image(systemName: "sparkles").foregroundStyle(Color.accentColor)
                            }
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)
                        }

                        if let best = crew.recommendations.first {
                            BestMatchCard(rec: best, selected: best.id == crew.selected?.id)
                        }

                        if crew.recommendations.count > 1 {
                            VStack(alignment: .leading, spacing: 10) {
                                SectionHeader("Alternatives")
                                VStack(spacing: 2) {
                                    ForEach(Array(crew.recommendations.enumerated().dropFirst()), id: \.element.id) { idx, rec in
                                        AlternativeRow(rec: rec, rank: idx + 1, selected: rec.id == crew.selected?.id)
                                    }
                                }
                                .padding(6)
                                .panelSurface(.rect(cornerRadius: 26, style: .continuous))
                            }
                        }

                        if !crew.exclusions.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                SectionHeader("Closer, but Not Ready")
                                VStack(spacing: 0) {
                                    ForEach(Array(crew.exclusions.enumerated()), id: \.element.id) { i, ex in
                                        ExclusionRow(exclusion: ex)
                                        if i < crew.exclusions.count - 1 { Divider().padding(.leading, 56) }
                                    }
                                }
                                .padding(.vertical, 4)
                                .panelSurface(.rect(cornerRadius: 26, style: .continuous))
                            }
                        }

                        Text("\(crew.routedCount) routes from Apple Maps. Readiness is simulated for this demo.")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 4)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
        }
        .scrollIndicators(.hidden)
        // iPhone: an opaque grouped background with white cards, one layer deep.
        .background(sizeClass == .compact ? Color(.systemGroupedBackground) : .clear)
        .safeAreaBar(edge: .bottom) {
            if sizeClass == .compact, !crew.isSearching, let rec = crew.selected {
                StartNavigationCard(rec: rec, compact: true)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.smooth(duration: 0.35), value: crew.recommendations.map(\.id))
        .animation(.smooth(duration: 0.35), value: crew.isSearching)
        .animation(.snappy(duration: 0.3), value: crew.selected?.id)
        .sensoryFeedback(.selection, trigger: crew.selected?.id)
        .navigationTitle(crew.condition?.title ?? "Hospitals")
        .navigationSubtitle("\(crew.incidentName) · \(crew.modifiers.age.title) \(crew.modifiers.sex.title)")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Edit Triage", systemImage: "slider.horizontal.3") {
                    withAnimation(.smooth) { crew.phase = .intake }
                }
            }
        }
    }
}

// MARK: - Pieces

/// Readiness as a ring with the percentage inside, like an Activity ring.
struct ReadinessRing: View {
    let rec: Recommendation
    var size: CGFloat = 44
    var lineWidth: CGFloat = 5

    private var color: Color { Theme.readinessColor(rec.readinessProbability, confidence: rec.confidence) }

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.18), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: rec.isUnverified ? 0.001 : rec.readinessProbability)
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text(rec.isUnverified ? "?" : "\(Int(rec.readinessProbability * 100))")
                .font(.system(size: size * 0.32, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(color)
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel(rec.isUnverified ? "Readiness unverified" : "\(Int(rec.readinessProbability * 100)) percent likely ready")
    }
}

/// The top-ranked hospital, large.
private struct BestMatchCard: View {
    let rec: Recommendation
    let selected: Bool
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 14) {
                ReadinessRing(rec: rec, size: 58, lineWidth: 6)
                VStack(alignment: .leading, spacing: 2) {
                    Text("BEST MATCH")
                        .font(.caption2.weight(.bold))
                        .tracking(0.8)
                        .foregroundStyle(Color.accentColor)
                    Text(rec.hospital.shortName)
                        .font(.title3.weight(.bold))
                        .lineLimit(1)
                    Text("\(rec.hospital.area) · \(rec.hospital.ownership.rawValue)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                InfoLink(id: rec.id)
            }

            HStack(spacing: 0) {
                stat("\(rec.eta.lowMinutes)–\(rec.eta.highMinutes)", "min drive")
                Divider().frame(height: 30)
                stat("~\(Int(rec.timeToTreatment.rounded()))", "min to treat")
                Divider().frame(height: 30)
                stat(String(format: "%.1f", rec.eta.distance / 1000), "km")
            }
        }
        .padding(16)
        .background {
            if selected {
                RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Color.accentColor.opacity(0.12))
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(Color.accentColor.opacity(selected ? 0.9 : 0), lineWidth: 2)
        }
        .contentShape(.rect(cornerRadius: 26))
        .onTapGesture { app.crew.selectedID = rec.id }
        .panelSurface(.rect(cornerRadius: 26, style: .continuous), interactive: true)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
    }

    private func stat(_ value: String, _ caption: String) -> some View {
        VStack(spacing: 1) {
            Text(value)
                .font(.system(.title3, design: .rounded, weight: .bold).monospacedDigit())
                .contentTransition(.numericText())
            Text(caption).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

/// One alternative in the grouped list.
private struct AlternativeRow: View {
    let rec: Recommendation
    let rank: Int
    let selected: Bool
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(spacing: 12) {
            ReadinessRing(rec: rec, size: 40, lineWidth: 4)
            VStack(alignment: .leading, spacing: 1) {
                Text(rec.hospital.shortName).font(.headline).lineLimit(1)
                Text("\(rec.hospital.area) · \(String(format: "%.1f km", rec.eta.distance / 1000))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 0) {
                Text("\(rec.eta.lowMinutes)–\(rec.eta.highMinutes)")
                    .font(.system(.headline, design: .rounded, weight: .bold).monospacedDigit())
                Text("min").font(.caption2).foregroundStyle(.secondary)
            }
            InfoLink(id: rec.id)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .background {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(selected ? Color.accentColor.opacity(0.16) : .clear)
        }
        .contentShape(.rect(cornerRadius: 20))
        .onTapGesture { app.crew.selectedID = rec.id }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Rank \(rank), \(rec.hospital.shortName)")
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
    }
}

/// Opens the hospital's full breakdown.
private struct InfoLink: View {
    let id: String
    var body: some View {
        NavigationLink(value: id) {
            Image(systemName: "info.circle")
                .font(.title3)
                .foregroundStyle(Color.accentColor)
                .frame(width: 36, height: 36)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Details")
    }
}

/// Animated checklist shown while hospitals are screened and routed.
private struct SearchingCard: View {
    let count: Int
    @State private var step = 0

    private let steps: [(String, String)] = [
        ("line.3.horizontal.decrease.circle.fill", "Filtering by capability"),
        ("gauge.with.needle.fill", "Scoring readiness and report age"),
        ("map.fill", "Routing with Apple Maps and the flood layer"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                ProgressView().controlSize(.large)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Finding ready hospitals").font(.headline)
                    Text("Checking \(count) hospitals").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(steps.enumerated()), id: \.offset) { i, s in
                    HStack(spacing: 12) {
                        Image(systemName: i < step ? "checkmark.circle.fill" : s.0)
                            .font(.title3)
                            .foregroundStyle(i < step ? Theme.ready : (i == step ? Color.accentColor : Color.secondary))
                            .symbolEffect(.pulse, isActive: i == step)
                            .contentTransition(.symbolEffect(.replace))
                            .frame(width: 28)
                        Text(s.1)
                            .font(.subheadline.weight(i == step ? .semibold : .regular))
                            .foregroundStyle(i <= step ? .primary : .secondary)
                    }
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panelSurface(.rect(cornerRadius: 26, style: .continuous))
        .task {
            while step < steps.count - 1 {
                try? await Task.sleep(for: .milliseconds(700))
                withAnimation(.snappy) { step += 1 }
            }
        }
    }
}

private struct ExclusionRow: View {
    let exclusion: Exclusion

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: exclusion.symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.critical)
                .frame(width: 32, height: 32)
                .background(Theme.critical.opacity(0.14), in: .circle)
            VStack(alignment: .leading, spacing: 1) {
                Text(exclusion.hospital.shortName).font(.subheadline.weight(.semibold))
                Text(exclusion.reason).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 8)
            Text(String(format: "%.1f km", exclusion.straightLineKm))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Start

/// Floating card over the map for the selected hospital: what it is, how long, and Start.
/// Sits on the trailing side on iPad, above the sheet on iPhone.
struct StartNavigationCard: View {
    let rec: Recommendation
    var compact = false
    @Environment(AppModel.self) private var app
    @State private var starting = false

    private var color: Color { Theme.readinessColor(rec.readinessProbability, confidence: rec.confidence) }
    private var rank: Int { (app.crew.recommendations.firstIndex { $0.id == rec.id } ?? 0) + 1 }

    var body: some View {
        Group {
            if compact {
                // Sits in the iPhone sheet's bottom bar: no card of its own, the sheet is the surface.
                compactBody
            } else {
                regularBody
                    .glassEffect(.regular, in: .rect(cornerRadius: 30, style: .continuous))
            }
        }
        .animation(.smooth(duration: 0.35), value: rec.id)
    }

    private var regularBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            LookAroundCard(hospital: rec.hospital, height: 128)
                .clipShape(.rect(cornerRadius: 20, style: .continuous))

            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(rank == 1 ? "Best match" : "Option \(rank)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                    Text(rec.hospital.shortName)
                        .font(.title3.weight(.bold))
                        .lineLimit(1)
                        .contentTransition(.interpolate)
                    Text("\(rec.eta.lowMinutes)–\(rec.eta.highMinutes) min · \(String(format: "%.1f km", rec.eta.distance / 1000))")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                ReadinessRing(rec: rec, size: 46, lineWidth: 5)
            }
            .padding(.horizontal, 4)

            startButton
        }
        .padding(14)
        .frame(width: 320)
    }

    /// iPhone: one large button that says where it goes and how long it takes.
    private var compactBody: some View {
        Button {
            start()
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Start")
                        .font(.headline)
                    Text("\(rec.hospital.shortName) · \(rec.eta.lowMinutes)–\(rec.eta.highMinutes) min")
                        .font(.subheadline.monospacedDigit())
                        .opacity(0.85)
                        .lineLimit(1)
                        .contentTransition(.interpolate)
                }
                Spacer(minLength: 8)
                if starting {
                    ProgressView().tint(.white)
                } else {
                    Image(systemName: "arrow.forward")
                        .font(.headline)
                }
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.glassProminent)
        .tint(.accentColor)
        .controlSize(.large)
        .accessibilityLabel("Start navigation to \(rec.hospital.shortName)")
        .accessibilityHint("Starts navigation and sends a pre-alert to the emergency department")
    }

    private func start() {
        guard !starting else { return }
        starting = true
        let crew = app.crew
        Task { @MainActor in await crew.go(to: rec) }
    }

    private var startButton: some View {
        Button {
            start()
        } label: {
            ZStack {
                Text("Start").opacity(starting ? 0 : 1)
                if starting { ProgressView().tint(.white) }
            }
            .font(.headline)
            .frame(maxWidth: .infinity)
            .frame(height: compact ? 38 : 44)
        }
        .buttonStyle(.glassProminent)
        .tint(.accentColor)
        .accessibilityLabel("Start navigation to \(rec.hospital.shortName)")
        .accessibilityHint("Starts navigation and sends a pre-alert to the emergency department")
    }
}

// MARK: - Detail

/// Everything about one candidate hospital: why it ranks where it does, and the Go action.
struct RecommendationDetail: View {
    let id: String
    @Environment(AppModel.self) private var app
    @State private var hasLookAround = true

    var body: some View {
        if let rec = app.crew.recommendations.first(where: { $0.id == id }) {
            content(rec)
        } else {
            ContentUnavailableView("Hospital Unavailable", systemImage: "cross.case",
                                   description: Text("The ranking changed. Go back to see the current list."))
        }
    }

    private func content(_ rec: Recommendation) -> some View {
        let color = Theme.readinessColor(rec.readinessProbability, confidence: rec.confidence)
        return List {
            Group {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(rec.hospital.name).font(.title3.weight(.semibold))
                        Text("\(rec.hospital.area) · \(rec.hospital.ownership.rawValue)")
                            .font(.subheadline).foregroundStyle(.secondary)
                        StatusLabel(text: rec.isUnverified ? "Unverified, call ahead" : "\(Int(rec.readinessProbability * 100))% likely ready",
                                    color: color)
                            .font(.subheadline)
                            .padding(.top, 2)
                    }
                    .padding(.vertical, 4)
                    LabeledContent("Drive", value: "\(rec.eta.lowMinutes)–\(rec.eta.highMinutes) min")
                    LabeledContent("Treatment Starts In", value: "about \(Int(rec.timeToTreatment.rounded())) min")
                    LabeledContent("Last Report", value: MatchingEngine.ageText(rec.reportAgeMinutes) + " ago")
                }
                .monospacedDigit()

                Section {
                    ScoreChart(rec: rec).padding(.vertical, 6)
                } header: {
                    Text("Score")
                } footer: {
                    Text("Drive time, plus door-to-treatment time, plus the cost of arriving to find no bed. Lowest total wins.")
                }

                Section("Why") {
                    ForEach(rec.reasons) { r in
                        Label {
                            Text(r.text)
                        } icon: {
                            Image(systemName: r.symbol).foregroundStyle(Theme.color(r.kind))
                        }
                    }
                }

                Section("Readiness") {
                    ForEach(rec.checks) { c in
                        Label {
                            Text(c.detail)
                        } icon: {
                            Image(systemName: Theme.symbol(c.status)).foregroundStyle(Theme.color(c.status))
                        }
                    }
                }

                Section {
                    if hasLookAround {
                        LookAroundCard(hospital: rec.hospital, height: 180) { hasLookAround = $0 }
                            .listRowInsets(EdgeInsets())
                    }
                } header: {
                    if hasLookAround { Text("Entrance") }
                } footer: {
                    Text(rec.eta.source == .appleMaps
                         ? "Apple Maps route\(rec.route.map { " via \($0.name)" } ?? ""), \(String(format: "%.1f km", rec.eta.distance / 1000))."
                         : "Estimated route. Apple Maps was unavailable.")
                }
            }
            .listRowBackground(GlassRowBackground())
        }
        .navigationTitle(rec.hospital.shortName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                AppleMapsButton(hospital: rec.hospital, from: app.crew.searchOrigin)
            }
        }
        .onAppear { app.crew.selectedID = rec.id }
    }
}

/// Apple Maps Look Around preview of the hospital's surroundings.
/// Where Apple has no street imagery it takes no space at all, and tells its parent through
/// `onAvailability` so a heading or card around it can go too.
struct LookAroundCard: View {
    let hospital: Hospital
    var height: CGFloat = 160
    var onAvailability: ((Bool) -> Void)? = nil
    @State private var scene: MKLookAroundScene?
    @State private var loaded = false

    var body: some View {
        Group {
            if let scene {
                LookAroundPreview(initialScene: scene, allowsNavigation: true, showsRoadLabels: true,
                                  pointsOfInterest: .including([.hospital]), badgePosition: .bottomTrailing)
                    .frame(height: height)
                    .frame(maxWidth: .infinity)
            } else if !loaded {
                ProgressView()
                    .frame(height: height)
                    .frame(maxWidth: .infinity)
            }
        }
        .task(id: hospital.id) {
            loaded = false
            scene = try? await MKLookAroundSceneRequest(coordinate: hospital.coordinate).scene
            loaded = true
            onAvailability?(scene != nil)
        }
    }
}
