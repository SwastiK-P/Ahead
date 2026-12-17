import SwiftUI

/// Scenario controls for demonstrations: time of day, monsoon, network and playback speed.
struct ScenarioMenu: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        Menu {
            Section("Live Conditions") {
                Label(app.clockText, systemImage: "clock")
                Label(app.live.cityRainMMh.map { String(format: "Rain %.1f mm/h", $0) } ?? "Rain unavailable", systemImage: "cloud.rain")
                Label(app.live.tideNow.map { String(format: "Tide %.1f m", $0.height) } ?? "Tide unavailable", systemImage: "water.waves")
            }
            Section("Scenario Clock") {
                Picker("Hour", selection: Binding(get: { app.hourOverride ?? -1 }, set: { app.hourOverride = $0 < 0 ? nil : $0 })) {
                    Text("Live Time (IST)").tag(-1)
                    ForEach([2, 8, 10, 14, 18, 19, 21, 23], id: \.self) { h in
                        Text(String(format: "%02d:00", h)).tag(h)
                    }
                }
            }
            Section("Conditions") {
                Toggle(isOn: $app.monsoonSimulation) { Label("Monsoon Simulation", systemImage: "cloud.heavyrain") }
                Toggle(isOn: Binding(get: { !app.networkOnline }, set: { app.networkOnline = !$0 })) {
                    Label("Simulate Tunnel (Offline)", systemImage: "wifi.slash")
                }
            }
            Section("Playback Speed") {
                Picker("Speed", selection: $app.simulationSpeed) {
                    Text("Real Time").tag(1.0)
                    Text("4×").tag(4.0)
                    Text("8×").tag(8.0)
                    Text("20×").tag(20.0)
                }
            }
        } label: {
            Label("Scenario", systemImage: "slider.horizontal.3")
        }
    }
}

/// Trailing toolbar items shared by the crew and ER workspaces.
struct WorkspaceToolbar: ToolbarContent {
    var companionWindow: String?
    var companionTitle: String
    var openWindow: OpenWindowAction
    var showSources: () -> Void

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            if let companionWindow {
                Button(companionTitle, systemImage: "rectangle.split.2x1") { openWindow(id: companionWindow) }
            }
            ScenarioMenu()
            Button("Data Sources", systemImage: "info.circle", action: showSources)
        }
    }
}
