import Foundation
import AppKit
import Combine
import MeuTrabalhoCore
import MeuTrabalhoImages

enum SidebarItem: Hashable {
    case project(String)
    case archive
}

@MainActor
final class AppModel: ObservableObject {
    @Published var snapshot = WorkSnapshot(projects: [], columns: [], cards: [])
    @Published var selection: SidebarItem?
    @Published var searchText = ""
    @Published var detail: CardDetail?
    @Published var editingCardID: String?
    @Published var errorMessage: String?
    @Published var startupError: String?
    @Published var hasUnsentComment = false
    let dataDirectory: URL
    private var database: LocalStore?
    private var images: ImageStore?
    private var pendingCardEdits: [String: WorkCard] = [:]

    init(dataDirectory: URL) {
        self.dataDirectory = dataDirectory
        reload()
    }

    var selectedProject: WorkProject? {
        guard case let .project(id) = selection else { return nil }
        return snapshot.projects.first { $0.id == id }
    }
    var isSearching: Bool { !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var currentColumns: [WorkColumn] { selectedProject.map { columns(for: $0.id) } ?? [] }
    var hasPendingCardEdits: Bool { !pendingCardEdits.isEmpty }
    var visibleCards: [WorkCard] {
        let archived = selection == .archive
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return snapshot.cards.filter { card in
            guard card.isArchived == archived else { return false }
            if !isSearching && !archived && card.projectID != selectedProject?.id { return false }
            if isSearching {
                let text = ([card.title, card.body] + card.labels).joined(separator: " ")
                return text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            }
            return true
        }.sorted { lhs, rhs in
            if isSearching || archived { return lhs.updatedAt > rhs.updatedAt }
            return lhs.position == rhs.position ? lhs.createdAt < rhs.createdAt : lhs.position < rhs.position
        }
    }

    func columns(for projectID: String) -> [WorkColumn] {
        snapshot.columns.filter { $0.projectID == projectID }.sorted { $0.position < $1.position }
    }
    func cards(in columnID: String) -> [WorkCard] { visibleCards.filter { $0.columnID == columnID } }
    func projectName(for card: WorkCard) -> String { snapshot.projects.first { $0.id == card.projectID }?.name ?? "Projeto" }
    func columnName(for card: WorkCard) -> String { snapshot.columns.first { $0.id == card.columnID }?.name ?? "Coluna" }
    func isOverdue(_ card: WorkCard) -> Bool {
        guard !card.isArchived, let date = card.dueDate else { return false }
        return date < Calendar.current.startOfDay(for: Date()) && !(snapshot.columns.first { $0.id == card.columnID }?.isCompleted ?? false)
    }
    func attachmentURL(_ attachment: CardAttachment) -> URL? { images?.url(for: attachment) }
    func thumbnail(_ attachment: CardAttachment) -> NSImage? { images?.thumbnail(for: attachment) }
    func clearError() { errorMessage = nil }
    func showDataFolder() { NSWorkspace.shared.open(dataDirectory) }

    func reload() {
        do {
            if database == nil { database = try LocalStore(directory: dataDirectory) }
            if images == nil { images = try ImageStore(dataDirectory: dataDirectory) }
            try refresh()
            startupError = nil
        } catch {
            errorMessage = error.localizedDescription
            startupError = error.localizedDescription
        }
    }

    private func refresh() throws {
        guard let database else { throw WorkError.message("O banco local não está disponível.") }
        snapshot = try database.snapshot()
        if case let .project(id) = selection, !snapshot.projects.contains(where: { $0.id == id }) { selection = nil }
        if selection == nil, let first = snapshot.projects.first { selection = .project(first.id) }
        if let id = editingCardID {
            if snapshot.cards.contains(where: { $0.id == id }) {
                var fresh = try database.detail(cardID: id)
                if let pending = pendingCardEdits[id] { fresh.card = pending }
                detail = fresh
            } else {
                detail = nil; editingCardID = nil; hasUnsentComment = false
                pendingCardEdits.removeValue(forKey: id)
            }
        }
    }

    @discardableResult
    private func perform(_ action: (LocalStore) throws -> Void) -> Bool {
        guard let database else {
            errorMessage = startupError ?? "O banco local não está disponível. Tente abrir o app novamente."
            return false
        }
        do {
            try action(database)
            errorMessage = nil
            do { try refresh() }
            catch { errorMessage = "A alteração foi salva, mas a tela não pôde ser atualizada: \(error.localizedDescription)" }
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    private func create<T>(_ action: (LocalStore) throws -> T) -> T? {
        var value: T?
        let success = perform { value = try action($0) }
        return success ? value : nil
    }

    @discardableResult
    func createProject(name: String) -> WorkProject? {
        let project = create { try $0.createProject(name: name) }
        if let project { selection = .project(project.id); searchText = "" }
        return project
    }
    @discardableResult
    func renameProject(id: String, name: String) -> Bool { perform { try $0.renameProject(id: id, name: name) } }
    @discardableResult
    func deleteProject(id: String) -> Bool {
        var files: [CardAttachment] = []
        let success = perform { database in
            files = try database.attachments(projectID: id)
            try database.deleteProject(id: id)
        }
        if success { removeFiles(files); pendingCardEdits = pendingCardEdits.filter { $0.value.projectID != id } }
        return success
    }
    @discardableResult
    func createColumn(projectID: String, name: String, isCompleted: Bool) -> WorkColumn? {
        create { try $0.createColumn(projectID: projectID, name: name, isCompleted: isCompleted) }
    }
    @discardableResult
    func updateColumn(_ column: WorkColumn) -> Bool { perform { try $0.updateColumn(column) } }
    @discardableResult
    func deleteColumn(id: String) -> Bool { perform { try $0.deleteColumn(id: id) } }
    @discardableResult
    func reorderColumns(projectID: String, orderedIDs: [String]) -> Bool { perform { try $0.reorderColumns(projectID: projectID, orderedIDs: orderedIDs) } }
    @discardableResult
    func createCard(projectID: String, columnID: String?, title: String = "Nova tarefa") -> WorkCard? {
        guard editingCardID == nil else { return nil }
        guard let target = columnID ?? columns(for: projectID).first?.id else {
            errorMessage = "Crie uma coluna antes de adicionar tarefas."; return nil
        }
        let card = create { try $0.createCard(projectID: projectID, columnID: target, title: title) }
        if let card { openCard(card.id) }
        return card
    }
    func openCard(_ id: String) {
        guard editingCardID == nil || editingCardID == id else { return }
        guard let database else { return }
        do {
            var value = try database.detail(cardID: id)
            if let pending = pendingCardEdits[id] { value.card = pending }
            detail = value; editingCardID = id
        } catch { errorMessage = error.localizedDescription }
    }
    func closeCard() { editingCardID = nil; detail = nil; hasUnsentComment = false }
    @discardableResult
    func saveCard(_ card: WorkCard) -> Bool {
        var value = card
        value.labels = Array(NSOrderedSet(array: card.labels.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })) as? [String] ?? []
        value.dueDate = card.dueDate.map { Calendar.current.startOfDay(for: $0) }
        pendingCardEdits[card.id] = value
        let success = perform { try $0.updateCard(value) }
        if success { pendingCardEdits.removeValue(forKey: card.id) }
        return success
    }
    func discardPendingCardEdits() { pendingCardEdits.removeAll() }
    func flushPendingEdits() -> Bool {
        let pending = Array(pendingCardEdits.values)
        for card in pending { if !saveCard(card) { return false } }
        return true
    }
    @discardableResult
    func moveCard(id: String, toColumnID: String, beforeCardID: String?) -> Bool {
        perform { try $0.moveCard(id: id, toColumnID: toColumnID, beforeCardID: beforeCardID) }
    }
    @discardableResult
    func archiveCard(id: String, archived: Bool) -> Bool {
        guard flushPendingEdits() else { return false }
        return perform { try $0.archiveCard(id: id, archived: archived) }
    }
    @discardableResult
    func deleteCard(id: String) -> Bool {
        var files: [CardAttachment] = []
        let success = perform { database in files = try database.attachments(cardID: id); try database.deleteCard(id: id) }
        if success { pendingCardEdits.removeValue(forKey: id); removeFiles(files) }
        return success
    }
    @discardableResult
    func addComment(cardID: String, body: String, imageURLs: [URL]) -> Bool {
        guard let images else { errorMessage = "A pasta de imagens não está disponível."; return false }
        let comment = WorkComment(cardID: cardID, body: body)
        var copied: [CardAttachment] = []
        do {
            for url in imageURLs { copied.append(try images.importFile(url, cardID: cardID, commentID: comment.id)) }
        } catch {
            removeFiles(copied); errorMessage = error.localizedDescription; return false
        }
        let success = perform { try $0.addComment(comment, attachments: copied) }
        if !success { removeFiles(copied) }
        return success
    }
    @discardableResult
    func updateComment(id: String, body: String) -> Bool { perform { try $0.updateComment(id: id, body: body) } }
    @discardableResult
    func deleteComment(id: String) -> Bool {
        var files: [CardAttachment] = []
        let success = perform { database in files = try database.attachments(commentID: id); try database.deleteComment(id: id) }
        if success { removeFiles(files) }
        return success
    }
    @discardableResult
    func addCheck(cardID: String, title: String) -> Bool { create { try $0.addCheck(cardID: cardID, title: title) } != nil }
    @discardableResult
    func updateCheck(_ item: CheckItem) -> Bool { perform { try $0.updateCheck(item) } }
    @discardableResult
    func deleteCheck(id: String) -> Bool { perform { try $0.deleteCheck(id: id) } }
    @discardableResult
    func attachFiles(_ urls: [URL], cardID: String, commentID: String? = nil) -> Bool {
        guard let images else { errorMessage = "A pasta de imagens não está disponível."; return false }
        var copied: [CardAttachment] = []
        do {
            for url in urls { copied.append(try images.importFile(url, cardID: cardID, commentID: commentID)) }
        } catch { removeFiles(copied); errorMessage = error.localizedDescription; return false }
        let success = perform { try $0.addAttachments(copied) }
        if !success { removeFiles(copied) }
        return success
    }
    @discardableResult
    func pasteImage(cardID: String, commentID: String? = nil) -> Bool {
        guard let images else { errorMessage = "A pasta de imagens não está disponível."; return false }
        let clipboard = NSPasteboard.general
        if let urls = clipboard.readObjects(forClasses: [NSURL.self]) as? [URL], !urls.isEmpty {
            return attachFiles(urls, cardID: cardID, commentID: commentID)
        }
        guard let data = clipboard.data(forType: .png) ?? clipboard.data(forType: .tiff) else {
            errorMessage = "Copie uma imagem ou uma captura de tela antes de colar."; return false
        }
        do {
            let attachment = try images.importData(data, suggestedName: "Imagem colada", cardID: cardID, commentID: commentID)
            let success = perform { try $0.addAttachments([attachment]) }
            if !success { try? images.remove(attachment) }
            return success
        } catch { errorMessage = error.localizedDescription; return false }
    }
    @discardableResult
    func deleteAttachment(_ attachment: CardAttachment) -> Bool {
        let success = perform { try $0.deleteAttachment(id: attachment.id) }
        if success { removeFiles([attachment]) }
        return success
    }
    private func removeFiles(_ files: [CardAttachment]) {
        for file in files {
            do { try images?.remove(file) }
            catch { errorMessage = "Os registros foram removidos, mas um arquivo não pôde ser apagado da pasta local: \(error.localizedDescription)" }
        }
    }
}
