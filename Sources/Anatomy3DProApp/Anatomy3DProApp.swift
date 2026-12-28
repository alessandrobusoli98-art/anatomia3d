import SwiftUI
import AnatomyUI
import AnatomyCore

struct Anatomy3DProApp: App {
    init() {
        AppPaths.ensureDirectories()
    }

    var body: some Scene {
        #if os(macOS)
        Window("Anatomy 3D Pro", id: "main") {
            ContentView()
        }
        .windowToolbarStyle(.unified)
        .commands {
            AnatomyCommands()
        }
        #else
        WindowGroup {
            ContentView()
        }
        #endif
    }
}
