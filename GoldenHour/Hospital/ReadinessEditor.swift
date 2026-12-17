import SwiftUI

/// The "10-second update": how a hospital with no IT integration becomes a live feed.
/// Every change publishes immediately and re-ranks hospitals for every crew.
struct ReadinessEditor: View {
    let hospital: Hospital
    @Environment(AppModel.self) private var app
    @State private var editingBlood: BloodGroup?

    private var r: Readiness { app.readiness[hospital.id] ?? Readiness() }

    private func edit(_ f: (inout Readiness) -> Void) {
        var copy = r
        f(&copy)
        withAnimation(.snappy(duration: 0.2)) { app.publish(copy, for: hospital.id) }
    }

    private func binding<T>(_ get: @escaping (Readiness) -> T, _ set: @escaping (inout Readiness, T) -> Void) -> Binding<T> {
        Binding(get: { get(r) }, set: { v in edit { set(&$0, v) } })
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                header
                diversion
                erLoad
                beds
                equipment
                specialists
                if hospital.capabilities.contains(.bloodBank) { blood }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .sensoryFeedback(.selection, trigger: r)
    }

    // MARK: Header

    private var header: some View {
        let age = Date.now.timeIntervalSince(r.updatedAt) / 60
        let fresh = age < 30
        return VStack(alignment: .leading, spacing: 14) {
            BoardTitle(title: "Readiness", subtitle: "Updated \(MatchingEngine.ageText(age)) ago · \(hospital.feed.label)") {
                Circle()
                    .fill(fresh ? Theme.ready : Theme.limited)
                    .frame(width: 10, height: 10)
                    .accessibilityLabel(fresh ? "Fresh" : "Stale")
            }
            Button { edit { _ in } } label: {
                Label("Confirm All as Current", systemImage: "checkmark.circle.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .fontWeight(.semibold)
            Text("Changes publish immediately and re-rank hospitals for every crew.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Diversion

    private var diversion: some View {
        let on = r.diverting
        return HStack(spacing: 14) {
            Image(systemName: "arrow.uturn.right")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(on ? .white : Theme.critical)
                .frame(width: 42, height: 42)
                .background(on ? AnyShapeStyle(Theme.critical.gradient) : AnyShapeStyle(Theme.critical.opacity(0.14)), in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text("On Diversion").font(.headline)
                Text(on ? "Crews are going elsewhere" : "Accepting patients")
                    .font(.subheadline)
                    .foregroundStyle(on ? Theme.critical : .secondary)
                    .contentTransition(.interpolate)
            }
            Spacer(minLength: 0)
            Toggle("On Diversion", isOn: binding({ $0.diverting }, { r, v in r.diverting = v; if v { r.erLoad = .saturated } }))
                .labelsHidden()
                .tint(Theme.critical)
        }
        .padding(14)
        .background(on ? Theme.critical.opacity(0.12) : Color(.secondarySystemGroupedBackground),
                    in: .rect(cornerRadius: 22, style: .continuous))
    }

    // MARK: ER load

    private var erLoad: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Emergency Department Load", symbol: "waveform.path.ecg")
            ERLoadGauge(load: binding({ $0.erLoad }, { $0.erLoad = $1 }))
            Text("Higher load adds door-to-treatment minutes to this hospital's score.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Beds

    private var beds: some View {
        let items: [(Capability, WritableKeyPath<Readiness, BedCount>)] = [
            (.icu, \.icu), (.iccu, \.iccu), (.nicu, \.nicu), (.picu, \.picu), (.burnsUnit, \.burns), (.ventilator, \.ventilators),
        ].filter { hospital.capabilities.contains($0.0) }
        let free = items.reduce(0) { $0 + r[keyPath: $1.1].free }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                SectionTitle("Beds and Ventilators", symbol: "bed.double.fill")
                Spacer()
                Text("\(free) free")
                    .font(.subheadline.weight(.medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
            }
            GroupCard {
                ForEach(Array(items.enumerated()), id: \.element.0) { i, item in
                    let (cap, kp) = item
                    let count = r[keyPath: kp]
                    CapacityRow(title: cap.short, symbol: cap.symbol, free: count.free, total: count.total) { d in
                        edit { $0[keyPath: kp].free = min(count.total, max(0, $0[keyPath: kp].free + d)) }
                    }
                    if i < items.count - 1 { Divider().padding(.leading, 56) }
                }
            }
        }
    }

    // MARK: Equipment

    private var equipment: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Theatres and Equipment", symbol: "cross.case.fill")
            GroupCard {
                if hospital.capabilities.contains(.cathLab) {
                    VStack(alignment: .leading, spacing: 12) {
                        RowLabel(title: "Cath Lab", symbol: "heart", color: cathColor,
                                 detail: r.cathLab == .busy ? r.cathLabFreeAt.map { "Free at \($0.formatted(date: .omitted, time: .shortened))" } : r.cathLab.label)
                        Picker("Cath Lab", selection: binding({ $0.cathLab }, { r, v in
                            r.cathLab = v
                            r.cathLabFreeAt = v == .busy ? .now.addingTimeInterval(30 * 60) : nil
                        })) {
                            ForEach(CathLabState.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .padding(.leading, 44)
                    }
                    .padding(.vertical, 12)
                    Divider().padding(.leading, 56)
                }
                if hospital.capabilities.contains(.ct) {
                    HStack {
                        RowLabel(title: "CT Scanner", symbol: "rays", color: r.ctUp ? Theme.ready : Theme.critical,
                                 detail: r.ctUp ? "Working" : "Down")
                        Spacer(minLength: 8)
                        Toggle("CT Scanner", isOn: binding({ $0.ctUp }, { $0.ctUp = $1 }))
                            .labelsHidden()
                            .tint(Theme.ready)
                    }
                    .padding(.vertical, 12)
                }
                if hospital.capabilities.contains(.emergencyOT) {
                    Divider().padding(.leading, 56)
                    CapacityRow(title: "Emergency OT", symbol: "scissors", free: r.otFree, total: 4) { d in
                        edit { $0.otFree = min(4, max(0, $0.otFree + d)) }
                    }
                }
                if hospital.capabilities.contains(.antiVenom) {
                    Divider().padding(.leading, 56)
                    CapacityRow(title: "Anti-Venom", symbol: "cross.vial", free: r.antiVenomVials, total: 0, unit: "vials", step: 5) { d in
                        edit { $0.antiVenomVials = min(500, max(0, $0.antiVenomVials + d)) }
                    }
                }
            }
        }
    }

    private var cathColor: Color {
        switch r.cathLab { case .ready: Theme.ready; case .busy: Theme.limited; case .offline: Theme.critical }
    }

    // MARK: Specialists

    private var specialists: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("On Duty Now", symbol: "stethoscope")
            FlowLayout(spacing: 8) {
                ForEach(Capability.specialists.filter { hospital.capabilities.contains($0) }) { s in
                    let on = r.onDuty.contains(s)
                    Button {
                        edit { if on { $0.onDuty.remove(s) } else { $0.onDuty.insert(s) } }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                .contentTransition(.symbolEffect(.replace))
                            Text(s.short)
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(on ? Theme.ready : .secondary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(on ? Theme.ready.opacity(0.15) : Color(.secondarySystemGroupedBackground), in: .capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(s.title)
                    .accessibilityValue(on ? "On duty" : "Off duty")
                }
            }
        }
    }

    // MARK: Blood

    private var blood: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionTitle("Blood Bank", symbol: "drop.fill")
                Spacer()
                Text("\(r.totalBlood) units").font(.subheadline).foregroundStyle(.secondary)
                    .contentTransition(.numericText())
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(BloodGroup.allCases) { g in
                    let units = r.blood[g] ?? 0
                    Button { editingBlood = g } label: {
                        VStack(spacing: 4) {
                            Image(systemName: "drop.fill")
                                .font(.footnote)
                                .foregroundStyle(units == 0 ? Color.secondary.opacity(0.5) : Theme.critical)
                            Text(g.rawValue).font(.subheadline.weight(.bold)).foregroundStyle(.primary)
                            Text("\(units)")
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(units == 0 ? Theme.critical : .secondary)
                                .contentTransition(.numericText())
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16, style: .continuous))
                        .contentShape(.rect(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(g.rawValue) blood")
                    .accessibilityValue("\(units) units")
                    .popover(item: Binding(get: { editingBlood == g ? g : nil }, set: { editingBlood = $0 })) { group in
                        Stepper(value: binding({ $0.blood[group] ?? 0 }, { $0.blood[group] = $1 }), in: 0...99) {
                            HStack(spacing: 8) {
                                Image(systemName: "drop.fill").foregroundStyle(Theme.critical)
                                Text(group.rawValue).font(.headline)
                                Text("\(r.blood[group] ?? 0) units")
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                    .contentTransition(.numericText())
                            }
                        }
                        .padding(20)
                        .frame(width: 300)
                        .presentationCompactAdaptation(.popover)
                    }
                }
            }
        }
    }
}

// MARK: - Pieces

private struct SectionTitle: View {
    let title: String
    let symbol: String
    init(_ title: String, symbol: String) { self.title = title; self.symbol = symbol }

    var body: some View {
        Label(title, systemImage: symbol)
            .font(.headline)
            .labelStyle(TintedIconLabel(color: .secondary))
    }
}

private struct TintedIconLabel: LabelStyle {
    let color: Color
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.icon.foregroundStyle(color)
            configuration.title
        }
    }
}

/// A rounded card holding rows separated by inset dividers, like a grouped list.
private struct GroupCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .padding(.horizontal, 14)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22, style: .continuous))
    }
}

