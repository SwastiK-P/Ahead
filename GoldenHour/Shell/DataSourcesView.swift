import Charts
import SwiftUI

/// Transparency screen: exactly what is live, what is real but static, and what is simulated.
struct DataSourcesView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var tab = 0

    var body: some View {
        NavigationStack {
            Form {
                if tab == 0 { sources } else { HowItWorksView() }
            }
            .navigationTitle(tab == 0 ? "Data Sources" : "How Matching Works")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("View", selection: $tab) {
                        Text("Data Sources").tag(0)
                        Text("Method").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 260)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private var sources: some View {
        Section {
            SourceRow(kind: .live, title: "Routes and travel time",
                      source: "Apple Maps directions, traffic-aware where Apple has data.",
                      value: "\(app.routing.callCount) requests" + (app.routing.lastCall.map { ", last \($0.formatted(.relative(presentation: .named)))" } ?? ""))
            SourceRow(kind: .live, title: "Street view of each hospital",
                      source: "Apple Maps Look Around.", value: "On demand")
            SourceRow(kind: .live, title: "Hospital name, phone and pin",
                      source: "Apple Maps search, cross-checked at launch.",
                      value: "\(app.live.verifiedCount) of \(app.hospitals.count) matched" + (app.live.verifying ? ", checking" : ""))
            SourceRow(kind: .live, title: "Rainfall at flood hotspots",
                      source: "Open-Meteo forecast, 15-minute precipitation at 16 points.",
                      value: app.live.cityRainMMh.map { String(format: "%.1f mm/h", $0) } ?? (app.live.weatherError ?? "Loading"))
            SourceRow(kind: .live, title: "Tide height, Mumbai harbour",
                      source: "Open-Meteo Marine sea level plus a 2.51 m chart-datum offset.",
                      value: app.live.tideNow.map { String(format: "%.2f m now", $0.height) } ?? (app.live.tideError ?? "Loading"))
            if !app.live.tideSeries.isEmpty { tideChart }
        } header: {
            Text("Live")
        }

        Section("Real, Bundled with the App") {
            SourceRow(kind: .real, title: "39 hospitals",
                      source: "Names and locations from OpenStreetMap (Dec 2026). Four are approximate and refined by Apple Maps.",
                      value: "Mumbai, Thane, Navi Mumbai")
            SourceRow(kind: .real, title: "What each hospital offers",
                      source: "Public hospital information. Verify before operational use.", value: "19 capability types")
            SourceRow(kind: .real, title: "Chronic flood hotspots",
                      source: "BMC-reported waterlogging spots. Coordinates are approximate.",
                      value: "\(MumbaiData.floodHotspots.count) spots")
        }

        Section {
            SourceRow(kind: .simulated, title: "Beds, cath lab, specialists, blood, anti-venom",
                      source: "Realistic day and night patterns. Edits on the ER Board are real inputs.",
                      value: "Every 12 s")
            SourceRow(kind: .modelled, title: "Peak-hour traffic and ETA range",
                      source: "Hour-of-day model on top of Apple's ETA. Needs calibration with real trips.",
                      value: "Hour \(app.currentHour), index \(String(format: "%.2f", MumbaiData.congestionByHour[app.currentHour]))")
            SourceRow(kind: .simulated, title: "Ambulance movement",
                      source: "Follows the real Apple Maps route, sped up \(Int(app.simulationSpeed))×.", value: "Demo")
            SourceRow(kind: .simulated, title: "Patient vitals",
                      source: "Typical values for the condition, with drift. The crew can edit them.", value: "Demo")
            SourceRow(kind: .simulated, title: "Monsoon mode",
                      source: "Forces flood hotspots on, whatever the live rain.", value: app.monsoonSimulation ? "On" : "Off")
        } header: {
            Text("Simulated or Modelled")
        } footer: {
            Text("No public, real-time source of ICU beds, on-duty specialists or blood stock exists for Mumbai. The ER Board is designed to become that feed.")
        }

        Section("Not Available as Open Data") {
            SourceRow(kind: .unavailable, title: "BMC real-time bed dashboard",
                      source: "Announced in 2026; no public API found. An adapter is ready.", value: "—")
            SourceRow(kind: .unavailable, title: "IMD district warnings",
                      source: "No open API. Live rainfall thresholds are used instead.", value: "—")
            SourceRow(kind: .unavailable, title: "Traffic Police closures",
                      source: "No public feed. Dispatch could mark closures manually.", value: "—")
        }
    }

    private var tideChart: some View {
        Chart {
            ForEach(app.live.tideSeries) { p in
                LineMark(x: .value("Time", p.time), y: .value("Height", p.height))
                    .foregroundStyle(Theme.flood)
                    .interpolationMethod(.monotone)
            }
            RuleMark(y: .value("Flood risk", 4.5))
                .foregroundStyle(Theme.critical)
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                .annotation(position: .top, alignment: .trailing) {
                    Text("Flood-risk tide, 4.5 m").font(.caption).foregroundStyle(Theme.critical)
                }
            RuleMark(x: .value("Now", Date.now))
                .foregroundStyle(.secondary)
        }
        .chartYScale(domain: 0...6)
        .chartYAxisLabel("m")
        .frame(height: 160)
        .padding(.vertical, 8)
        .accessibilityLabel("Tide forecast")
    }
}

private struct SourceRow: View {
    let kind: DataKind
    let title: String
    let source: String
    let value: String

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                Text(source).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            VStack(alignment: .trailing, spacing: 4) {
                DataBadge(kind: kind)
                Text(value)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            }
            .frame(maxWidth: 200, alignment: .trailing)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

/// The algorithm, explained in five steps.
struct HowItWorksView: View {
    var body: some View {
        Section {
            Text("Instead of asking which hospital is closest, Ahead asks where the patient will be treated soonest.")
                .font(.title3.weight(.medium))
                .padding(.vertical, 6)
        }
        Section("Method") {
            step(1, "Filter by need",
                 "Each emergency needs specific resources. A heart attack needs a cath lab, an interventional cardiologist and an ICCU bed. Hospitals without them are set aside and listed with the reason.")
            step(2, "Check readiness, and how old the report is",
                 "Confidence in a report decays with age, e^(−age/τ). Stale or missing data falls back to what is typical for the hour and is marked unverified.")
            step(3, "Route for Mumbai",
                 "Apple Maps provides routes and alternatives. A Mumbai layer adds peak-hour traffic, live rain, high tide and flooded hotspots, and avoids them where possible.")
            step(4, "Score in minutes",
                 "Drive time (p75), plus door-to-treatment time, plus (1 − P(ready)) × re-transfer penalty. Lowest wins, so every result can be explained.")
            step(5, "Explain, then keep watching",
                 "Each hospital gets plain-language reasons. During transport the destination is re-checked; if it diverts or loses capacity the crew gets a suggestion, never an automatic switch.")
        }
    }

    private func step(_ n: Int, _ title: String, _ text: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(text).foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        } icon: {
            Image(systemName: "\(n).circle.fill")
                .foregroundStyle(Color.accentColor)
                .imageScale(.large)
        }
    }
}
