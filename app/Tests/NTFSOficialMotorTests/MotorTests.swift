// Unit tests of the Motor, in Swift Testing (import Testing): it ships with the Command Line Tools and with Xcode,
// so `swift test` runs them on a Mac without Xcode too (XCTest needs Xcode). Run: cd app && swift test
import DiskArbitration
import Foundation
import Testing
@testable import NTFSOficialMotor

@Suite struct ValidacaoNomeTests {
    @Test func ntfs() {
        #expect(ValidacaoNome.validar("Filmes", formato: .ntfs) == nil)
        #expect(ValidacaoNome.validar(String(repeating: "a", count: 128), formato: .ntfs) == nil)
        #expect(ValidacaoNome.validar(String(repeating: "a", count: 129), formato: .ntfs) == .muitoLongo(maximo: 128))
        #expect(ValidacaoNome.validar("", formato: .ntfs) == .vazio)
    }
    @Test func exFAT() {
        #expect(ValidacaoNome.validar("My disk", formato: .exfat) == nil)
        #expect(ValidacaoNome.validar("12345678901", formato: .exfat) == nil)
        #expect(ValidacaoNome.validar("123456789012", formato: .exfat) == .muitoLongo(maximo: 11))
        for c in "\"*/:<>?\\|" {
            #expect(ValidacaoNome.validar("a\(c)b", formato: .exfat) == .caractereInvalido(c))
        }
    }
    @Test func fat32() {
        #expect(ValidacaoNome.validar("MEU DISCO", formato: .fat32) == nil)
        #expect(ValidacaoNome.validar("Meu", formato: .fat32) == .precisaMaiusculaASCII)
        #expect(ValidacaoNome.validar("AÇÃO", formato: .fat32) == .precisaMaiusculaASCII)
        #expect(ValidacaoNome.validar("A/B", formato: .fat32) == .caractereInvalido("/"))
        #expect(ValidacaoNome.validar("ABCDEFGHIJKL", formato: .fat32) == .muitoLongo(maximo: 11))
    }
}

@Suite struct AdministradorTests {
    @Test func citar() {
        #expect(Administrador.citar("abc") == "'abc'")
        #expect(Administrador.citar("it's") == "'it'\\''s'")
        #expect(Administrador.montarComando(["/bin/echo", "a b", "c'd"]) == "'/bin/echo' 'a b' 'c'\\''d'")
    }
    @Test func escapeAppleScript() {
        #expect(Administrador.escaparAppleScript("a\"b\\c") == "a\\\"b\\\\c")
        let s = Administrador.scriptAppleScript(comando: "echo \"x\"")
        #expect(s == "do shell script \"exec 2>&1; echo \\\"x\\\"\" with administrator privileges")
    }
    @Test func comandosDasOperacoes() throws {
        let v = OperacoesDeDisco.comandoVerificar(bsd: "disk9s1")
        #expect(v.contains("'--readwrite' '/dev/disk9s1' 2>&1); p=$?; "))
        #expect(v.contains("echo \"probe=$p\""))
        // ntfsrecover -n only with probe 14/15 and outside hibernation; ntfsfix -n always; nothing writes
        #expect(v.contains("'/Library/Filesystems/ntfsoficial.fs/Contents/Resources/Support/ntfsrecover' '-n' '/dev/disk9s1'; echo \"recover=$?\""))
        #expect(v.contains("grep -qi hibernated"))
        #expect(v.hasSuffix("'/Library/Filesystems/ntfsoficial.fs/Contents/Resources/Support/ntfsfix' '-n' '/dev/disk9s1'; echo \"ntfsfix=$?\""))
        #expect(!v.contains("'-d'"))
        #expect(!v.contains("'-k'"))
        let r = OperacoesDeDisco.comandoReparar(bsd: "disk9s1")
        // ntfsrecover (replay, with a 60 s limit) before ntfsfix; ntfsfix only if the replay returned 0; never -d or -k
        let iRecover = try #require(r.range(of: "ntfsrecover' '/dev/disk9s1'")).lowerBound
        let iFix = try #require(r.range(of: "ntfsfix' '/dev/disk9s1'")).lowerBound
        #expect(iRecover < iFix)
        #expect(r.contains("'alarm 60; exec @ARGV'"))
        // ntfsfix only if ntfsfix -n finds an error (on a healthy disk it would only leave the "dirty" mark)
        #expect(r.contains("if [ \"$r\" = 0 ]; then '/Library/Filesystems/ntfsoficial.fs/Contents/Resources/Support/ntfsfix' '-n' '/dev/disk9s1'"))
        #expect(r.contains("if [ \"$n\" != 0 ]; then '/Library/Filesystems/ntfsoficial.fs/Contents/Resources/Support/ntfsfix' '/dev/disk9s1'"))
        #expect(OperacoesDeDisco.reparoDeuCerto(saida: "probe=0\nntfsfix_n=0\n"))
        #expect(OperacoesDeDisco.reparoDeuCerto(saida: "probe=0\nntfsfix_n=1\nntfsfix=0\n"))
        #expect(!OperacoesDeDisco.reparoDeuCerto(saida: "probe=0\nntfsfix_n=1\nntfsfix=1\n"))
        #expect(!OperacoesDeDisco.reparoDeuCerto(saida: "probe=15\nrecover=1\n"))
        #expect(!OperacoesDeDisco.reparoDeuCerto(saida: "probe=14\nhibernado=1\n"))
        #expect(r.contains("hibernado=1"))
        #expect(!r.contains("'-d'"))
        #expect(!r.contains("'-k'"))
        #expect(OperacoesDeDisco.comandoFormatarNTFS(bsd: "disk9s1", nome: "O'Brien").contains("'-L' 'O'\\''Brien' '/dev/disk9s1'"))
        #expect(OperacoesDeDisco.argumentosDiskutil(formato: .fat32, nome: "A", bsd: "disk9s1")
                == ["eraseVolume", "MS-DOS FAT32", "A", "disk9s1"])
        #expect(OperacoesDeDisco.argumentosDiskutil(formato: .ntfs, nome: "A", bsd: "x") == nil)
    }
}