/// Tinted round symbol, title and a short status line.
private struct RowLabel: View {
    let title: String
    let symbol: String
    let color: Color
    var detail: String?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .symbolVariant(.fill)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 32, height: 32)
                .background(color.opacity(0.15), in: .circle)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.body.weight(.semibold))
                if let detail {
                    Text(detail).font(.footnote).foregroundStyle(color == Theme.ready ? Color.secondary : color)
                        .contentTransition(.interpolate)
                }
            }
        }
    }
}

/// One unit's capacity: symbol and name, a bar of how much is free, and a compact stepper.
/// Green with room to spare, orange at one left, red when full.
private struct CapacityRow: View {
    let title: String
    let symbol: String
    let free: Int
    let total: Int
    var unit: String? = nil
    var step = 1
    let onChange: (Int) -> Void

    private var color: Color {
        if free == 0 { return Theme.critical }
        if free == 1 && unit == nil { return Theme.limited }
        return Theme.ready
    }

    private var status: String {
        if total > 0 {
            if free == 0 { return "Full · \(total) in use" }
            return "\(free) of \(total) free"
        }
        return free == 0 ? "None in stock" : "\(free) \(unit ?? "") in stock"
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .symbolVariant(.fill)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 32, height: 32)
                .background(color.opacity(0.15), in: .circle)
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.body.weight(.semibold)).lineLimit(1)
                if total > 0 {
                    CapacityBar(fraction: Double(free) / Double(total), color: color)
                }
                Text(status)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(free == 0 ? Theme.critical : .secondary)
                    .contentTransition(.numericText())
            }
            Spacer(minLength: 8)
            CompactStepper(value: free, canDecrement: free > 0, canIncrement: total == 0 || free < total,
                           onDecrement: { onChange(-step) }, onIncrement: { onChange(step) })
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(status)
        .accessibilityAdjustableAction { dir in
            switch dir {
            case .increment: onChange(step)
            case .decrement: onChange(-step)
            @unknown default: break
            }
        }
    }
}

