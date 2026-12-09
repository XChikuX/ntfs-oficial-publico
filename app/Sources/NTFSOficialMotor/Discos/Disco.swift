import Foundation
import DiskArbitration

public enum MotivoSoLeitura: String, Equatable, Sendable {
    case hibernado
    /// Journal 2.0: Windows was shut down with Fast Startup (or the disk was pulled from a Windows 8+ machine).
    case cacheWindows = "cache-windows"
    case sujo
    /// Mounted read-only by Apple's NTFS (NTFS Oficial did not mount it).
    case outroDriver
}

/// An NTFS volume (mounted or not) as macOS sees it.
public struct Disco: Identifiable, Equatable, Sendable {
    public var id: String { bsdName }
    public var bsdName: String                 // ex.: disk6s2
    public var nome: String
    public var pontoDeMontagem: String?
    public var tamanhoTotal: UInt64?           // of the volume (mounted) or of the partition (not mounted)
    public var livre: UInt64?
    public var tipoDeSistema: String?          // "ntfsoficial" or "ntfs" (Apple's)
    public var soLeitura: Bool
    public var motivoSoLeitura: MotivoSoLeitura?
    public var ejetavel: Bool
    public var removivel: Bool
    public var interno: Bool
    public var discoInteiro: String?           // ex.: disk6
    public var tamanhoDiscoInteiro: UInt64?
    public var modelo: String?
    public var protocolo: String?
    public var tipoDeParticao: String?         // DAMediaContent

    public var montado: Bool { pontoDeMontagem != nil }
    public var usaNTFSOficial: Bool { tipoDeSistema == "ntfsoficial" }
    public var usado: UInt64? {
        guard let t = tamanhoTotal, let l = livre, t >= l else { return nil }
        return t - l
    }
    public var caminhoDispositivo: String { "/dev/" + bsdName }

    // MARK: - Classification (pure function, testable)

    /// Rule: mounted with type ntfsoficial/ntfs is included; unmounted is included only if the content is "Windows_NTFS"
    /// (the GUID EBD0A0A2… is also used by exFAT/FAT, so it is not enough on its own).
    public static func ehNTFS(tipoDeSistema: String?, conteudo: String?, montado: Bool) -> Bool {
        let tipo = tipoDeSistema?.lowercased()
        if tipo == "ntfsoficial" || tipo == "ntfs" { return true }
        if !montado, tipo == nil, conteudo == "Windows_NTFS" { return true }
        return false
    }

    /// Reads `<folder>/<bsd>.motivo` ("hibernado", "cache-windows" or "sujo"). No file (or odd content) = nil.
    public static func lerMotivo(bsdName: String, pasta: String = CaminhosDriver.pastaMotivos) -> MotivoSoLeitura? {
        let caminho = (pasta as NSString).appendingPathComponent(bsdName + ".motivo")
        guard let texto = try? String(contentsOfFile: caminho, encoding: .utf8) else { return nil }
        switch texto.trimmingCharacters(in: .whitespacesAndNewlines) {
        case "hibernado": return .hibernado
        case "cache-windows": return .cacheWindows
        case "sujo": return .sujo
        default: return nil
        }
    }

    /// Builds the `Disco` from the DiskArbitration description (and the whole disk's). nil = not NTFS.
    public init?(descricao d: [String: Any], inteiro: [String: Any]?, pastaMotivos: String = CaminhosDriver.pastaMotivos) {
        func chave(_ k: CFString) -> String { k as String }
        guard let bsd = d[chave(kDADiskDescriptionMediaBSDNameKey)] as? String else { return nil }
        let tipo = d[chave(kDADiskDescriptionVolumeKindKey)] as? String
        let conteudo = d[chave(kDADiskDescriptionMediaContentKey)] as? String
        let url = d[chave(kDADiskDescriptionVolumePathKey)] as? URL
        let montado = url != nil
        guard Disco.ehNTFS(tipoDeSistema: tipo, conteudo: conteudo, montado: montado) else { return nil }

        bsdName = bsd
        tipoDeSistema = tipo?.lowercased()
        tipoDeParticao = conteudo
        pontoDeMontagem = url?.path
        let nomeVolume = d[chave(kDADiskDescriptionVolumeNameKey)] as? String
        nome = nomeVolume ?? (montado ? url!.lastPathComponent : bsd)
        ejetavel = d[chave(kDADiskDescriptionMediaEjectableKey)] as? Bool ?? false
        removivel = d[chave(kDADiskDescriptionMediaRemovableKey)] as? Bool ?? false
        interno = d[chave(kDADiskDescriptionDeviceInternalKey)] as? Bool ?? false
        modelo = (d[chave(kDADiskDescriptionDeviceModelKey)] as? String)?.trimmingCharacters(in: .whitespaces)
        protocolo = d[chave(kDADiskDescriptionDeviceProtocolKey)] as? String
        let tamanhoMidia = (d[chave(kDADiskDescriptionMediaSizeKey)] as? NSNumber)?.uint64Value
        tamanhoTotal = tamanhoMidia
        livre = nil
        soLeitura = false
        if let inteiro {
            discoInteiro = inteiro[chave(kDADiskDescriptionMediaBSDNameKey)] as? String
            tamanhoDiscoInteiro = (inteiro[chave(kDADiskDescriptionMediaSizeKey)] as? NSNumber)?.uint64Value
            if modelo == nil { modelo = (inteiro[chave(kDADiskDescriptionDeviceModelKey)] as? String)?.trimmingCharacters(in: .whitespaces) }
            if protocolo == nil { protocolo = inteiro[chave(kDADiskDescriptionDeviceProtocolKey)] as? String }
        } else {
            discoInteiro = nil
            tamanhoDiscoInteiro = nil
        }
        motivoSoLeitura = nil

        if let ponto = pontoDeMontagem {
            var s = statfs()
            if statfs(ponto, &s) == 0 {
                tamanhoTotal = UInt64(s.f_blocks) * UInt64(s.f_bsize)
                livre = UInt64(s.f_bavail) * UInt64(s.f_bsize)
                soLeitura = (s.f_flags & UInt32(MNT_RDONLY)) != 0
            }
            if soLeitura {
                if let m = Disco.lerMotivo(bsdName: bsd, pasta: pastaMotivos) {
                    motivoSoLeitura = m
                } else if tipoDeSistema == "ntfs" {
                    motivoSoLeitura = .outroDriver
                }
            }
        }
    }
}
