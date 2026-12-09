import Foundation

/// All the interface text keys. `ingles` is an exhaustive `switch`: a missing string is a compile error.
enum Chave {
    // Menu
    case menuTitulo, menuNenhum, menuLivres, menuAbrirFinder, menuEjetar, menuSoLeitura, menuNaoMontado
    case menuMontar, menuGerenciador, menuPreferencias, menuSair
    // Motivos
    case motivoHibernado, motivoCacheWindows, motivoSujo, motivoOutroDriver
    // Janela
    case janelaTitulo, listaGravacao, listaSoLeitura, listaNaoMontado, semDiscos
    case detNaoMontado, seloGravacao, seloSoLeitura, seloSoLeituraMotivo, usados, livres
    case campoSistema, campoIdentificador, campoModoAcesso, campoTipoParticao, campoEjetavel, campoDiscoInteiro
    case modoRapido, modoPadrao, sim, nao, sistemaOficial, sistemaApple
    case botMontar, botDesmontar, botEjetar, botVerificar, botReparar, botFormatar
    case opMontando, opDesmontando, opEjetando, opVerificando, opReparando, opFormatando
    // Alertas
    case ok, cancelar, falhouGenerico
    case ejetarFalhouTitulo, ejetarFalhouTexto, forcarEjecao
    case desmontarFalhouTitulo, desmontarFalhouTexto, forcarDesmontagem
    case montarFalhouTitulo
    case verificarTitulo, verLimpo, verHibernado, verCacheWindows, verSujo, verEstrutura, verErro, verNaoRemontou
    case repararConfirmaTitulo, repararConfirmaTexto, repararBotao, repararOk, repararFalha, repararHibernado, repararReplayFalhou
    case senhaCancelada
    // Formatar
    case formatarTitulo, formatarTexto, formatarNome, formatarFormato, fmtNTFS, fmtExFAT, fmtFAT32
    case dicaNTFS, dicaExFAT, dicaFAT32, formatarEntendo, formatarApagar, formatarOk
    case problemaVazio, problemaLongo, problemaCaractere, problemaMaiuscula
    // Conflitos
    case avisoDriverTitulo, avisoDriverTexto, drvTuxera, drvParagon, drvMacFuse
    // Preferences
    case prefMontarGravacao, prefModoRapido, prefModoRapidoDesc, prefCache, prefCacheDesc
    case prefSFM, prefSFMDesc
    case prefReparo, prefReparoDesc, prefXattr, xattrTudo, xattrEssencial, xattrNenhum
    case prefLogin, prefAplicar, prefRodape, prefVersao, prefAplicadoOk, prefLoginErro
    // Gerenciador (visual novo)
    case lateralDispositivos, lateralAjustes, lateralVersao
    case armazenamento, pctUsado, colCapacidade, colConexao, colAcesso
    case detTecnicosTitulo, detTecnicosSub, campoPontoMontagem, campoModelo
    case manTitulo, manSub, manOutras
    // Ajustes (visual novo)
    case ajTitulo, ajSubtitulo, ajGeral, ajGeralSub, ajMontagem, ajMontagemSub, ajDesempenho, ajDesempenhoSub
    case ajAvancado, ajAvancadoSub, ajSobre, ajSobreDescricao
    case ajLoginDesc, ajMontarDesc, ajXattrDesc, ajAvisoProximo
}

enum Texto {
    /// `Texto.t(.menuLivres, "744 GB", "894 GB")`
    static func t(_ chave: Chave, _ args: CVarArg...) -> String {
        let modelo = ingles(chave)
        return args.isEmpty ? modelo : String(format: modelo, arguments: args)
    }

