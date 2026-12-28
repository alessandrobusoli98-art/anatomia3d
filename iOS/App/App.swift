import SwiftUI
import AnatomyUI
import AnatomyCore

/// Anatomy 3D Pro per iPhone e iPad.
/// L'interfaccia e il motore sono gli stessi del Mac: cambia solo il
/// contenitore e il modo di ricevere l'input.
@main
struct Anatomy3DProiOSApp: App {
    init() {
        AppPaths.ensureDirectories()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
