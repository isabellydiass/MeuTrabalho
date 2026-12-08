import AppKit
import SwiftUI
import UniformTypeIdentifiers
import MeuTrabalhoCore

struct ViewConfirmation {
    let title: String
    let message: String
    let actionTitle: String
    var destructive = true
    let action: () -> Void
}

extension View {
    func workConfirmation(_ value: Binding<ViewConfirmation?>) -> some View {
        alert(value.wrappedValue?.title ?? "Confirmar", isPresented: Binding(
            get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } }
        ), presenting: value.wrappedValue) { item in
            Button("Cancelar", role: .cancel) { value.wrappedValue = nil }
                .keyboardShortcut(.defaultAction)
            Button(item.actionTitle, role: item.destructive ? .destructive : nil) {
                value.wrappedValue = nil
                item.action()
            }
        } message: { item in Text(item.message) }
    }
}

struct WorkErrorBanner: View {
    @EnvironmentObject var model: AppModel
    var retry: (() -> Void)? = nil

    var body: some View {
        if let message = model.errorMessage {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.red)
                Text(message).font(.callout).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                if let retry { Button("Tentar novamente", action: retry) }
                Button { model.clearError() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain).help("Fechar aviso").accessibilityLabel("Fechar aviso")
            }
            .padding(12)
            .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.red.opacity(0.18)))
        }
    }
}

struct NameEntrySheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let message: String
    let actionTitle: String
    let save: (String) -> Bool
    @State private var name: String
    @FocusState private var focused: Bool

    init(title: String, message: String, initialName: String = "", actionTitle: String = "Salvar", save: @escaping (String) -> Bool) {
        self.title = title; self.message = message; self.actionTitle = actionTitle; self.save = save
        _name = State(initialValue: initialName)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(title).font(.title2.weight(.semibold))
            Text(message).foregroundStyle(.secondary)
            TextField("Nome", text: $name).textFieldStyle(.roundedBorder).focused($focused)
                .onSubmit(submit)
            WorkErrorBanner()
            HStack {
                Spacer()
                Button("Cancelar") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(actionTitle, action: submit).buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(24).frame(width: 420)
        .onAppear { focused = true }
    }

    private func submit() {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        if save(name) { dismiss() }
    }
}

struct ColumnEntrySheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let projectID: String
    let existing: WorkColumn?
    @State private var name: String
    @State private var completed: Bool
    @FocusState private var focused: Bool

    init(projectID: String, existing: WorkColumn?) {
        self.projectID = projectID; self.existing = existing
        _name = State(initialValue: existing?.name ?? "")
        _completed = State(initialValue: existing?.isCompleted ?? false)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(existing == nil ? "Nova coluna" : "Editar coluna").font(.title2.weight(.semibold))
            TextField("Nome da coluna", text: $name).textFieldStyle(.roundedBorder).focused($focused)
            Toggle("Esta coluna representa tarefas concluídas", isOn: $completed)
            Text("As tarefas nesta coluna deixam de aparecer como atrasadas.").font(.caption).foregroundStyle(.secondary)
            WorkErrorBanner()
            HStack {
                Spacer()
                Button("Cancelar") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Salvar", action: submit).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(24).frame(width: 440).onAppear { focused = true }
    }

    private func submit() {
        if var column = existing {
            column.name = name; column.isCompleted = completed
            if model.updateColumn(column) { dismiss() }
        } else if model.createColumn(projectID: projectID, name: name, isCompleted: completed) != nil { dismiss() }
    }
}

@MainActor enum ViewImagePicker {
    static func choose() -> [URL] {
        let panel = NSOpenPanel()
        panel.title = "Adicionar imagens"
        panel.message = "As imagens serão copiadas para os dados do aplicativo."
        panel.allowedContentTypes = [.png, .jpeg, .heic]
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true; panel.canChooseDirectories = false
        return panel.runModal() == .OK ? panel.urls : []
    }

    static func reveal(_ url: URL) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
}