    // swiftlint:disable function_body_length
    private static func ingles(_ c: Chave) -> String {
        switch c {
        case .menuTitulo: return "NTFS disks"
        case .menuNenhum: return "No NTFS disk connected"
        case .menuLivres: return "%@ free of %@"
        case .menuAbrirFinder: return "Show in Finder"
        case .menuEjetar: return "Eject"
        case .menuSoLeitura: return "read-only — %@"
        case .menuNaoMontado: return "(not mounted)"
        case .menuMontar: return "Mount"
        case .menuGerenciador: return "Disk Manager…"
        case .menuPreferencias: return "Preferences…"
        case .menuSair: return "Quit NTFS Oficial"
        case .motivoHibernado: return "Windows hibernated"
        case .motivoCacheWindows: return "Windows Fast Startup"
        case .motivoSujo: return "unplugged without ejecting"
        case .motivoOutroDriver: return "other driver / NTFS Oficial turned off"
        case .janelaTitulo: return "Disk Manager"
        case .listaGravacao: return "read/write"
        case .listaSoLeitura: return "read-only"
        case .listaNaoMontado: return "not mounted"
        case .semDiscos: return "No NTFS disk connected"
        case .detNaoMontado: return "Not mounted"
        case .seloGravacao: return "Read and write"
        case .seloSoLeitura: return "Read-only"
        case .seloSoLeituraMotivo: return "Read-only — %@"
        case .usados: return "%@ used"
        case .livres: return "%@ free"
        case .campoSistema: return "File system"
        case .campoIdentificador: return "Identifier"
        case .campoModoAcesso: return "Access mode"
        case .campoTipoParticao: return "Partition type"
        case .campoEjetavel: return "Ejectable"
        case .campoDiscoInteiro: return "Whole disk"
        case .modoRapido: return "fast (raw)"
        case .modoPadrao: return "standard (block)"
        case .sim: return "Yes"
        case .nao: return "No"
        case .sistemaOficial: return "NTFS (NTFS Oficial)"
        case .sistemaApple: return "NTFS (Apple, read-only)"
        case .botMontar: return "Mount"
        case .botDesmontar: return "Unmount"
        case .botEjetar: return "Eject"
        case .botVerificar: return "Verify disk"
        case .botReparar: return "Repair…"
        case .botFormatar: return "Format…"
        case .opMontando: return "Mounting…"
        case .opDesmontando: return "Unmounting…"
        case .opEjetando: return "Ejecting…"
        case .opVerificando: return "Verifying… (wait, it may ask for the password)"
        case .opReparando: return "Repairing…"
        case .opFormatando: return "Formatting…"
        case .ok: return "OK"
        case .cancelar: return "Cancel"
        case .falhouGenerico: return "Failed: %@"
        case .ejetarFalhouTitulo: return "Could not eject “%@”"
        case .ejetarFalhouTexto: return "%@\n\nThere are probably open files on the disk. Close the programs using it, or force the eject (data not yet written may be lost)."
        case .forcarEjecao: return "Force eject"
        case .desmontarFalhouTitulo: return "Could not unmount “%@”"
        case .desmontarFalhouTexto: return "%@\n\nThere are probably open files on the disk. Close the programs using it, or force the unmount (data not yet written may be lost)."
        case .forcarDesmontagem: return "Force unmount"
        case .montarFalhouTitulo: return "Could not mount “%@”"
        case .verificarTitulo: return "Verification of “%@”"
        case .verLimpo: return "The disk is clean and can be mounted read/write."
        case .verHibernado: return "The disk is hibernated by Windows (or Fast Startup is on). It only mounts read-only. To write: in Windows, turn off Fast Startup and use Shut down (not Hibernate)."
        case .verCacheWindows: return "Windows was shut down with Fast Startup and kept changes to this disk in its cache (journal version 2.0). The disk only mounts read-only, because writing now could lose data. To write: in Windows, use Restart (not Shut down) to come to the Mac, or turn off Fast Startup (powercfg /h off) and use Shut down."
        case .verSujo: return "The disk was not unplugged properly (pending Windows journal). Use Repair: NTFS Oficial replays the changes Windows had already committed. If that is not possible, run “chkdsk /f” in Windows."
        case .verEstrutura: return "The journal is fine, but ntfsfix -n found problems in the disk structure (boot sector, $MFT or $MFTMirr). See the details below; Repair tries to fix them."
        case .verErro: return "The verification ended with code %d. See the details below."
        case .verNaoRemontou: return "The disk did not mount again by itself: use Mount."
        case .repararConfirmaTitulo: return "Repair “%@”?"
        case .repararConfirmaTexto: return "The disk will be unmounted and ntfsrecover replays the Windows journal (the changes it had already committed but not written). Then ntfsfix checks the structure and leaves the disk marked for Windows to run chkdsk on its next use, and the disk is mounted again. Asks for the Mac password.\n\nThis is not a full chkdsk: for serious damage, use “chkdsk /f” in Windows."
        case .repararBotao: return "Repair"
        case .repararOk: return "Repair finished."
        case .repararFalha: return "The repair ended with an error. For serious damage, use “chkdsk /f” in Windows."
        case .repararHibernado: return "Windows is hibernated on this disk. Nothing was changed. In Windows, turn off Fast Startup and use Shut down (not Hibernate)."
        case .repararReplayFalhou: return "The Windows journal could not be replayed (or it is in the Fast Startup cache). Nothing was changed. Connect the disk to Windows and run “chkdsk /f”."
        case .senhaCancelada: return "Operation cancelled (no password given)."
        case .formatarTitulo: return "Format “%@”?"
        case .formatarTexto: return "Everything on the disk will be erased. This cannot be undone."
        case .formatarNome: return "Name"
        case .formatarFormato: return "Format"
        case .fmtNTFS: return "NTFS (Windows and Mac)"
        case .fmtExFAT: return "exFAT"
        case .fmtFAT32: return "FAT32 (MS-DOS)"
        case .dicaNTFS: return "Up to 128 characters."
        case .dicaExFAT: return "Up to 11 characters, none of \" * / : < > ? \\ |"
        case .dicaFAT32: return "Up to 11 characters, unaccented capitals only, none of \" * / : < > ? \\ |"
        case .formatarEntendo: return "I understand all files on “%@” will be erased"
        case .formatarApagar: return "Erase and format"
        case .formatarOk: return "“%@” was formatted."
        case .problemaVazio: return "Type a name."
        case .problemaLongo: return "Name too long (maximum %d)."
        case .problemaCaractere: return "Character not allowed: %@"
        case .problemaMaiuscula: return "FAT32 accepts only unaccented capital letters."
        case .avisoDriverTitulo: return "Another NTFS driver is installed"
        case .avisoDriverTexto: return "Found: %@.\n\nTwo NTFS drivers at the same time fight over the disk and can cause errors or data loss. Uninstall the other driver."
        case .drvTuxera: return "Tuxera NTFS"
        case .drvParagon: return "Paragon NTFS"
        case .drvMacFuse: return "ntfs-3g with macFUSE"
        case .prefMontarGravacao: return "Mount NTFS disks read/write"
        case .prefModoRapido: return "Fast mode"
        case .prefModoRapidoDesc: return "Direct disk access for better performance."
        case .prefCache: return "Write with cache"
        case .prefCacheDesc: return "Writes in the background: faster, but always eject before unplugging."
        case .prefSFM: return "Mac names that Windows rejects"
        case .prefSFMDesc: return "Allows names with : * ? \" < > | stored as special characters that Windows displays differently (like Tuxera). When off, those names are refused."
        case .prefReparo: return "Auto-recover a disk unplugged without ejecting"
        case .prefReparoDesc: return "Replays the Windows journal (the changes it had already committed) before mounting read/write, like Tuxera. If that fails, the disk mounts read-only. On by default."
        case .prefXattr: return "Mac tags and metadata"
        case .xattrTudo: return "Everything (recommended)"
        case .xattrEssencial: return "Essentials only"
        case .xattrNenhum: return "Off"
        case .prefLogin: return "Open NTFS Oficial at login"
        case .prefAplicar: return "Apply changes"
        case .prefRodape: return "Changing these options asks for the Mac password. They apply to the next disk mounted."
        case .prefVersao: return "Version %@"
        case .prefAplicadoOk: return "Preferences saved."
        case .prefLoginErro: return "Could not change open at login: %@"
        case .lateralDispositivos: return "DEVICES"
        case .lateralAjustes: return "Settings"
        case .lateralVersao: return "NTFS Oficial %@"
        case .armazenamento: return "Storage"
        case .pctUsado: return "%d%% used"
        case .colCapacidade: return "Capacity"
        case .colConexao: return "Connection"
        case .colAcesso: return "Access"
        case .detTecnicosTitulo: return "Technical details"
        case .detTecnicosSub: return "Identifier, mount point and partition."
        case .campoPontoMontagem: return "Mount point"
        case .campoModelo: return "Model"
        case .manTitulo: return "Maintenance"
        case .manSub: return "Check and repair possible problems on the disk."
        case .manOutras: return "More actions"
        case .ajTitulo: return "Settings"
        case .ajSubtitulo: return "Configure how your disks are mounted."
        case .ajGeral: return "General"
        case .ajGeralSub: return "App language and behavior."
        case .ajMontagem: return "Mounting"
        case .ajMontagemSub: return "How your NTFS disks are mounted."
        case .ajDesempenho: return "Performance"
        case .ajDesempenhoSub: return "Settings for better performance."
        case .ajAvancado: return "Advanced"
        case .ajAvancadoSub: return "Additional features and maintenance."
        case .ajSobre: return "About"
        case .ajSobreDescricao: return "NTFS driver for macOS, without macFUSE."
        case .ajLoginDesc: return "Starts the app automatically when you log in to the Mac."
        case .ajMontarDesc: return "Allows reading and writing on NTFS disks in macOS."
        case .ajXattrDesc: return "Sets which macOS metadata is saved on NTFS disks."
        case .ajAvisoProximo: return "Changes apply to the next disk mounted."
        }
    }
}
