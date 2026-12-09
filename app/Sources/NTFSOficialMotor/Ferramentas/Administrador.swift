import Foundation

public enum ErroAdministrador: Error, LocalizedError, Equatable {
    case cancelado
    case falha(String)

    public var errorDescription: String? {
        switch self {
        case .cancelado: return "Cancelled by the user."
        case .falha(let texto): return texto
        }
    }
}

/// Runs a shell command as administrator through the standard macOS password prompt
/// (`do shell script … with administrator privileges`), with no permanent privileged service.
public enum Administrador {
    /// Quotes an argument with single quotes for the shell: `a'b` becomes `'a'\''b'`.
    public static func citar(_ argumento: String) -> String {
        "'" + argumento.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Builds a command line with all the arguments quoted.
    public static func montarComando(_ argumentos: [String]) -> String {
        argumentos.map(citar).joined(separator: " ")
    }

    /// Escapes text to go inside an AppleScript double-quoted string.
    public static func escaparAppleScript(_ texto: String) -> String {
        texto.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    /// The full AppleScript. `exec 2>&1;` merges the error into the output (`do shell script` only returns the output).
    public static func scriptAppleScript(comando: String) -> String {
        "do shell script \"" + escaparAppleScript("exec 2>&1; " + comando) + "\" with administrator privileges"
    }

    /// Runs and returns the output. Must run on the main thread (NSAppleScript is not thread-safe);
    /// the password prompt belongs to another process, but the app's interface stays frozen while it is open.
    @MainActor
    public static func executar(_ comando: String) throws -> String {
        guard let script = NSAppleScript(source: scriptAppleScript(comando: comando)) else {
            throw ErroAdministrador.falha("Could not build the AppleScript.")
        }
        var erro: NSDictionary?
        let resultado = script.executeAndReturnError(&erro)
        if let erro {
            let numero = (erro[NSAppleScript.errorNumber] as? Int) ?? 0
            if numero == -128 { throw ErroAdministrador.cancelado }
            let mensagem = (erro[NSAppleScript.errorMessage] as? String) ?? "Error \(numero)"
            throw ErroAdministrador.falha(mensagem)
        }
        return resultado.stringValue ?? ""
    }
}
