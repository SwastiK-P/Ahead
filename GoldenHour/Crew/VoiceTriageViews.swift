import SwiftUI

/// Entry point at the top of triage: describe the case out loud instead of tapping.
struct VoiceTriageButton: View {
    let voice: VoiceTriage
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: "waveform")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .symbolEffect(.variableColor.iterative, isActive: voice.isActive)
                    .frame(width: 42, height: 42)
                    .background(.fill.tertiary, in: .circle)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Describe the Case")
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text("Say what happened and the fields fill in")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .padding(.trailing, 6)
            .contentShape(.rect(cornerRadius: 26))
        }
        .buttonStyle(.plain)
        .panelSurface(.rect(cornerRadius: 26, style: .continuous), interactive: true)
        .disabled(voice.isActive)
        .accessibilityHint("Listens, then fills in the emergency and patient details")
    }
}

/// The voice session, shown at the bottom of the triage panel in place of the Find button.
struct VoiceTriageCard: View {
    let voice: VoiceTriage
    let onFinish: () -> Void
    let onRetry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            switch voice.phase {
            case .preparing, .listening:
                VoiceWaveform(level: voice.level, mode: voice.phase == .listening ? .listening : .idle)
                    .frame(height: 44)
                    .frame(maxWidth: .infinity)
                transcript
                HStack(spacing: 10) {
                    Button("Cancel") { withAnimation(.smooth) { voice.cancel() } }
                        .buttonStyle(.glass)
                    Button {
                        onFinish()
                    } label: {
                        Text("Done").font(.headline).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(voice.phase != .listening)
                }
                .controlSize(.large)
            case .thinking:
                VoiceWaveform(level: 0, mode: .thinking)
                    .frame(height: 44)
                    .frame(maxWidth: .infinity)
                transcript
            case .done:
                FlowLayout(spacing: 6) {
                    ForEach(Array(voice.filled.enumerated()), id: \.offset) { i, item in
                        Label(item, systemImage: "checkmark")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Color.accentColor.opacity(0.14), in: .capsule)
                            .transition(.scale(scale: 0.8).combined(with: .opacity)
                                .animation(.spring(duration: 0.4, bounce: 0.3).delay(Double(i) * 0.06)))
                    }
                }
                Button {
                    withAnimation(.smooth) { voice.dismiss() }
                } label: {
                    Text("Looks Right").font(.headline).frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
            case .failed(let message):
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Button("Close") { withAnimation(.smooth) { voice.dismiss() } }
                        .buttonStyle(.glass)
                    Button {
                        onRetry()
                    } label: {
                        Text("Try Again").font(.headline).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                }
                .controlSize(.large)
            case .idle:
                EmptyView()
            }
        }
        .padding(18)
        .glassEffect(.regular, in: .rect(cornerRadius: 30, style: .continuous))
        .animation(.spring(duration: 0.45, bounce: 0.15), value: voice.phase)
        .animation(.smooth(duration: 0.25), value: voice.transcript)
    }

    private var header: some View {
        HStack(spacing: 10) {
            switch voice.phase {
            case .preparing:
                ProgressView().controlSize(.small)
                Text("Getting ready").font(.headline)
            case .listening:
                Circle().fill(.red).frame(width: 9, height: 9)
                    .phaseAnimator([1.0, 0.35]) { dot, o in dot.opacity(o) } animation: { _ in .easeInOut(duration: 0.8) }
                Text("Listening").font(.headline)
            case .thinking:
                ProgressView().controlSize(.small)
                Text("Filling in the case").font(.headline)
            case .done:
                Image(systemName: "checkmark.circle.fill").font(.headline).foregroundStyle(Theme.ready)
                Text("Filled In").font(.headline)
            case .failed:
                Image(systemName: "exclamationmark.circle.fill").font(.headline).foregroundStyle(Theme.limited)
                Text("Couldn't Fill In").font(.headline)
            case .idle:
                EmptyView()
            }
            Spacer(minLength: 0)
        }
        .contentTransition(.interpolate)
    }

    @ViewBuilder
    private var transcript: some View {
        if voice.transcript.isEmpty {
            Text(voice.phase == .listening ? "Try “Chest pain, 55-year-old man, unresponsive, at Ghatkopar.”" : " ")
                .font(.subheadline)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Text("\(Text(voice.finalized).foregroundStyle(.primary))\(Text(voice.volatile).foregroundStyle(.secondary))")
                .font(.title3.weight(.medium))
                .lineLimit(4)
                .truncationMode(.head)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A row of rounded bars that fills whatever width it gets. Listening: they follow the voice,
/// tallest in the middle. Thinking: a slow wave travels across while the model reads.
struct VoiceWaveform: View {
    enum Mode { case idle, listening, thinking }
    let level: Double
    let mode: Mode
    var barWidth: CGFloat = 4
    var gap: CGFloat = 3
    var color: Color = .accentColor

    var body: some View {
        TimelineView(.animation) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            Canvas { g, size in
                let count = max(8, Int((size.width + gap) / (barWidth + gap)))
                let used = CGFloat(count) * barWidth + CGFloat(count - 1) * gap
                var x = (size.width - used) / 2
                for i in 0..<count {
                    let u = Double(i) / Double(count - 1)
                    let envelope = sin(.pi * u)
                    let h = min(size.height, height(i: i, x: u, envelope: envelope, t: t, max: size.height))
                    let rect = CGRect(x: x, y: (size.height - h) / 2, width: barWidth, height: h)
                    g.fill(Capsule().path(in: rect), with: .color(color.opacity(0.35 + 0.65 * envelope)))
                    x += barWidth + gap
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func height(i: Int, x: Double, envelope: Double, t: Double, max: CGFloat) -> CGFloat {
        let floor = barWidth
        switch mode {
        case .idle:
            return floor + 3 * envelope * (sin(t * 2 + Double(i) * 0.4) + 1) / 2
        case .listening:
            let wobble = (sin(t * 7 + Double(i) * 0.7) + sin(t * 4.3 - Double(i) * 0.33) + 2) / 4
            return floor + envelope * (max - floor) * min(1, 0.12 + level * (0.35 + 0.65 * wobble))
        case .thinking:
            let wave = (sin(t * 4 - x * 9) + 1) / 2
            return floor + (max - floor) * 0.4 * envelope * wave
        }
    }
}

// MARK: - Floating card (iPad)

/// The voice session floating over the map on iPad. Plain and calm: what's happening,
/// the words as they're heard, a quiet level meter, and the two actions.
struct VoiceTriageFloatingCard: View {
    let voice: VoiceTriage
    let onFinish: () -> Void
    let onRetry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                indicator
                Text(statusTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .contentTransition(.interpolate)
                Spacer(minLength: 12)
                actions
            }

            content
                .frame(maxWidth: .infinity, alignment: .leading)

            if voice.phase == .listening || voice.phase == .preparing || voice.phase == .thinking {
                VoiceWaveform(level: voice.level,
                              mode: voice.phase == .listening ? .listening : voice.phase == .thinking ? .thinking : .idle,
                              barWidth: 3, gap: 3, color: .primary)
                    .frame(height: 28)
                    .opacity(0.55)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 20)
        .glassEffect(.regular, in: .rect(cornerRadius: 32, style: .continuous))
        .sensoryFeedback(.success, trigger: voice.phase == .done)
        .animation(.spring(duration: 0.4, bounce: 0.1), value: voice.phase)
        .animation(.smooth(duration: 0.2), value: voice.transcript)
    }

    @ViewBuilder
    private var indicator: some View {
        switch voice.phase {
        case .listening:
            Circle().fill(.red).frame(width: 8, height: 8)
                .phaseAnimator([1.0, 0.3]) { dot, o in dot.opacity(o) } animation: { _ in .easeInOut(duration: 0.9) }
        case .preparing, .thinking:
            ProgressView().controlSize(.mini)
        case .done:
            Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(Theme.ready)
        case .failed:
            Image(systemName: "exclamationmark").font(.caption.weight(.bold)).foregroundStyle(Theme.limited)
        case .idle:
            EmptyView()
        }
    }

    @ViewBuilder
    private var content: some View {
        switch voice.phase {
        case .done:
            FlowLayout(spacing: 8) {
                ForEach(Array(voice.filled.enumerated()), id: \.offset) { i, item in
                    Text(item)
                        .font(.body.weight(.medium))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.fill.secondary, in: .capsule)
                        .transition(.scale(scale: 0.9).combined(with: .opacity)
                            .animation(.spring(duration: 0.35, bounce: 0.2).delay(Double(i) * 0.05)))
                }
            }
        case .failed(let message):
            Text(message)
                .font(.title3)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        default:
            if voice.transcript.isEmpty {
                Text(voice.phase == .listening ? "Condition, age, sex and where the patient is." : " ")
                    .font(.title2.weight(.medium))
                    .foregroundStyle(.tertiary)
            } else {
                Text("\(Text(voice.finalized).foregroundStyle(.primary))\(Text(voice.volatile).foregroundStyle(.secondary))")
                    .font(.title2.weight(.medium))
                    .lineLimit(3)
                    .truncationMode(.head)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var actions: some View {
        HStack(spacing: 8) {
            switch voice.phase {
            case .done:
                Button("Edit") { withAnimation(.smooth) { voice.dismiss() } }
                    .buttonStyle(.glass)
                Button("Looks Right") { withAnimation(.smooth) { voice.dismiss() } }
                    .buttonStyle(.glassProminent)
            case .failed:
                Button("Close") { withAnimation(.smooth) { voice.dismiss() } }
                    .buttonStyle(.glass)
                Button("Try Again", action: onRetry)
                    .buttonStyle(.glassProminent)
            case .thinking:
                EmptyView()
            default:
                Button("Cancel") { withAnimation(.smooth) { voice.cancel() } }
                    .buttonStyle(.glass)
                Button("Done", action: onFinish)
                    .buttonStyle(.glassProminent)
                    .disabled(voice.phase != .listening)
            }
        }
        .controlSize(.regular)
        .fontWeight(.semibold)
    }

    private var statusTitle: String {
        switch voice.phase {
        case .preparing: "Starting"
        case .listening: "Listening"
        case .thinking: "Filling in the case"
        case .done: "Filled in"
        case .failed: "Couldn't fill in"
        case .idle: ""
        }
    }
}

extension EnvironmentValues {
    /// True when the voice card floats over the map rather than sitting in the panel.
    @Entry var voiceCardFloats = false
}
