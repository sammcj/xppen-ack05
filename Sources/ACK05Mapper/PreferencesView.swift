import SwiftUI
import ACK05Core

struct PreferencesView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        TabView {
            MappingTab()
                .tabItem { Label("Mapping", systemImage: "keyboard") }

            AppOverridesTab()
                .tabItem { Label("App Overrides", systemImage: "app.badge") }

            AdvancedTab()
                .tabItem { Label("Advanced", systemImage: "gear") }
        }
        .frame(minWidth: 760, minHeight: 560)
        .environmentObject(state)
        .onAppear { state.setWindowVisible(true) }
        .onDisappear { state.setWindowVisible(false) }
    }
}
