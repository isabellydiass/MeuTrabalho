import AppKit
import SwiftUI

@MainActor
func confirmLeavingApp(_ model: AppModel) -> Bool {
    var discardEdits = false
    if !model.flushPendingEdits() {
        let alert = NSAlert()
        alert.messageText = "Há alterações que não foram salvas"
        alert.informativeText = "Não foi possível gravar no banco local. Volte ao aplicativo para tentar novamente ou saia descartando apenas as alterações pendentes."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Voltar ao aplicativo")
        alert.addButton(withTitle: "Sair sem salvar")
        guard alert.runModal() == .alertSecondButtonReturn else { return false }
        discardEdits = true
    }
    if model.hasUnsentComment {
        let alert = NSAlert()
        alert.messageText = "Você tem um comentário não adicionado"
        alert.informativeText = "O comentário e as imagens ainda não enviados serão descartados ao sair. As alterações já salvas nos cards serão mantidas."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Voltar ao comentário")
        alert.addButton(withTitle: "Sair e descartar")
        guard alert.runModal() == .alertSecondButtonReturn else { return false }
    }
    if discardEdits { model.discardPendingCardEdits() }
    model.hasUnsentComment = false
    return true
}

// Observe the window through its delegate, without inserting any view in the content.
@MainActor
final class WindowCloseCoordinator: NSObject, NSWindowDelegate {
        weak var model: AppModel?
        weak var window: NSWindow?
        var previous: NSWindowDelegate?
        init(model: AppModel) { self.model = model }
        func install(on window: NSWindow) {
            guard window.delegate !== self else { return }
            previous = window.delegate
            self.window = window
            window.delegate = self
        }
        func restore() {
            if let window, window.delegate === self { window.delegate = previous }
            previous = nil
        }
        func windowShouldClose(_ sender: NSWindow) -> Bool {
            guard let model else { return previous?.windowShouldClose?(sender) ?? true }
            guard confirmLeavingApp(model) else { return false }
            return previous?.windowShouldClose?(sender) ?? true
        }
        override func responds(to selector: Selector!) -> Bool {
            super.responds(to: selector) || (previous?.responds(to: selector) ?? false)
        }
        override func forwardingTarget(for selector: Selector!) -> Any? {
            if previous?.responds(to: selector) == true { return previous }
            return super.forwardingTarget(for: selector)
        }
    }
