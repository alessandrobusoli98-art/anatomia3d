import Foundation
import AnatomyUI

#if os(macOS)
// Modalità di verifica dell'interfaccia: costruisce la finestra reale, la
// lascia impaginare e ne salva un'immagine. Serve a controllare impaginazione,
// troncamenti e contenuti fuori dai bordi a diverse dimensioni di finestra.
if CommandLine.arguments.contains("--ui-snapshot") {
    UISnapshot.runFromCommandLine()
} else {
    Anatomy3DProApp.main()
}
#else
Anatomy3DProApp.main()
#endif
