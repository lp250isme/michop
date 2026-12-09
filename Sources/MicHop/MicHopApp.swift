import SwiftUI

@main
struct MicHopApp: App {
    @State private var controller = BridgeController()

    var body: some Scene {
        MenuBarExtra {
            PopoverView(controller: controller)
        } label: {
            Image(systemName: controller.menuBarSymbol)
                .accessibilityLabel(Text("MicHop：\(controller.peerVersionWarning ?? controller.roleTitle)"))
        }
        .menuBarExtraStyle(.window)
    }
}
