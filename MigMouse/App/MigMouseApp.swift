import SwiftUI

@main
struct MigMouseApp: App {
    @StateObject private var menuModel = MenuBarModel(runtime: AppRuntime())

    var body: some Scene {
        MenuBarExtra("MigMouse", systemImage: menuModel.state.enabled ? "computermouse.fill" : "computermouse") {
            MenuBarContent(model: menuModel)
        }
        .menuBarExtraStyle(.menu)

        Settings {
            SettingsView(runtime: menuModel.runtime)
        }
        .defaultSize(width: 620, height: 600)
    }
}
