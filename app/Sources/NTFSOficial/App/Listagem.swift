import Foundation
import NTFSOficialMotor

/// Diagnostics: `NTFSOficial --listar`. No windows, just the Motor.
@MainActor
enum Listagem {
    static func executar() {
        let monitor = MonitorDeDiscos()
        monitor.iniciar()
        // Let the run loop deliver the disks that are already present.
        RunLoop.main.run(until: Date().addingTimeInterval(Config.esperaListarSegundos))
        monitor.recarregar()
        if monitor.discos.isEmpty { print("No NTFS disk found.") }
        for d in monitor.discos {
            let modo = !d.montado ? "not mounted" : d.soLeitura ? "READ-ONLY" : "read-write"
            let motivo = d.motivoSoLeitura.map { " motivo=\($0.rawValue)" } ?? ""
            let espaco = d.livre != nil ? "\(Formatacao.bytes(d.livre)) free of \(Formatacao.bytes(d.tamanhoTotal))" : "size \(Formatacao.bytes(d.tamanhoTotal))"
            print("\(d.nome) | \(d.bsdName) | system=\(d.tipoDeSistema ?? "?") | mounted at \(d.pontoDeMontagem ?? "-") | \(espaco) | \(modo)\(motivo)")
            print("    model=\(d.modelo ?? "-") protocol=\(d.protocolo ?? "-") partition=\(d.tipoDeParticao ?? "-") whole disk=\(d.discoInteiro ?? "-") ejectable=\(d.ejetavel) removable=\(d.removivel) internal=\(d.interno)")
        }
        let conflitos = Conflitos.detectar()
        print("Drivers conflitantes: \(conflitos.isEmpty ? "nenhum" : conflitos.map(\.rawValue).joined(separator: ", "))")
        let p = PreferenciasDriver.ler()
        print("Preferences: DisableDriver=\(p.disableDriver) Raw=\(p.enableRawDevices) Cache=\(p.enableCaching) Recovery=\(p.enableAutomaticRecovery) SFM=\(p.enableSFMConversions) Xattr=\(p.xattrMode)")
        exit(0)
    }
}