@Suite struct PreferenciasTests {
    @Test func padroesSemArquivo() {
        let p = PreferenciasDriver.ler(caminho: "/nao/existe.plist")
        #expect(p == PreferenciasDriver())
        #expect(p.enableRawDevices == 1)
        #expect(p.xattrMode == 2)
        // like Tuxera (REA): automatic recovery and SFM conversion on by default
        #expect(p.enableAutomaticRecovery == 1)
        #expect(p.enableSFMConversions == 1)
    }
    @Test func lerSFMeRecuperacaoDesligadas() throws {
        let caminho = NSTemporaryDirectory() + "prefs-\(UUID().uuidString).plist"
        defer { try? FileManager.default.removeItem(atPath: caminho) }
        let dic: NSDictionary = ["EnableAutomaticRecovery": 0, "EnableSFMConversions": false]
        #expect(dic.write(toFile: caminho, atomically: true))
        let p = PreferenciasDriver.ler(caminho: caminho)
        #expect(p.enableAutomaticRecovery == 0)
        #expect(p.enableSFMConversions == 0)
    }
    @Test func lerPlist() throws {
        let caminho = NSTemporaryDirectory() + "prefs-\(UUID().uuidString).plist"
        defer { try? FileManager.default.removeItem(atPath: caminho) }
        let dic: NSDictionary = ["DisableDriver": 1, "EnableRawDevices": false, "XattrMode": 1]
        #expect(dic.write(toFile: caminho, atomically: true))
        let p = PreferenciasDriver.ler(caminho: caminho)
        #expect(p.disableDriver == 1)
        #expect(p.enableRawDevices == 0)
        #expect(p.enableCaching == 1)   // absent = default
        #expect(p.xattrMode == 1)
    }
    @Test func comandoGravar() {
        var p = PreferenciasDriver()
        p.enableCaching = 0
        let c = p.comandoGravar(caminho: "/tmp/x.plist")
        #expect(c.hasPrefix("'/usr/bin/defaults' 'write' '/tmp/x.plist' 'DisableDriver' '-int' '0' && "))
        #expect(c.contains("'EnableCaching' '-int' '0'"))
        #expect(c.contains("'EnableSFMConversions' '-int' '1'"))
        #expect(c.contains("'EnableAutomaticRecovery' '-int' '1'"))
        #expect(c.components(separatedBy: " && ").count == 7)
    }
}

