import Foundation
import NTFSOficialMotor

/// Texts derived from a `Disco` (sizes, reason, status line).
enum Formatacao {
    static func bytes(_ n: UInt64?) -> String {
        guard let n else { return "—" }
        return ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: .decimal)
    }

    static func livreDeTotal(_ d: Disco) -> String? {
        guard d.livre != nil, d.tamanhoTotal != nil else { return nil }
        return Texto.t(.menuLivres, bytes(d.livre), bytes(d.tamanhoTotal))
    }

    static func motivo(_ m: MotivoSoLeitura?) -> String? {
        switch m {
        case .hibernado: return Texto.t(.motivoHibernado)
        case .cacheWindows: return Texto.t(.motivoCacheWindows)
        case .sujo: return Texto.t(.motivoSujo)
        case .outroDriver: return Texto.t(.motivoOutroDriver)
        case nil: return nil
        }
    }

    /// What to do to get write access (the same texts as Verify); nil when there is nothing to explain.
    static func explicacao(_ m: MotivoSoLeitura?) -> String? {
        switch m {
        case .hibernado: return Texto.t(.verHibernado)
        case .cacheWindows: return Texto.t(.verCacheWindows)
        case .sujo: return Texto.t(.verSujo)
        case .outroDriver, nil: return nil
        }
    }

    /// "read-only — Windows hibernated" or just "read-only".
    static func soLeituraComMotivo(_ d: Disco) -> String {
        if let m = motivo(d.motivoSoLeitura) { return Texto.t(.menuSoLeitura, m) }
        return Texto.t(.listaSoLeitura)
    }

    static func estadoCurto(_ d: Disco) -> String {
        if !d.montado { return Texto.t(.listaNaoMontado) }
        return d.soLeitura ? Texto.t(.listaSoLeitura) : Texto.t(.listaGravacao)
    }

    /// Sidebar subtitle: "NTFS · 960 GB", plus the state when it is not in normal read-write.
    static func subtituloLista(_ d: Disco) -> String {
        var partes = ["NTFS", bytes(d.tamanhoTotal)]
        if !d.montado { partes.append(Texto.t(.listaNaoMontado)) }
        else if d.soLeitura { partes.append(Texto.t(.listaSoLeitura)) }
        return partes.joined(separator: " · ")
    }

    /// File system name as it appears in the details.
    static func sistema(_ d: Disco) -> String {
        d.usaNTFSOficial ? Texto.t(.sistemaOficial) : d.tipoDeSistema == "ntfs" ? Texto.t(.sistemaApple) : "NTFS"
    }

    /// Percentage used (0–100) or nil if it cannot be computed.
    static func porcentagemUsada(_ d: Disco) -> Double? {
        guard let usado = d.usado, let total = d.tamanhoTotal, total > 0 else { return nil }
        return min(1, Double(usado) / Double(total))
    }

    static func problema(_ p: ProblemaNome) -> String {
        switch p {
        case .vazio: return Texto.t(.problemaVazio)
        case .muitoLongo(let max): return Texto.t(.problemaLongo, max)
        case .caractereInvalido(let c): return Texto.t(.problemaCaractere, String(c))
        case .precisaMaiusculaASCII: return Texto.t(.problemaMaiuscula)
        }
    }

    static func nome(_ o: OutroDriver) -> String {
        switch o {
        case .tuxera: return Texto.t(.drvTuxera)
        case .paragon: return Texto.t(.drvParagon)
        case .ntfs3gMacFUSE: return Texto.t(.drvMacFuse)
        }
    }
}
