import MapKit
import SwiftUI

/// Triage: where, what and who. Large tappable glass tiles instead of a form, so the crew
/// can triage at a glance with one hand in a moving ambulance.
struct IntakePanel: View {
    @Environment(AppModel.self) private var app
    @Environment(VoiceTriage.self) private var voice
    /// On iPad the voice card floats over the map; the panel keeps only the Find button.
    @Environment(\.voiceCardFloats) private var voiceCardFloats
    /// iPhone gets its own layout (`PhoneIntake`), not the iPad panel squeezed down.
    @Environment(\.horizontalSizeClass) private var sizeClass

    private let margin: CGFloat = 16
    private let gap: CGFloat = 10

    var body: some View {
        if sizeClass == .compact {
            PhoneIntake(listen: listen)
        } else {
            regularBody
        }
    }

    private var regularBody: some View {
        let crew = app.crew
        return ScrollView {
            GlassEffectContainer(spacing: gap) {
                VStack(alignment: .leading, spacing: 26) {
                    VStack(spacing: gap) {
                        VoiceTriageButton(voice: voice) { listen() }
                        PickupCard()
                    }
                    emergencySection
                    patientSection
                }
                .padding(.horizontal, margin)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
        }
        .scrollIndicators(.hidden)
        .navigationTitle(crew.caseCode == "GH-0000" ? "New Case" : crew.caseCode)
        .navigationSubtitle(crew.unit)
        .safeAreaBar(edge: .bottom) {
            ZStack(alignment: .bottom) {
                if voice.isActive && !voiceCardFloats {
                    VoiceTriageCard(voice: voice, onFinish: {
                        Task { await voice.finish(applyingTo: app.crew) }
                    }, onRetry: listen)
                    .padding(.horizontal, margin)
                    .padding(.bottom, 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                } else {
                    findButton
                        .transition(.opacity)
                }
            }
            .animation(.spring(duration: 0.5, bounce: 0.15), value: voice.isActive)
        }
        .onDisappear { voice.cancel() }
    }

    private func listen() {
        Task { await voice.start(autoFinishing: app.crew) }
    }

    // MARK: Emergency

    private var emergencySection: some View {
        let crew = app.crew
        return VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Emergency", trailing: crew.condition?.subtitle)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: gap), count: 3), spacing: gap) {
                ForEach(EmergencyCondition.allCases) { c in
                    ConditionTile(condition: c, selected: crew.condition == c) {
                        withAnimation(.snappy(duration: 0.3)) { crew.choose(c) }
                    }
                }
            }
            .sensoryFeedback(.selection, trigger: crew.condition)
        }
    }

    // MARK: Patient

    private var patientSection: some View {
        @Bindable var crew = app.crew
        return VStack(alignment: .leading, spacing: 14) {
            SectionHeader("Patient")

            VStack(alignment: .leading, spacing: 14) {
                GlassSegmented(title: "Age", selection: $crew.modifiers.age, options: AgeBand.allCases) { a in
                    (a.title, a.symbol)
                }
                GlassSegmented(title: "Sex", selection: $crew.modifiers.sex, options: Sex.allCases) { s in
                    (s.title, s.symbol)
                }
            }
            .padding(14)
            .panelSurface(.rect(cornerRadius: 24, style: .continuous))

            HStack(spacing: gap) {
                FlagTile("Unresponsive", symbol: "zzz", tint: .purple,
                         isOn: Binding(get: { !crew.modifiers.conscious }, set: { crew.modifiers.conscious = !$0 }))
                FlagTile("Severe Bleeding", symbol: "drop.fill", tint: .red, isOn: $crew.modifiers.severeBleeding)
                FlagTile("Govt. Care", symbol: "building.columns.fill", tint: .blue, isOn: $crew.modifiers.preferGovernment)
            }
            .sensoryFeedback(.selection, trigger: crew.modifiers)

            // One extra flag that only matters for the chosen emergency.
            if crew.condition == .trauma {
                FlagRow("Head Injury", symbol: "brain", tint: .orange, isOn: $crew.modifiers.headInjury)
                    .transition(.blurReplace)
            } else if crew.condition == .obstetric {
                FlagRow("Preterm", symbol: "calendar.badge.exclamationmark", tint: .pink, isOn: $crew.modifiers.preterm)
                    .transition(.blurReplace)
            }

            Label("No name, phone number or address is collected.", systemImage: "lock.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
        }
        .animation(.snappy, value: crew.condition)
    }

    // MARK: Action

    private var findButton: some View {
        let crew = app.crew
        return Button {
            Task { await crew.findHospitals() }
        } label: {
            Text(crew.condition == nil ? "Choose an Emergency" : "Find Ready Hospitals")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .contentTransition(.interpolate)
        }
        .buttonStyle(.glassProminent)
        .tint(.accentColor)
        .controlSize(.large)
        .disabled(crew.condition == nil || crew.isSearching)
        .animation(.smooth, value: crew.condition)
        .padding(.horizontal, margin)
        .padding(.bottom, 8)
    }
}

// MARK: - Pieces

struct SectionHeader: View {
    let title: String
    var trailing: String?
    init(_ title: String, trailing: String? = nil) { self.title = title; self.trailing = trailing }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.title3.weight(.semibold))
            Spacer(minLength: 8)
            if let trailing {
                Text(trailing)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .transition(.blurReplace)
                    .id(trailing)
            }
        }
        .padding(.horizontal, 4)
    }
}

