import Foundation

public enum EstadoVolume: Equatable, Sendable {
    case limpo
    case hibernado
    /// Probe 14 without hiberfil.sys: $LogFile version 2.0, metadata in the Windows cache (Fast Startup or
    /// disk pulled from Windows 8+). ntfsrecover refuses without -k (which loses data), so it stays read-only.
    case cacheWindows
    case sujo
    case erro(codigo: Int)
}

/// Interpretation of the output of `ntfs-3g.probe` and of the verify script (pure functions).
public enum InterpretacaoProbe {
    /// Codes of `ntfs-3g.probe --readwrite`: 0 clean, 14 hibernated, 15 unclean unmount; the rest is an error.
    public static func estado(codigo: Int) -> EstadoVolume {
        switch codigo {
        case 0: return .limpo
        case 14: return .hibernado
        case 15: return .sujo
        default: return .erro(codigo: codigo)
        }
    }

    /// Same as `estado(codigo:)`, but tells the two meanings of 14 apart by the probe message: "Windows is
    /// hibernated" / "Hibernated non-system partition" (hiberfil.sys) or "Metadata kept in Windows cache".
    public static func estado(codigo: Int, saida: String) -> EstadoVolume {
        if codigo == 14, !saida.lowercased().contains("hibernated") { return .cacheWindows }
        return estado(codigo: codigo)
    }

    /// Finds `<marker>=<number>` in multi-line output.
    public static func codigo(na saida: String, marcador: String) -> Int? {
        for linha in saida.split(whereSeparator: \.isNewline) {
            let l = linha.trimmingCharacters(in: .whitespaces)
            if l.hasPrefix(marcador + "="), let n = Int(l.dropFirst(marcador.count + 1)) { return n }
        }
        return nil
    }
}
