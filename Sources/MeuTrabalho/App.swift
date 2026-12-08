import SwiftUI
import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: AppModel?
    private var windowGuard: WindowCloseCoordinator?
    func installWindowGuard() {
        guard windowGuard == nil, let model,
              let window = NSApplication.shared.windows.first(where: { $0.identifier?.rawValue == "main" }) else { return }
        let guardDelegate = WindowCloseCoordinator(model: model)
        guardDelegate.install(on: window)
        windowGuard = guardDelegate
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model else { return .terminateNow }
        return confirmLeavingApp(model) ? .terminateNow : .terminateCancel
    }
}

@main
struct MeuTrabalhoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model: AppModel
    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let name = (Bundle.main.bundleIdentifier ?? "").hasSuffix(".qa") ? "MeuTrabalho-QA" : "MeuTrabalho"
        _model = StateObject(wrappedValue: AppModel(dataDirectory: support.appendingPathComponent(name, isDirectory: true)))
    }
    var body: some Scene {
        Window("Meu Trabalho", id: "main") {
            AppRootView()
                .environmentObject(model)
                .tint(.green)
                .onAppear {
                    delegate.model = model
                    DispatchQueue.main.async { delegate.installWindowGuard() }
                    NSApplication.shared.activate(ignoringOtherApps: true)
                }
        }
        .defaultSize(width: 1240, height: 800)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Nova tarefa") {
                    if let project = model.selectedProject { model.createCard(projectID: project.id, columnID: nil) }
                }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(model.selectedProject == nil || model.editingCardID != nil || model.startupError != nil)
                Button("Novo projeto…") { NotificationCenter.default.post(name: Notification.Name("MeuTrabalhoNewProject"), object: nil) }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                    .disabled(model.editingCardID != nil || model.startupError != nil)
            }
            CommandGroup(after: .textEditing) {
                Button("Buscar tarefas") { NotificationCenter.default.post(name: Notification.Name("MeuTrabalhoFocusSearch"), object: nil) }
                    .keyboardShortcut("f", modifiers: .command)
                    .disabled(model.editingCardID != nil)
            }
            CommandGroup(after: .saveItem) {
                Button("Mostrar pasta de dados") { model.showDataFolder() }
                Button("Recarregar dados") { model.reload() }
                    .disabled(model.editingCardID != nil)
            }
        }
    }
}
