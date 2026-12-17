import SwiftUI

@main
struct GoldenHourApp: App {
    @State private var model = AppModel.shared

    var body: some Scene {
        WindowGroup(id: "main") {
            RootView()
                .environment(model)
                .task { await model.start() }
        }

        WindowGroup("ER Board", id: "hospital") {
            HospitalBoardView(isStandaloneWindow: true)
                .environment(model)
                .task { await model.start() }
        }

        WindowGroup("Ambulance", id: "crew") {
            CrewView(isStandaloneWindow: true)
                .environment(model)
                .task { await model.start() }
        }

        WindowGroup("Family", id: "family") {
            FamilyView(isStandaloneWindow: true)
                .environment(model)
                .task { await model.start() }
        }
    }
}

enum Role: String { case crew, hospital, family }

struct RootView: View {
    @State private var role: Role? = {
        #if DEBUG
        if BoardDemoSeed.enabled { return .hospital }
        #endif
        return nil
    }()

    var body: some View {
        // Each screen lays out on its own (geometryGroup) and only cross-fades, so its bars and
        // safe areas are settled from the first frame instead of animating into place.
        ZStack {
            switch role {
            case .none:
                RoleSelectView(role: $role)
                    .geometryGroup()
                    .transition(.opacity)
            case .crew:
                CrewView(onExit: { withAnimation(.smooth(duration: 0.4)) { role = nil } })
                    .geometryGroup()
                    .transition(.opacity)
            case .hospital:
                HospitalBoardView(onExit: { withAnimation(.smooth(duration: 0.4)) { role = nil } })
                    .geometryGroup()
                    .transition(.opacity)
            case .family:
                FamilyView(onExit: { withAnimation(.smooth(duration: 0.4)) { role = nil } })
                    .geometryGroup()
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.smooth(duration: 0.4), value: role)
    }
}
