import ActivityKit
import SwiftUI
import WidgetKit

@main
struct GoldenHourWidgetsBundle: WidgetBundle {
    var body: some Widget {
        PreAlertLiveActivity()
    }
}

private let text = Color(hex: "ECEDEF")
private let text2 = Color(hex: "9BA1AA")
private let ready = Color(hex: "3DBE84")
private let critical = Color(hex: "E5484D")
private let route = Color(hex: "1E7CF2")

/// The inbound-patient Live Activity. While the crew is driving it leads with turn-by-turn
/// guidance (next turn, distance, arrival); otherwise it shows the hospital's view of the case.
struct PreAlertLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PreAlertAttributes.self) { context in
            LockScreenView(context: context)
                .activityBackgroundTint(Color(hex: "111316"))
                .activitySystemActionForegroundColor(text)
        } dynamicIsland: { context in
            let s = context.state
            let tint = Color(hex: context.attributes.conditionTintHex)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    if let symbol = s.maneuverSymbol {
                        VStack(alignment: .leading, spacing: 2) {
                            Image(systemName: symbol)
                                .font(.system(size: 30, weight: .bold))
                                .foregroundStyle(route)
                            Text(s.stepDistance ?? "")
                                .font(.title3.weight(.bold).monospacedDigit())
                                .foregroundStyle(text)
                        }
                        .padding(.leading, 4)
                    } else {
                        Label(context.attributes.conditionTitle, systemImage: context.attributes.conditionSymbol)
                            .font(.caption.weight(.semibold)).foregroundStyle(tint)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(timerInterval: Date.now...max(Date.now, s.arrival), countsDown: true)
                            .font(.title3.weight(.bold).monospacedDigit())
                            .foregroundStyle(ready)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 76, alignment: .trailing)
                        Text(s.arrival, style: .time)
                            .font(.caption).foregroundStyle(text2)
                    }
                    .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    if let instruction = s.instruction {
                        Text(instruction)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(text)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        ProgressBar(progress: s.progress)
                        HStack {
                            Label(context.attributes.hospitalName, systemImage: "cross.fill")
                                .foregroundStyle(text)
                            Spacer()
                            Text(s.statusText).foregroundStyle(s.stage >= 2 ? ready : text2)
                        }
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                if let symbol = s.maneuverSymbol {
                    HStack(spacing: 4) {
                        Image(systemName: symbol).foregroundStyle(route)
                        Text(s.stepDistance ?? "").monospacedDigit().foregroundStyle(text)
                    }
                    .font(.caption.weight(.bold))
                } else {
                    Image(systemName: context.attributes.conditionSymbol).foregroundStyle(tint)
                }
            } compactTrailing: {
                Text("\(s.etaLow) min")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(ready)
            } minimal: {
                Image(systemName: s.maneuverSymbol ?? context.attributes.conditionSymbol)
                    .foregroundStyle(s.maneuverSymbol == nil ? tint : route)
            }
            .keylineTint(tint)
        }
    }
}

private struct ProgressBar: View {
    let progress: Double
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.14))
                Capsule().fill(route).frame(width: max(5, geo.size.width * min(1, max(0, progress))))
            }
        }
        .frame(height: 5)
    }
}

private struct LockScreenView: View {
    let context: ActivityViewContext<PreAlertAttributes>

    private var s: PreAlertAttributes.ContentState { context.state }
    private var tint: Color { Color(hex: context.attributes.conditionTintHex) }

    var body: some View {
        if s.instruction != nil, s.stage >= 0, s.stage < 3 {
            navigation
        } else {
            hospital
        }
    }

    // MARK: Crew: driving

    private var navigation: some View {
        VStack(spacing: 12) {
            HStack(spacing: 14) {
                Image(systemName: s.maneuverSymbol ?? "arrow.up")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 54, height: 54)
                    .background(route, in: .rect(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(s.stepDistance ?? "")
                        .font(.system(size: 26, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(text)
                    Text(s.instruction ?? "")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(text2)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(timerInterval: Date.now...max(Date.now, s.arrival), countsDown: true)
                        .font(.system(size: 26, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(ready)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 96, alignment: .trailing)
                    Text("\(s.remainingKm.map { String(format: "%.1f km · ", $0) } ?? "")\(Text(s.arrival, style: .time))")
                        .font(.caption).foregroundStyle(text2)
                }
            }

            ProgressBar(progress: s.progress)

            HStack(spacing: 8) {
                Image(systemName: context.attributes.conditionSymbol).foregroundStyle(tint)
                Text("\(context.attributes.conditionTitle) → \(context.attributes.hospitalName)")
                    .foregroundStyle(text)
                Spacer(minLength: 8)
                Circle().fill(s.stage >= 2 ? ready : (s.stage >= 0 ? Color.orange : critical)).frame(width: 7, height: 7)
                Text(s.statusText).foregroundStyle(text2)
            }
            .font(.caption.weight(.semibold))
            .lineLimit(1)
        }
        .padding(16)
    }

    // MARK: Hospital: incoming

    private var hospital: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: context.attributes.conditionSymbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(tint, in: .circle)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Incoming · \(context.attributes.hospitalName)")
                        .font(.caption.weight(.medium)).foregroundStyle(text2)
                    Text(context.attributes.conditionTitle).font(.system(size: 17, weight: .semibold)).foregroundStyle(text)
                    Text("\(context.attributes.patientSummary) · \(context.attributes.caseCode)")
                        .font(.caption).foregroundStyle(text2)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    if s.stage >= 0 && s.stage < 3 {
                        Text(timerInterval: Date.now...max(Date.now, s.arrival), countsDown: true)
                            .font(.system(size: 28, weight: .semibold).monospacedDigit())
                            .foregroundStyle(text)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 100, alignment: .trailing)
                        Text("Range \(s.etaLow)–\(s.etaHigh) min").font(.caption2).foregroundStyle(text2)
                    } else {
                        Text(s.stage == 3 ? "Arrived" : "Diverted")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(s.stage == 3 ? ready : critical)
                    }
                }
            }

            ProgressBar(progress: s.progress)

            HStack(spacing: 12) {
                stage("Sent", 0)
                stage("Seen", 1)
                stage("Accepted", 2)
                stage("Arrived", 3)
                Spacer()
                if let hr = s.heartRate { vital("HR", "\(hr)") }
                if let sys = s.systolic { vital("SBP", "\(sys)") }
                if let spo2 = s.spo2 { vital("SpO₂", "\(spo2)") }
            }

            HStack {
                Text(context.attributes.resourceAsk).font(.caption.weight(.medium)).foregroundStyle(text)
                Spacer()
                Text(s.statusText).font(.caption).foregroundStyle(text2)
            }
        }
        .padding(16)
    }

    private func stage(_ title: String, _ stage: Int) -> some View {
        let on = s.stage >= stage
        return HStack(spacing: 4) {
            Circle().fill(on ? ready : Color.white.opacity(0.2)).frame(width: 6, height: 6)
            Text(title).font(.caption2.weight(.medium)).foregroundStyle(on ? text : text2)
        }
    }

    private func vital(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(label).font(.caption2).foregroundStyle(text2)
            Text(value).font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(text)
        }
    }
}
