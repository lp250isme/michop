import SwiftUI

@main
struct MicBridgeApp: App {
    @State private var controller = BridgeController()

    var body: some Scene {
        MenuBarExtra {
            PopoverView(controller: controller)
        } label: {
            Image(systemName: controller.menuBarSymbol)
                .accessibilityLabel(Text("MicBridge：\(controller.roleTitle)"))
        }
        .menuBarExtraStyle(.window)
    }
}