private struct CapacityBar: View {
    let fraction: Double
    let color: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(.tertiarySystemFill))
                Capsule().fill(color.gradient)
                    .frame(width: fraction > 0 ? max(6, geo.size.width * min(1, fraction)) : 0)
            }
        }
        .frame(height: 6)
        .animation(.snappy, value: fraction)
    }
}

/// − value + in one capsule, sized for a finger.
private struct CompactStepper: View {
    let value: Int
    let canDecrement: Bool
    let canIncrement: Bool
    let onDecrement: () -> Void
    let onIncrement: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            button("minus", enabled: canDecrement, action: onDecrement)
            Text("\(value)")
                .font(.title3.weight(.bold).monospacedDigit())
                .frame(minWidth: 34)
                .contentTransition(.numericText())
            button("plus", enabled: canIncrement, action: onIncrement)
        }
        .padding(3)
        .background(Color(.tertiarySystemFill), in: .capsule)
    }

    private func button(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .bold))
                .frame(width: 36, height: 36)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .foregroundStyle(enabled ? Color.primary : Color.secondary.opacity(0.35))
        .disabled(!enabled)
        .buttonRepeatBehavior(.enabled)
    }
}

/// Four segments from calm to saturated; tap one to set the level.
struct ERLoadGauge: View {
    @Binding var load: ERLoad

    static func color(_ l: ERLoad) -> Color {
        switch l {
        case .calm: Theme.ready
        case .moderate: Color.yellow
        case .busy: Theme.limited
        case .saturated: Theme.critical
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            ForEach(ERLoad.allCases, id: \.self) { level in
                let filled = level <= load
                Button { load = level } label: {
                    VStack(spacing: 8) {
                        Capsule()
                            .fill(filled ? AnyShapeStyle(Self.color(load).gradient) : AnyShapeStyle(Color(.tertiarySystemFill)))
                            .frame(height: 12)
                        Text(level.label)
                            .font(.caption.weight(level == load ? .bold : .medium))
                            .foregroundStyle(level == load ? Self.color(load) : .secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(level.label)
                .accessibilityAddTraits(level == load ? .isSelected : [])
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20, style: .continuous))
        .animation(.snappy(duration: 0.25), value: load)
    }
}
