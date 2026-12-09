import SwiftUI
import NTFSOficialMotor

/// No Dock icon (Info.plist also has LSUIElement).
final class DelegadoDoApp: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        // A menu bar app must not take part in macOS automatic termination: in the background the system hid it
        // (log: "WouldBeTerminatedByTAL=1", visible = false, windows and alerts vanished) and could quit it,
        // taking the menu bar icon with it. Seen on 17/10/2026.
        ProcessInfo.processInfo.disableAutomaticTermination(Config.motivoSemEncerramento)
        ProcessInfo.processInfo.disableSuddenTermination()
    }
}

struct NTFSOficialApp: App {
    @NSApplicationDelegateAdaptor(DelegadoDoApp.self) private var delegado
    @StateObject private var estado = EstadoApp()

    var body: some Scene {
        MenuBarExtra {
            MenuView(estado: estado)
        } label: {
            IconeBarra(aviso: estado.algumSoLeituraComMotivo)
        }
        .menuBarExtraStyle(.menu)

        Window(Texto.t(.janelaTitulo), id: Config.idJanelaDiscos) {
            DiscosView(estado: estado)
        }
        .windowResizability(.contentSize)

        Settings {
            PreferenciasView(estado: estado)
        }
    }
}

/// Entry: `--listar` prints the NTFS disks in the terminal and exits; with no argument it opens the app.
@main
enum Entrada {
    static func main() {
        if CommandLine.arguments.contains(Config.argumentoListar) {
            MainActor.assumeIsolated { Listagem.executar() }
        } else {
            NTFSOficialApp.main()
        }
    }
}
