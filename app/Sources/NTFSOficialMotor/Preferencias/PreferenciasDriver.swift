import Foundation

/// Driver preferences, in the plist that `ntfsoficial.util` reads. Without the file the defaults apply.
public struct PreferenciasDriver: Equatable, Sendable {
    public var disableDriver = 0
    public var enableRawDevices = 1
    public var enableCaching = 1
    public var enableNormalization = 1
    /// 1 (default, like Tuxera): if the disk was left dirty, replays the Windows journal (ntfsrecover) and mounts
    /// read-write. It is no longer the NTFS-3G `recover` option, which only zeroed the journal and lost transactions.
    public var enableAutomaticRecovery = 1
    /// 1 (default, like Tuxera): names with : * ? " < > | stored as SFM characters (sfmconv). 0: refuses.
    public var enableSFMConversions = 1
    /// 2 = everything (Mac tags and metadata), 1 = only the essentials, 0 = none.
    public var xattrMode = 2

    public init() {}

    /// Reads the plist (key name -> integer). Missing values or of the wrong type fall back to the default.
    public static func ler(caminho: String = CaminhosDriver.preferencias) -> PreferenciasDriver {
        var p = PreferenciasDriver()
        guard let dic = NSDictionary(contentsOfFile: caminho) as? [String: Any] else { return p }
        func inteiro(_ chave: String, _ padrao: Int) -> Int {
            (dic[chave] as? NSNumber)?.intValue ?? padrao
        }
        p.disableDriver = inteiro("DisableDriver", p.disableDriver)
        p.enableRawDevices = inteiro("EnableRawDevices", p.enableRawDevices)
        p.enableCaching = inteiro("EnableCaching", p.enableCaching)
        p.enableNormalization = inteiro("EnableNormalization", p.enableNormalization)
        p.enableAutomaticRecovery = inteiro("EnableAutomaticRecovery", p.enableAutomaticRecovery)
        p.enableSFMConversions = inteiro("EnableSFMConversions", p.enableSFMConversions)
        p.xattrMode = inteiro("XattrMode", p.xattrMode)
        return p
    }

    var pares: [(String, Int)] {
        [("DisableDriver", disableDriver), ("EnableRawDevices", enableRawDevices),
         ("EnableCaching", enableCaching), ("EnableNormalization", enableNormalization),
         ("EnableAutomaticRecovery", enableAutomaticRecovery), ("EnableSFMConversions", enableSFMConversions),
         ("XattrMode", xattrMode)]
    }

    /// A single command (a single password): `defaults write <plist> <Chave> -int <v> && …`.
    public func comandoGravar(caminho: String = CaminhosDriver.preferencias) -> String {
        pares.map { chave, valor in
            Administrador.montarComando(["/usr/bin/defaults", "write", caminho, chave, "-int", String(valor)])
        }.joined(separator: " && ")
    }

    @MainActor
    public func gravar(caminho: String = CaminhosDriver.preferencias) throws {
        _ = try Administrador.executar(comandoGravar(caminho: caminho))
    }
}
