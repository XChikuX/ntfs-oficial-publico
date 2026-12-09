import Foundation

/// Adjustable app values, in one place.
enum Config {
    /// From the Info.plist that scripts/montar-app.sh writes with VERSAO from scripts/config.sh; under `swift run` there is none.
    static let versao = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
    /// Reason recorded with macOS when automatic termination is turned off (menu bar app).
    static let motivoSemEncerramento = "NTFS Oficial stays in the menu bar"
    static let identificador = "com.danielmanske.ntfsoficial.app"
    /// Brand name: not translated.
    static let nomeApp = "NTFS Oficial"

    // Resources in Contents/Resources (copied by scripts/montar-app.sh); they do not exist under `swift run`
    static let recursoBarra = "BarraTemplate"
    static let recursoSimbolo = "simbolo-colorido"
    /// Generic external disk icon from the system (for an unmounted disk); if missing, it uses the volume one.
    static let caminhoIconeDiscoExterno = "/System/Library/Extensions/IOStorageFamily.kext/Contents/Resources/External.icns"
    static let ladoIconeBarra: CGFloat = 18

    // Disk Manager window
    static let idJanelaDiscos = "discos"
    static let larguraJanela: CGFloat = 1000
    static let alturaJanela: CGFloat = 700
    static let larguraLista: CGFloat = 250
    static let tamanhoSimboloLateral: CGFloat = 34
    static let tamanhoIconeVolume: CGFloat = 64

    // Settings window
    static let larguraAjustes: CGFloat = 900
    static let alturaAjustes: CGFloat = 700
    static let larguraLateralAjustes: CGFloat = 230
    static let tamanhoIconeAjustes: CGFloat = 96
    /// Part of the identifier SwiftUI gives the Settings window ("com_apple_SwiftUI_Settings_window").
    static let idJanelaAjustesSistema = "Settings"

    // Cards (Manager and Settings)
    static let raioCartao: CGFloat = 12

    // List refresh (free space changes without telling DiskArbitration)
    static let intervaloAtualizacao: TimeInterval = 15
    /// Wait after opening the app before checking for conflicting drivers.
    static let atrasoAvisoConflitos: TimeInterval = 1.0
    /// How much of the tools' output appears in the alert.
    static let maxCaracteresDetalhe = 4000

    // UserDefaults

    // Menu icons (SF Symbols)
    // (used when the identity image is not in the bundle)
    static let iconeNormal = "externaldrive"
    static let iconeAviso = "externaldrive.badge.exclamationmark"

    // Command-line diagnostics
    static let argumentoListar = "--listar"
    static let esperaListarSegundos: TimeInterval = 1.5
}
