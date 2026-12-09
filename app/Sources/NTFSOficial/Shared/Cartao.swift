import SwiftUI

/// "Card" look (Manager and Settings): system control background + thin border.
/// Uses only system colors, so it works in light and dark modes.
private struct EstiloCartao: ViewModifier {
    func body(content: Content) -> some View {
        let forma = RoundedRectangle(cornerRadius: Config.raioCartao, style: .continuous)
        content
            .background(Color(nsColor: .controlBackgroundColor), in: forma)
            .clipShape(forma)
            .overlay(forma.strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
    }
}

extension View {
    func cartao() -> some View { modifier(EstiloCartao()) }
}

/// Colored brand symbol (Contents/Resources). Without the file (e.g. `swift run`), it falls back to an SF Symbol.
struct SimboloMarca: View {
    let tamanho: CGFloat

    var body: some View {
        if let imagem = NSImage(named: Config.recursoSimbolo) {
            Image(nsImage: imagem).resizable().scaledToFit().frame(width: tamanho, height: tamanho)
        } else {
            Image(systemName: Config.iconeNormal).resizable().scaledToFit()
                .foregroundStyle(Color.accentColor).frame(width: tamanho, height: tamanho)
        }
    }
}
