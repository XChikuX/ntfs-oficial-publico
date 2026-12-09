import AppKit

/// Native alerts (NSAlert): they serve both the window and the menu, which has no window of its own.
@MainActor
enum Alertas {
    /// Informational alert, with an optional details area (tool output).
    static func informar(titulo: String, texto: String, detalhes: String? = nil, aviso: Bool = false) {
        let alerta = NSAlert()
        alerta.messageText = titulo
        alerta.informativeText = texto
        alerta.alertStyle = aviso ? .warning : .informational
        alerta.addButton(withTitle: Texto.t(.ok))
        if let detalhes, !detalhes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let visor = NSTextView(frame: NSRect(x: 0, y: 0, width: 440, height: 150))
            visor.isEditable = false
            visor.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
            visor.string = String(detalhes.suffix(Config.maxCaracteresDetalhe))
            let rolagem = NSScrollView(frame: visor.frame)
            rolagem.documentView = visor
            rolagem.hasVerticalScroller = true
            rolagem.borderType = .bezelBorder
            alerta.accessoryView = rolagem
        }
        trazerParaFrente()
        alerta.runModal()
    }

    /// Question with a confirmation button (optionally red). true = confirmed.
    static func confirmar(titulo: String, texto: String, botao: String, destrutivo: Bool) -> Bool {
        let alerta = NSAlert()
        alerta.messageText = titulo
        alerta.informativeText = texto
        alerta.alertStyle = .warning
        let b = alerta.addButton(withTitle: botao)
        b.hasDestructiveAction = destrutivo
        alerta.addButton(withTitle: Texto.t(.cancelar))
        trazerParaFrente()
        return alerta.runModal() == .alertFirstButtonReturn
    }

    /// After the macOS password prompt the app stayed hidden (seen on 17/10/2026: `visible = false` 1 s after the
    /// password), and the alert appeared hidden. Shows the app again before any alert.
    private static func trazerParaFrente() {
        NSApp.unhide(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
