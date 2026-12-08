import SwiftUI
import AppKit
import MeuTrabalhoCore

struct CardEditor: View {
    @EnvironmentObject var model: AppModel
    let onClose: () -> Void
    @State private var draft: WorkCard
    @State private var lastSaved: WorkCard
    @State private var labelsText: String
    @State private var saveFailed = false
    @State private var checkTitle = ""
    @State private var commentText = ""
    @State private var commentImages: [URL] = []
    @State private var confirmation: ViewConfirmation?
    @State private var editingCheck: CheckItem?
    @State private var editingComment: WorkComment?

    init(card: WorkCard, onClose: @escaping () -> Void) {
        self.onClose = onClose
        _draft = State(initialValue: card); _lastSaved = State(initialValue: card)
        _labelsText = State(initialValue: card.labels.joined(separator: ", "))
    }

    private var detail: CardDetail? { model.detail?.card.id == draft.id ? model.detail : nil }
    private var archived: Bool { detail?.card.isArchived ?? draft.isArchived }
    private var hasPendingComment: Bool { !commentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !commentImages.isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            header
            if model.errorMessage != nil { WorkErrorBanner(retry: saveFailed ? retrySave : nil).padding(.horizontal, 24).padding(.top, 12) }
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if archived { archivedNotice }
                    metadata.disabled(archived)
                    checklist
                    CardImageSection(cardID: draft.id, attachments: (detail?.attachments ?? []).filter { $0.commentID == nil }, readOnly: archived)
                    comments
                }.padding(24)
            }
            Divider()
            footer
        }
        .frame(minWidth: 720, idealWidth: 820, minHeight: 640, idealHeight: 760)
        .interactiveDismissDisabled(hasPendingComment || saveFailed)
        .workConfirmation($confirmation)
        .sheet(item: $editingCheck) { item in
            NameEntrySheet(title: "Editar item", message: "Uma etapa de cada vez.", initialName: item.title) { title in
                var updated = item; updated.title = title
                return model.updateCheck(updated)
            }.environmentObject(model)
        }
        .sheet(item: $editingComment) { comment in
            CommentEditSheet(comment: comment, otherPending: hasPendingComment) { updatePendingFlag() }.environmentObject(model)
        }
        .onChange(of: draft) { _, value in
            if value != lastSaved {
                let saved = model.saveCard(value)
                saveFailed = !saved
                if saved { lastSaved = value }
            }
        }
        .onChange(of: labelsText) { _, value in draft.labels = value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty } }
        .onChange(of: commentText) { _, _ in updatePendingFlag() }
        .onChange(of: commentImages) { _, _ in updatePendingFlag() }
        .onDisappear { model.hasUnsentComment = false }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "rectangle.and.pencil.and.ellipsis").foregroundStyle(.green)
            VStack(alignment: .leading, spacing: 3) {
                Text(model.projectName(for: draft)).font(.headline)
                Text(archived ? "Tarefa arquivada" : "Detalhes da tarefa").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Menu {
                Button(archived ? "Restaurar tarefa" : "Arquivar tarefa") { requestArchive() }
                Divider()
                Button("Excluir definitivamente…", role: .destructive) { requestDelete() }
            } label: { Image(systemName: "ellipsis.circle") }.menuStyle(.borderlessButton).frame(width: 28).accessibilityLabel("Mais ações da tarefa")
            Button("Fechar", action: requestClose).keyboardShortcut(.cancelAction)
        }.padding(.horizontal, 24).padding(.vertical, 18)
            .background(.bar)
    }

    private var footer: some View {
        HStack {
            if saveFailed {
                Label("Alterações não salvas", systemImage: "exclamationmark.circle").foregroundStyle(.orange)
                Button("Tentar novamente", action: retrySave)
            } else {
                Label("Salvo neste Mac", systemImage: "checkmark.circle").foregroundStyle(.secondary)
            }
            Spacer()
            Text("Criada em \(draft.createdAt.formatted(date: .abbreviated, time: .omitted))").foregroundStyle(.tertiary)
        }.font(.caption).padding(.horizontal, 24).padding(.vertical, 12)
    }

    private var archivedNotice: some View {
        HStack {
            Label("Esta tarefa está arquivada.", systemImage: "archivebox").foregroundStyle(.secondary)
            Spacer()
            Button("Restaurar") { _ = model.archiveCard(id: draft.id, archived: false) }
        }.padding(12).background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 9))
    }

    private var metadata: some View {
        VStack(alignment: .leading, spacing: 18) {
            TextField("Título da tarefa", text: $draft.title, axis: .vertical)
                .font(.title2.weight(.semibold)).textFieldStyle(.plain).lineLimit(1...3)
                .accessibilityLabel("Título da tarefa")
            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 7) {
                    Text("Coluna").font(.caption).foregroundStyle(.secondary)
                    Picker("Coluna", selection: $draft.columnID) {
                        ForEach(model.columns(for: draft.projectID)) { column in Text(column.name).tag(column.id) }
                    }.labelsHidden().frame(maxWidth: .infinity)
                }
                VStack(alignment: .leading, spacing: 7) {
                    Toggle("Prazo", isOn: dueEnabled).toggleStyle(.checkbox)
                    if draft.dueDate != nil { DatePicker("Prazo", selection: dueBinding, displayedComponents: .date).labelsHidden() }
                }.frame(minWidth: 180, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 7) {
                Text("Etiquetas").font(.caption).foregroundStyle(.secondary)
                TextField("Separe por vírgulas", text: $labelsText).textFieldStyle(.roundedBorder).accessibilityLabel("Etiquetas")
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Descrição").font(.headline)
                TextEditor(text: $draft.body).font(.body).scrollContentBackground(.hidden)
                    .frame(minHeight: 120, maxHeight: 220).padding(8)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.1)))
                    .accessibilityLabel("Descrição da tarefa")
            }
        }
    }

    private var dueEnabled: Binding<Bool> {
        Binding(get: { draft.dueDate != nil }, set: { draft.dueDate = $0 ? Calendar.current.startOfDay(for: Date()) : nil })
    }
    private var dueBinding: Binding<Date> {
        Binding(get: { draft.dueDate ?? Date() }, set: { draft.dueDate = Calendar.current.startOfDay(for: $0) })
    }

    private var checklist: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeading("Checklist", symbol: "checklist")
            if let items = detail?.checklist, !items.isEmpty {
                let done = items.filter(\.isCompleted).count
                HStack {
                    ProgressView(value: Double(done), total: Double(items.count)).tint(.green)
                    Text("\(done)/\(items.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                ForEach(items) { item in checklistRow(item) }
            } else { Text("Divida a tarefa em passos menores.").font(.callout).foregroundStyle(.secondary) }
            if !archived {
                HStack {
                    TextField("Adicionar um item", text: $checkTitle).textFieldStyle(.roundedBorder).onSubmit(addCheck)
                    Button("Adicionar", action: addCheck).disabled(checkTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func checklistRow(_ item: CheckItem) -> some View {
        HStack(spacing: 8) {
            Toggle(isOn: Binding(get: { item.isCompleted }, set: { checked in var updated = item; updated.isCompleted = checked; _ = model.updateCheck(updated) })) {
                Text(item.title).strikethrough(item.isCompleted).foregroundStyle(item.isCompleted ? .secondary : .primary)
            }.toggleStyle(.checkbox).disabled(archived)
            Spacer(minLength: 8)
            if !archived {
                Menu {
                    Button("Editar item…") { editingCheck = item }
                    Button("Excluir item…", role: .destructive) {
                        confirmation = ViewConfirmation(title: "Excluir item do checklist?", message: "“\(item.title)” será removido.", actionTitle: "Excluir item") { _ = model.deleteCheck(id: item.id) }
                    }
                } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).frame(width: 22).accessibilityLabel("Opções do item \(item.title)")
            }
        }.padding(.vertical, 3)
    }

    private func addCheck() {
        guard !checkTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        if model.addCheck(cardID: draft.id, title: checkTitle) { checkTitle = "" }
    }

    private var comments: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionHeading("Comentários", symbol: "bubble.left.and.bubble.right")
            if let comments = detail?.comments, !comments.isEmpty {
                ForEach(comments) { comment in commentRow(comment) }
            } else { Text("Anote decisões, referências e atualizações.").font(.callout).foregroundStyle(.secondary) }
            if !archived { composer }
        }
    }

    private func commentRow(_ comment: WorkComment) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(comment.createdAt.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                if comment.updatedAt > comment.createdAt { Text("Editado").font(.caption2).foregroundStyle(.tertiary) }
                Spacer()
                if !archived {
                    Menu {
                        Button("Editar comentário…") { editingComment = comment }
                        Button("Excluir comentário…", role: .destructive) {
                            confirmation = ViewConfirmation(title: "Excluir comentário?", message: "O comentário e suas imagens serão removidos permanentemente.", actionTitle: "Excluir comentário") { _ = model.deleteComment(id: comment.id) }
                        }
                    } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).frame(width: 22).accessibilityLabel("Opções do comentário")
                }
            }
            if !comment.body.isEmpty { Text(comment.body).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
            AttachmentGrid(attachments: (detail?.attachments ?? []).filter { $0.commentID == comment.id }, readOnly: archived)
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextEditor(text: $commentText).font(.body).scrollContentBackground(.hidden)
                .frame(minHeight: 90, maxHeight: 160).padding(8)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.1)))
                .accessibilityLabel("Novo comentário")
            if !commentImages.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(commentImages, id: \.self) { url in
                            HStack(spacing: 6) {
                                Image(systemName: "photo")
                                Text(url.lastPathComponent).lineLimit(1)
                                Button { commentImages.removeAll { $0 == url } } label: { Image(systemName: "xmark.circle.fill") }
                                    .buttonStyle(.plain).accessibilityLabel("Remover imagem \(url.lastPathComponent) do comentário")
                            }.font(.caption).padding(8).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 7))
                        }
                    }
                }
            }
            HStack {
                Button { appendCommentImages(ViewImagePicker.choose()) } label: { Label("Adicionar imagens", systemImage: "photo.badge.plus") }
                Text("Você também pode soltar imagens aqui.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Adicionar comentário", action: sendComment).buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return, modifiers: .command).disabled(!hasPendingComment)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in appendCommentImages(urls); return !urls.isEmpty }
    }

    private func sectionHeading(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol).font(.headline)
    }

    private func appendCommentImages(_ urls: [URL]) {
        for url in urls where url.isFileURL && !commentImages.contains(url) { commentImages.append(url) }
        updatePendingFlag()
    }

    private func sendComment() {
        if model.addComment(cardID: draft.id, body: commentText, imageURLs: commentImages) {
            commentText = ""; commentImages = []; updatePendingFlag()
        }
    }

    private func updatePendingFlag() { model.hasUnsentComment = hasPendingComment }
    private func retrySave() { if model.saveCard(draft) { lastSaved = draft; saveFailed = false } else { saveFailed = true } }
    private func flushBeforeClosing() -> Bool {
        if draft != lastSaved || saveFailed { retrySave(); if saveFailed { return false } }
        guard model.flushPendingEdits() else { saveFailed = true; return false }
        return true
    }

    private func requestClose() {
        guard flushBeforeClosing() else { return }
        if hasPendingComment {
            confirmation = ViewConfirmation(title: "Descartar comentário não adicionado?", message: "O texto e as imagens selecionadas ainda não foram adicionados. As alterações já salvas na tarefa serão mantidas.", actionTitle: "Descartar e fechar") { model.hasUnsentComment = false; onClose() }
        } else { model.hasUnsentComment = false; onClose() }
    }

    private func requestArchive() {
        guard flushBeforeClosing() else { return }
        let perform = {
            if model.archiveCard(id: draft.id, archived: !archived) { model.hasUnsentComment = false; onClose() }
        }
        if hasPendingComment {
            confirmation = ViewConfirmation(title: "Descartar comentário e arquivar?", message: "Há um comentário e imagens ainda não adicionados. Eles serão descartados se você continuar.", actionTitle: archived ? "Restaurar e descartar" : "Arquivar e descartar", destructive: false, action: perform)
        } else { perform() }
    }

    private func requestDelete() {
        confirmation = ViewConfirmation(title: "Excluir tarefa definitivamente?", message: "A tarefa, checklist, comentários e imagens serão removidos.\(hasPendingComment ? " O comentário ainda não adicionado também será descartado." : "")", actionTitle: "Excluir tarefa") {
            if model.deleteCard(id: draft.id) { model.hasUnsentComment = false; onClose() }
        }
    }
}

private struct CommentEditSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let comment: WorkComment
    let otherPending: Bool
    let finish: () -> Void
    @State private var bodyText: String

    init(comment: WorkComment, otherPending: Bool, finish: @escaping () -> Void) {
        self.comment = comment; self.otherPending = otherPending; self.finish = finish
        _bodyText = State(initialValue: comment.body)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Editar comentário").font(.title2.weight(.semibold))
            TextEditor(text: $bodyText).font(.body).frame(minHeight: 150).accessibilityLabel("Texto do comentário")
            WorkErrorBanner()
            HStack {
                Spacer()
                Button("Cancelar") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Salvar") { if model.updateComment(id: comment.id, body: bodyText) { dismiss() } }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width: 520)
            .onChange(of: bodyText) { _, value in model.hasUnsentComment = otherPending || value != comment.body }
            .onDisappear { finish() }
    }
}
