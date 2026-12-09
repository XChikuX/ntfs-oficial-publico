import Foundation

public struct ResultadoVerificacao: Sendable {
    public var estado: EstadoVolume
    public var saida: String
    public var remontou: Bool
    /// Code of `ntfsfix -n` (0 = structure OK). nil = did not appear in the output.
    public var estrutura: Int?
    /// Code of `ntfsrecover -n` (0 = the repair can replay the journal). Only exists with probe 14/15.
    public var replay: Int?
    public var estruturaComProblema: Bool { estrutura.map { $0 != 0 } ?? false }
}

public struct ResultadoReparo: Sendable {
    public var sucesso: Bool
    public var saida: String
    public var remontou: Bool
    /// Windows hibernated: nothing was changed (ntfsfix would zero the journal and the disk would be corrupted on wake).
    public var hibernado: Bool = false
    /// Code of `ntfsrecover`. If not 0, `ntfsfix` does NOT run (it zeroes the journal and would throw away the transactions).
    public var replay: Int? = nil
}

public struct ResultadoFormatacao: Sendable {
    public var saida: String
    public var remontou: Bool
}

public enum ErroOperacao: Error, LocalizedError {
    case nomeInvalido(ProblemaNome)
    case falhou(String)
    public var errorDescription: String? {
        switch self {
        case .nomeInvalido(let p): return "Invalid name: \(p)"
        case .falhou(let t): return t
        }
    }
}

/// Verify, repair and format: unmounts, runs the tools (as administrator when needed) and remounts.
@MainActor
public final class OperacoesDeDisco {
    private let monitor: MonitorDeDiscos
    public init(monitor: MonitorDeDiscos) { self.monitor = monitor }

    // MARK: - Commands (pure functions, testable without running anything)

    /// ntfsrecover with a time limit: with an odd journal it can loop forever (seen with a test
    /// image) and the password prompt would wait forever. `alarm` + `exec` kills it after 60 s.
    nonisolated static func comandoRecuperar(dev: String, simular: Bool) -> String {
        Administrador.montarComando(["/usr/bin/perl", "-e", "alarm 60; exec @ARGV", CaminhosDriver.ntfsrecover]
            + (simular ? ["-n"] : []) + [dev])
    }

    /// Runs the probe and stores the output in `$o` and the code in `$p`; the output tells the hibernation 14 apart from the
    /// Windows-cache 14 (message "hibernated"). Prints `probe=<code>`.
    nonisolated static func comandoProbe(dev: String) -> String {
        "o=$(" + Administrador.montarComando([CaminhosDriver.probe, "--readwrite", dev]) + " 2>&1); p=$?; "
            + "echo \"$o\"; echo \"probe=$p\"; "
    }

    /// Verify: probe + `ntfsrecover -n` + `ntfsfix -n`. Nothing is written. `ntfsrecover -n` only runs when the
    /// probe says 14/15 and it is not hibernation: on a clean/erased journal (normal after formatting) it exits with 1.
    nonisolated public static func comandoVerificar(bsd: String) -> String {
        let dev = "/dev/" + bsd
        return comandoProbe(dev: dev)
            + "if [ \"$p\" = 14 -o \"$p\" = 15 ] && ! echo \"$o\" | grep -qi hibernated; then "
            + comandoRecuperar(dev: dev, simular: true) + "; echo \"recover=$?\"; fi; "
            + Administrador.montarComando([CaminhosDriver.ntfsfix, "-n", dev]) + "; echo \"ntfsfix=$?\""
    }

    /// Repair: `ntfsrecover` (replays the Windows journal) and then `ntfsfix` (WITHOUT -d: it marks the volume for
    /// Windows chkdsk; clearing that flag would hide the problem). Refuses hibernation (prints
    /// `hibernado=1`) and does not run `ntfsfix` if the replay fails (`recover=<code>` != 0), because `ntfsfix`
    /// zeroes the journal and would throw away the transactions that Windows committed.
    nonisolated public static func comandoReparar(bsd: String) -> String {
        let dev = "/dev/" + bsd
        return comandoProbe(dev: dev)
            + "if [ \"$p\" = 14 ] && echo \"$o\" | grep -qi hibernated; then echo \"hibernado=1\"; else "
            + "r=0; if [ \"$p\" = 14 -o \"$p\" = 15 ]; then "
            + comandoRecuperar(dev: dev, simular: false) + "; r=$?; echo \"recover=$r\"; fi; "
            // ntfsfix only if ntfsfix -n finds an error (exits 1): on a healthy volume it would only leave the
            // "dirty" mark and Windows would run chkdsk for nothing (like the -a "only if needed" of Tuxera's ntfsck)
            + "if [ \"$r\" = 0 ]; then " + Administrador.montarComando([CaminhosDriver.ntfsfix, "-n", dev])
            + " >/dev/null 2>&1; n=$?; echo \"ntfsfix_n=$n\"; if [ \"$n\" != 0 ]; then "
            + Administrador.montarComando([CaminhosDriver.ntfsfix, dev]) + "; echo \"ntfsfix=$?\"; fi; fi; "
            + "fi"
    }

    /// Repair OK: `ntfsfix` ran and returned 0, or it did not need to run because `ntfsfix -n` found no error.
    nonisolated public static func reparoDeuCerto(saida: String) -> Bool {
        if let fix = InterpretacaoProbe.codigo(na: saida, marcador: "ntfsfix") { return fix == 0 }
        return InterpretacaoProbe.codigo(na: saida, marcador: "ntfsfix_n") == 0
    }