@Suite struct ConflitosTests {
    private func pastaTemporaria() throws -> String {
        let p = NSTemporaryDirectory() + "conf-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: p, withIntermediateDirectories: true)
        return p
    }
    private func criar(_ raiz: String, _ relativo: String) throws {
        let c = raiz + "/" + relativo
        try FileManager.default.createDirectory(atPath: (c as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: c, contents: Data())
    }
    @Test func nenhum() throws {
        let r = try pastaTemporaria(); defer { try? FileManager.default.removeItem(atPath: r) }
        #expect(Conflitos.detectar(raiz: r) == [])
    }
    @Test func tuxeraEParagon() throws {
        let r = try pastaTemporaria(); defer { try? FileManager.default.removeItem(atPath: r) }
        try criar(r, "Library/Filesystems/tuxera_ntfs.fs/x")
        try criar(r, "Library/Extensions/ufsd_NTFS.kext/x")
        #expect(Conflitos.detectar(raiz: r) == [.tuxera, .paragon])
    }
    @Test func macFUSEPrecisaDoNtfs3g() throws {
        let r = try pastaTemporaria(); defer { try? FileManager.default.removeItem(atPath: r) }
        try criar(r, "Library/Filesystems/macfuse.fs/x")
        #expect(Conflitos.detectar(raiz: r) == [])
        try criar(r, "opt/homebrew/bin/ntfs-3g")
        #expect(Conflitos.detectar(raiz: r) == [.ntfs3gMacFUSE])
    }
}

@Suite struct ProbeETMotivoTests {
    @Test func codigosDoProbe() {
        #expect(InterpretacaoProbe.estado(codigo: 0) == .limpo)
        #expect(InterpretacaoProbe.estado(codigo: 14) == .hibernado)
        #expect(InterpretacaoProbe.estado(codigo: 15) == .sujo)
        #expect(InterpretacaoProbe.estado(codigo: 3) == .erro(codigo: 3))
        // 14 applies to hiberfil.sys and to the 2.0 journal; the probe message tells them apart
        #expect(InterpretacaoProbe.estado(codigo: 14, saida: "Windows is hibernated, refused to mount.\n") == .hibernado)
        #expect(InterpretacaoProbe.estado(codigo: 14, saida: "Hibernated non-system partition, refused to mount.") == .hibernado)
        #expect(InterpretacaoProbe.estado(codigo: 14, saida: "Metadata kept in Windows cache, refused to mount.\n") == .cacheWindows)
        #expect(InterpretacaoProbe.estado(codigo: 15, saida: "The disk contains an unclean file system (0, 0).\n") == .sujo)
        #expect(InterpretacaoProbe.estado(codigo: 0, saida: "") == .limpo)
        #expect(InterpretacaoProbe.codigo(na: "lixo\nprobe=15\nntfsfix=0\n", marcador: "probe") == 15)
        #expect(InterpretacaoProbe.codigo(na: "lixo\nprobe=15\nntfsfix=0\n", marcador: "ntfsfix") == 0)
        #expect(InterpretacaoProbe.codigo(na: "nada", marcador: "probe") == nil)
    }
    @Test func lerMotivo() throws {
        let pasta = NSTemporaryDirectory() + "motivo-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: pasta, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: pasta) }
        #expect(Disco.lerMotivo(bsdName: "disk9s1", pasta: pasta) == nil)
        try "hibernado".write(toFile: pasta + "/disk9s1.motivo", atomically: true, encoding: .utf8)
        try "sujo\n".write(toFile: pasta + "/disk9s2.motivo", atomically: true, encoding: .utf8)
        try "bobagem".write(toFile: pasta + "/disk9s3.motivo", atomically: true, encoding: .utf8)
        try "cache-windows\n".write(toFile: pasta + "/disk9s4.motivo", atomically: true, encoding: .utf8)
        #expect(Disco.lerMotivo(bsdName: "disk9s1", pasta: pasta) == .hibernado)
        #expect(Disco.lerMotivo(bsdName: "disk9s2", pasta: pasta) == .sujo)
        #expect(Disco.lerMotivo(bsdName: "disk9s3", pasta: pasta) == nil)
        #expect(Disco.lerMotivo(bsdName: "disk9s4", pasta: pasta) == .cacheWindows)
        #expect(MotivoSoLeitura.cacheWindows.rawValue == "cache-windows")
    }
}

@Suite struct ClassificacaoTests {
    @Test func ehNTFS() {
        #expect(Disco.ehNTFS(tipoDeSistema: "ntfsoficial", conteudo: nil, montado: true))
        #expect(Disco.ehNTFS(tipoDeSistema: "ntfs", conteudo: "x", montado: true))
        #expect(Disco.ehNTFS(tipoDeSistema: nil, conteudo: "Windows_NTFS", montado: false))
        #expect(!Disco.ehNTFS(tipoDeSistema: nil, conteudo: "EBD0A0A2-B9E5-4433-87C0-68B6B72699C7", montado: false))
        #expect(!Disco.ehNTFS(tipoDeSistema: "exfat", conteudo: "Windows_NTFS", montado: true))
        #expect(!Disco.ehNTFS(tipoDeSistema: "apfs", conteudo: nil, montado: true))
    }
    @Test func montaDiscoDaDescricao() {
        let d: [String: Any] = [
            kDADiskDescriptionMediaBSDNameKey as String: "disk9s1",
            kDADiskDescriptionVolumeKindKey as String: "ntfs",
            kDADiskDescriptionVolumeNameKey as String: "TESTE",
            kDADiskDescriptionMediaSizeKey as String: NSNumber(value: 1000),
        ]
        let w: [String: Any] = [kDADiskDescriptionMediaBSDNameKey as String: "disk9",
                                kDADiskDescriptionMediaSizeKey as String: NSNumber(value: 2000)]
        let disco = Disco(descricao: d, inteiro: w)
        #expect(disco?.nome == "TESTE")
        #expect(disco?.discoInteiro == "disk9")
        #expect(disco?.tamanhoDiscoInteiro == 2000)
        #expect(disco?.montado == false)
    }
}

/// Test with a real disk: only runs with NTFS_OFICIAL_TESTE_IMAGEM=<path of an already created test image
/// in build/teste/>. Attaches it (the driver mounts), checks that MonitorDeDiscos lists it and detaches at the end.
@Suite struct MonitorComImagemTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["NTFS_OFICIAL_TESTE_IMAGEM"] != nil,
                   "set NTFS_OFICIAL_TESTE_IMAGEM to run"))
    @MainActor
    func listaImagemAnexada() async throws {
        let imagem = try #require(ProcessInfo.processInfo.environment["NTFS_OFICIAL_TESTE_IMAGEM"])
        let saida = try await OperacoesDeDisco.rodar("/usr/bin/hdiutil", ["attach", imagem])
        // hdiutil writes warnings to stderr (which rodar() merges): take the first line that starts with /dev/.
        let linha = saida.split(separator: "\n").first { $0.hasPrefix("/dev/") }.map(String.init) ?? ""
        let inteiro = linha.split(whereSeparator: { $0 == " " || $0 == "\t" }).first.map(String.init) ?? ""
        #expect(!inteiro.isEmpty, "attach failed: \(saida)")
        defer {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
            p.arguments = ["detach", inteiro]
            try? p.run()
            p.waitUntilExit()
        }
        let monitor = MonitorDeDiscos()
        monitor.iniciar()
        try await Task.sleep(nanoseconds: 2_000_000_000)
        print("discos:", monitor.discos.map(\.bsdName))
        #expect(monitor.discos.contains { $0.bsdName.hasPrefix(inteiro.replacingOccurrences(of: "/dev/", with: "")) },
                "the NTFS image should appear; found \(monitor.discos.map(\.bsdName))")
    }
}

@Suite struct IdentificadorTests {
    @Test func identificadorDeDisco() {
        #expect(OperacoesDeDisco.identificadorValido("disk6s2"))
        #expect(OperacoesDeDisco.identificadorValido("disk4"))
        #expect(!OperacoesDeDisco.identificadorValido(""))
        #expect(!OperacoesDeDisco.identificadorValido("disk6s2; rm -rf /"))
        #expect(!OperacoesDeDisco.identificadorValido("../disk1"))
        #expect(!OperacoesDeDisco.identificadorValido("rdisk6s2"))
    }
}