/// Where the ambulance is picking up: a large glass card that opens a location menu.
private struct PickupCard: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let crew = app.crew
        Menu {
            ForEach(MumbaiData.incidentPresets) { p in
                Button(p.name) { withAnimation(.snappy) { crew.setIncident(p.coordinate, name: p.name) } }
            }
        } label: {
            HStack(spacing: 14) {
                CircleIcon(symbol: "mappin", color: .red, size: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Pickup").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    Text(crew.incidentName)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .contentTransition(.interpolate)
                    Text("Or tap the map to drop a pin")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(14)
            .contentShape(.rect(cornerRadius: 26))
        }
        .buttonStyle(.plain)
        .panelSurface(.rect(cornerRadius: 26, style: .continuous), interactive: true)
    }
}

/// One emergency type: a coloured symbol and a short name. Selected tiles fill with the
/// condition's colour.
private struct ConditionTile: View {
    let condition: EmergencyCondition
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: condition.symbol)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(selected ? .white : condition.tint)
                    .symbolEffect(.bounce, value: selected)
                    .frame(height: 30)
                Text(condition.shortTitle)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(selected ? .white : .primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 86)
            .contentShape(.rect(cornerRadius: 22))
        }
        .buttonStyle(.plain)
        .panelSurface(.rect(cornerRadius: 22, style: .continuous), tint: selected ? condition.tint : nil, interactive: true)
        .accessibilityLabel(condition.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A segmented control with a caption above it: a recessed track and a raised thumb that
/// slides between options, each with a symbol and a short name.
private struct GlassSegmented<Option: Hashable & Identifiable>: View {
    let title: String
    @Binding var selection: Option
    let options: [Option]
    let label: (Option) -> (String, String)
    @Namespace private var thumb

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.caption2.weight(.semibold))
                .tracking(0.6)
                .foregroundStyle(.secondary)
                .padding(.leading, 6)
            HStack(spacing: 0) {
                ForEach(options) { option in
                    let on = option == selection
                    let (text, symbol) = label(option)
                    Button {
                        withAnimation(.spring(duration: 0.35, bounce: 0.18)) { selection = option }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: symbol)
                                .font(.subheadline.weight(.semibold))
                                .symbolEffect(.bounce, value: on)
                            Text(text)
                                .font(.subheadline.weight(on ? .semibold : .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .foregroundStyle(on ? Color.primary : Color.secondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background {
                            if on {
                                Capsule()
                                    .fill(Color(.systemBackground))
                                    .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
                                    .matchedGeometryEffect(id: "thumb", in: thumb)
                            }
                        }
                        .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(text)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(4)
            .background(.fill.tertiary, in: .capsule)
            .sensoryFeedback(.selection, trigger: selection)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

private extension AgeBand {
    var symbol: String {
        switch self {
        case .child: "figure.child"
        case .adult: "figure.stand"
        case .elderly: "figure.walk"
        }
    }
}

private extension Sex {
    var symbol: String {
        switch self {
        case .male: "figure.stand"
        case .female: "figure.stand.dress"
        case .unknown: "questionmark"
        }
    }
}

/// An on/off clinical flag as a tile: symbol over a short name, filled with its colour when on.
private struct FlagTile: View {
    let title: String
    let symbol: String
    let tint: Color
    @Binding var isOn: Bool

    init(_ title: String, symbol: String, tint: Color, isOn: Binding<Bool>) {
        self.title = title; self.symbol = symbol; self.tint = tint; _isOn = isOn
    }

    var body: some View {
        Button {
            withAnimation(.snappy) { isOn.toggle() }
        } label: {
            VStack(spacing: 8) {
                ZStack {
                    Circle().fill(isOn ? AnyShapeStyle(.white.opacity(0.25)) : AnyShapeStyle(tint.opacity(0.15)))
                    Image(systemName: symbol)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(isOn ? .white : tint)
                        .symbolEffect(.bounce, value: isOn)
                }
                .frame(width: 38, height: 38)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isOn ? Color.white : Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity)
            .frame(height: 92)
            .overlay(alignment: .topTrailing) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(isOn ? Color.white : Color.secondary.opacity(0.5))
                    .padding(10)
                    .contentTransition(.symbolEffect(.replace))
            }
            .contentShape(.rect(cornerRadius: 22))
        }
        .buttonStyle(.plain)
        .panelSurface(.rect(cornerRadius: 22, style: .continuous), tint: isOn ? tint : nil, interactive: true)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? [.isSelected, .isToggle] : .isToggle)
    }
}

/// A condition-specific flag, shown full width under the main three.
private struct FlagRow: View {
    let title: String
    let symbol: String
    let tint: Color
    @Binding var isOn: Bool

    init(_ title: String, symbol: String, tint: Color, isOn: Binding<Bool>) {
        self.title = title; self.symbol = symbol; self.tint = tint; _isOn = isOn
    }

    var body: some View {
        Toggle(isOn: $isOn.animation(.snappy)) {
            Label {
                Text(title).font(.subheadline.weight(.semibold))
            } icon: {
                Image(systemName: symbol).foregroundStyle(tint)
            }
        }
        .tint(tint)
        .padding(.horizontal, 16)
        .frame(height: 54)
        .panelSurface(.rect(cornerRadius: 22, style: .continuous))
    }
}


// MARK: - iPhone

/// Triage on iPhone: a full screen of its own on a plain grouped background, one layer deep.
/// Where (a live map of the pickup), what (the emergency grid), who (one card of switches),
/// and a bottom bar that offers voice until an emergency is picked, then Find.
private struct PhoneIntake: View {
    let listen: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(VoiceTriage.self) private var voice

    private let margin: CGFloat = 16
    private let gap: CGFloat = 10

    var body: some View {
        let crew = app.crew
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                PhonePickup()
                emergency
                patient
            }
            .padding(.horizontal, margin)
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(Color(.systemGroupedBackground))
        .navigationTitle(crew.caseCode == "GH-0000" ? "New Case" : crew.caseCode)
        .navigationSubtitle(crew.unit)
        .safeAreaBar(edge: .bottom) { bottomBar }
        .onDisappear { voice.cancel() }
    }

    // MARK: Emergency

    private var emergency: some View {
        let crew = app.crew
        return VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Emergency", trailing: crew.condition?.subtitle)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: gap), count: 3), spacing: gap) {
                ForEach(EmergencyCondition.allCases) { c in
                    ConditionTile(condition: c, selected: crew.condition == c) {
                        withAnimation(.snappy(duration: 0.3)) { crew.choose(c) }
                    }
                }
            }
            .sensoryFeedback(.selection, trigger: crew.condition)
        }
    }

    // MARK: Patient

    private var patient: some View {
        @Bindable var crew = app.crew
        return VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Patient")
            VStack(spacing: 16) {
                GlassSegmented(title: "Age", selection: $crew.modifiers.age, options: AgeBand.allCases) { ($0.title, $0.symbol) }
                GlassSegmented(title: "Sex", selection: $crew.modifiers.sex, options: Sex.allCases) { ($0.title, $0.symbol) }
            }
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22, style: .continuous))

            VStack(spacing: 0) {
                SwitchRow("Unresponsive", symbol: "zzz", tint: .purple,
                          isOn: Binding(get: { !crew.modifiers.conscious }, set: { crew.modifiers.conscious = !$0 }))
                Divider().padding(.leading, 58)
                SwitchRow("Severe Bleeding", symbol: "drop.fill", tint: .red, isOn: $crew.modifiers.severeBleeding)
                Divider().padding(.leading, 58)
                SwitchRow("Government Hospital", symbol: "building.columns.fill", tint: .blue, isOn: $crew.modifiers.preferGovernment)
                if crew.condition == .trauma {
                    Divider().padding(.leading, 58)
                    SwitchRow("Head Injury", symbol: "brain", tint: .orange, isOn: $crew.modifiers.headInjury)
                        .transition(.opacity)
                } else if crew.condition == .obstetric {
                    Divider().padding(.leading, 58)
                    SwitchRow("Preterm", symbol: "calendar.badge.exclamationmark", tint: .pink, isOn: $crew.modifiers.preterm)
                        .transition(.opacity)
                }
            }
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22, style: .continuous))
            .sensoryFeedback(.selection, trigger: crew.modifiers)

            Label("No name, phone number or address is collected.", systemImage: "lock.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
        }
        .animation(.snappy, value: crew.condition)
    }

    // MARK: Bottom bar

    private var bottomBar: some View {
        let crew = app.crew
        return ZStack(alignment: .bottom) {
            if voice.isActive {
                VoiceTriageCard(voice: voice, onFinish: {
                    Task { await voice.finish(applyingTo: app.crew) }
                }, onRetry: listen)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if crew.condition == nil {
                // Nothing picked yet: the fastest way in is to say what happened.
                Button(action: listen) {
                    Label("Describe the Case", systemImage: "waveform")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.extraLarge)
                .transition(.opacity)
            } else {
                HStack(spacing: 10) {
                    Button(action: listen) {
                        Image(systemName: "waveform")
                            .font(.headline)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .controlSize(.extraLarge)
                    .accessibilityLabel("Describe the Case")

                    Button {
                        Task { await crew.findHospitals() }
                    } label: {
                        Text("Find Ready Hospitals")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.extraLarge)
                    .disabled(crew.isSearching)
                }
                .transition(.opacity)
            }
        }
        .padding(.horizontal, margin)
        .padding(.bottom, 8)
        .animation(.spring(duration: 0.45, bounce: 0.15), value: voice.isActive)
        .animation(.smooth(duration: 0.3), value: crew.condition == nil)
    }
}

/// The pickup as a small live map with the place under it, and a menu to change it.
private struct PhonePickup: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let crew = app.crew
        VStack(spacing: 0) {
            Map(position: .constant(.camera(MapCamera(centerCoordinate: crew.incident, distance: 2200, heading: 0, pitch: 0))),
                interactionModes: []) {
                Marker("Pickup", systemImage: "staroflife.fill", coordinate: crew.incident)
                    .tint(Theme.critical)
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll, showsTraffic: true))
            .mapControlVisibility(.hidden)
            .frame(height: 132)
            .allowsHitTesting(false)
            .accessibilityHidden(true)

            Menu {
                ForEach(MumbaiData.incidentPresets) { p in
                    Button(p.name) { withAnimation(.snappy) { crew.setIncident(p.coordinate, name: p.name) } }
                }
            } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Pickup")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        Text(crew.incidentName)
                            .font(.headline)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .contentTransition(.interpolate)
                    }
                    Spacer(minLength: 8)
                    Text("Change")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.blue)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Pickup, \(crew.incidentName)")
            .accessibilityHint("Changes the pickup location")
        }
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(.rect(cornerRadius: 22, style: .continuous))
    }
}

/// A clinical flag as a Settings-style row: tinted icon square, name, switch.
private struct SwitchRow: View {
    let title: String
    let symbol: String
    let tint: Color
    @Binding var isOn: Bool

    init(_ title: String, symbol: String, tint: Color, isOn: Binding<Bool>) {
        self.title = title; self.symbol = symbol; self.tint = tint; _isOn = isOn
    }

    var body: some View {
        Toggle(isOn: $isOn.animation(.snappy)) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(tint, in: .rect(cornerRadius: 8, style: .continuous))
                Text(title).font(.body)
            }
        }
        .tint(.green)
        .padding(.horizontal, 14)
        .frame(minHeight: 52)
    }
}