    nonisolated public static func comandoFormatarNTFS(bsd: String, nome: String) -> String {
        Administrador.montarComando([CaminhosDriver.mkntfs, "-Q", "-F", "-L", nome, "/dev/" + bsd])
            + "; echo \"mkntfs=$?\""
    }

    /// For exFAT and FAT32 (no administrator).
    nonisolated public static func argumentosDiskutil(formato: FormatoVolume, nome: String, bsd: String) -> [String]? {
        switch formato {
        case .ntfs: return nil
        case .exfat: return ["eraseVolume", "ExFAT", nome, bsd]
        case .fat32: return ["eraseVolume", "MS-DOS FAT32", nome, bsd]
        }
    }

    // MARK: - Operations

    /// Safety lock before any administrator command: the identifier must be a disk one
    /// (`disk6` or `disk6s2`). Avoids erasing/repairing the wrong thing if the disk list comes back with garbage.
    nonisolated public static func identificadorValido(_ bsd: String) -> Bool {
        bsd.range(of: #"^disk[0-9]+(s[0-9]+)*$"#, options: .regularExpression) != nil
    }

    private func conferir(_ disco: Disco) throws {
        guard Self.identificadorValido(disco.bsdName) else {
            throw ErroDeDisco(texto: "Invalid disk identifier: \(disco.bsdName)")
        }
    }

    public func verificar(_ disco: Disco) async throws -> ResultadoVerificacao {
        try conferir(disco)
        let estavaMontado = disco.montado
        if estavaMontado { try await monitor.desmontar(disco.bsdName) }
        let saida: String
        do {
            saida = try Administrador.executar(Self.comandoVerificar(bsd: disco.bsdName))
        } catch {
            if estavaMontado { try? await monitor.montar(disco.bsdName) }
            throw error
        }
        let codigo = InterpretacaoProbe.codigo(na: saida, marcador: "probe")
        let estado = codigo.map { InterpretacaoProbe.estado(codigo: $0, saida: saida) } ?? .erro(codigo: -1)
        let remontou = estavaMontado ? await remontar(disco.bsdName) : false
        return ResultadoVerificacao(estado: estado, saida: saida, remontou: remontou,
                                    estrutura: InterpretacaoProbe.codigo(na: saida, marcador: "ntfsfix"),
                                    replay: InterpretacaoProbe.codigo(na: saida, marcador: "recover"))
    }

    public func reparar(_ disco: Disco) async throws -> ResultadoReparo {
        try conferir(disco)
        let estavaMontado = disco.montado
        if estavaMontado { try await monitor.desmontar(disco.bsdName) }
        let saida: String
        do {
            saida = try Administrador.executar(Self.comandoReparar(bsd: disco.bsdName))
        } catch {
            if estavaMontado { try? await monitor.montar(disco.bsdName) }
            throw error
        }
        let ok = Self.reparoDeuCerto(saida: saida)
        let remontou = estavaMontado ? await remontar(disco.bsdName) : false
        return ResultadoReparo(sucesso: ok, saida: saida, remontou: remontou,
                               hibernado: InterpretacaoProbe.codigo(na: saida, marcador: "hibernado") == 1,
                               replay: InterpretacaoProbe.codigo(na: saida, marcador: "recover"))
    }

    public func formatar(_ disco: Disco, nome: String, formato: FormatoVolume) async throws -> ResultadoFormatacao {
        try conferir(disco)
        if let problema = ValidacaoNome.validar(nome, formato: formato) { throw ErroOperacao.nomeInvalido(problema) }
        let bsd = disco.bsdName
        var saida = ""
        if let args = Self.argumentosDiskutil(formato: formato, nome: nome, bsd: bsd) {
            // diskutil unmounts and remounts on its own (including a FUSE volume).
            saida = try await Self.rodar("/usr/sbin/diskutil", args)
        } else {
            if disco.montado { try await monitor.desmontar(bsd) }
            saida = try Administrador.executar(Self.comandoFormatarNTFS(bsd: bsd, nome: nome))
            if InterpretacaoProbe.codigo(na: saida, marcador: "mkntfs") != 0 {
                throw ErroOperacao.falhou(saida)
            }
        }
        let remontou = await remontar(bsd)
        return ResultadoFormatacao(saida: saida, remontou: remontou)
    }

    private func remontar(_ bsd: String) async -> Bool {
        do { try await monitor.montar(bsd); return true } catch { return false }
    }

    /// Runs a program without administrator and returns the output (merges stdout and stderr); status != 0 becomes an error.
    nonisolated static func rodar(_ programa: String, _ argumentos: [String]) async throws -> String {
        try await withCheckedThrowingContinuation { continuacao in
            DispatchQueue.global().async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: programa)
                p.arguments = argumentos
                let cano = Pipe()
                p.standardOutput = cano
                p.standardError = cano
                do {
                    try p.run()
                    let dados = cano.fileHandleForReading.readDataToEndOfFile()
                    p.waitUntilExit()
                    let texto = String(decoding: dados, as: UTF8.self)
                    if p.terminationStatus == 0 { continuacao.resume(returning: texto) }
                    else { continuacao.resume(throwing: ErroOperacao.falhou(texto)) }
                } catch {
                    continuacao.resume(throwing: error)
                }
            }
        }
    }
}
