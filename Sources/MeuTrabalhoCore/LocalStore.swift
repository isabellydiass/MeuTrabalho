import Foundation
import SQLite3

/// Persistência local. Todas as operações compostas são atômicas e todo valor é parametrizado.
public final class LocalStore {
    public let dataDirectory: URL
    private var database: OpaquePointer?
    private let lock = NSRecursiveLock()
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    public init(directory: URL) throws {
        dataDirectory = directory.standardizedFileURL
        try FileManager.default.createDirectory(at: dataDirectory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let file = dataDirectory.appendingPathComponent("trabalho.sqlite3")
        let existed = FileManager.default.fileExists(atPath: file.path)
        var connection: OpaquePointer?
        guard sqlite3_open_v2(file.path, &connection, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            if let connection { sqlite3_close_v2(connection) }
            throw WorkError.message("Não foi possível abrir os dados locais. Confira o acesso à pasta de dados.")
        }
        database = connection
        do {
            sqlite3_busy_timeout(connection, 5_000)
            try execute("PRAGMA foreign_keys = ON")
            let version = try rows("PRAGMA user_version") { Int(sqlite3_column_int($0, 0)) }.first ?? 0
            guard version <= 1 else {
                throw WorkError.message("Estes dados foram criados por uma versão mais recente do Meu Trabalho. Atualize o aplicativo para abri-los.")
            }
            if version == 0 {
                let existingTables = try scalar("SELECT COUNT(*) FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'")
                guard existingTables == 0 else {
                    throw WorkError.message("O banco local tem um formato não reconhecido. Nenhum dado foi alterado.")
                }
                try transaction {
                    try script(Self.schema)
                    try execute("PRAGMA user_version = 1")
                }
            }
            if !existed { try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path) }
            try execute("PRAGMA journal_mode = WAL")
            try execute("PRAGMA synchronous = FULL")
        } catch {
            sqlite3_close_v2(connection)
            database = nil
            throw error
        }
    }

    deinit { if let database { sqlite3_close_v2(database) } }

    public func snapshot() throws -> WorkSnapshot {
        try read {
            WorkSnapshot(
                projects: try rows("SELECT id,name,position,created_at FROM projects ORDER BY position,id", map: project),
                columns: try rows("SELECT id,project_id,name,position,is_completed FROM columns ORDER BY project_id,position,id", map: column),
                cards: try rows(Self.cardSelect + " ORDER BY column_id,is_archived,position,id", map: card)
            )
        }
    }

    public func detail(cardID: String) throws -> CardDetail {
        try read {
            CardDetail(
                card: try requireCard(cardID),
                comments: try rows("SELECT id,card_id,body,created_at,updated_at FROM comments WHERE card_id = ? ORDER BY created_at,id", [.text(cardID)], map: comment),
                checklist: try rows("SELECT id,card_id,title,is_completed,position FROM check_items WHERE card_id = ? ORDER BY position,id", [.text(cardID)], map: check),
                attachments: try attachmentRows(" WHERE a.card_id = ?", [.text(cardID)])
            )
        }
    }

    @discardableResult
    public func createProject(name: String) throws -> WorkProject {
        try write {
            let value = WorkProject(name: try requiredText(name, "Dê um nome ao projeto."), position: try count("projects"))
            try execute("INSERT INTO projects(id,name,position,created_at) VALUES(?,?,?,?)", [.text(value.id), .text(value.name), .integer(value.position), .real(value.createdAt.timeIntervalSince1970)])
            for (position, title) in ["A fazer", "Em andamento", "Concluído"].enumerated() {
                let item = WorkColumn(projectID: value.id, name: title, position: position, isCompleted: position == 2)
                try insertColumn(item)
            }
            return value
        }
    }

    public func renameProject(id: String, name: String) throws {
        try write {
            _ = try requireProject(id)
            try execute("UPDATE projects SET name = ? WHERE id = ?", [.text(try requiredText(name, "Dê um nome ao projeto.")), .text(id)])
        }
    }

    public func deleteProject(id: String) throws {
        try write {
            _ = try requireProject(id)
            try execute("DELETE FROM projects WHERE id = ?", [.text(id)])
            try normalize("projects")
        }
    }

    @discardableResult
    public func createColumn(projectID: String, name: String, isCompleted: Bool) throws -> WorkColumn {
        try write {
            _ = try requireProject(projectID)
            let value = WorkColumn(projectID: projectID, name: try requiredText(name, "Dê um nome à coluna."), position: try count("columns", "project_id = ?", [.text(projectID)]), isCompleted: isCompleted)
            try insertColumn(value)
            return value
        }
    }

    public func updateColumn(_ value: WorkColumn) throws {
        try write {
            let old = try requireColumn(value.id)
            guard old.projectID == value.projectID else { throw WorkError.message("Uma coluna não pode ser transferida para outro projeto.") }
            try execute("UPDATE columns SET name = ?,is_completed = ? WHERE id = ?", [.text(try requiredText(value.name, "Dê um nome à coluna.")), .bool(value.isCompleted), .text(value.id)])
        }
    }

    public func reorderColumns(projectID: String, orderedIDs: [String]) throws {
        try write {
            _ = try requireProject(projectID)
            let ids = try identifiers("columns", "project_id = ?", [.text(projectID)])
            guard ids.count == orderedIDs.count, Set(ids) == Set(orderedIDs), Set(orderedIDs).count == orderedIDs.count else {
                throw WorkError.message("A ordem das colunas mudou. Atualize a tela e tente novamente.")
            }
            try setPositions("columns", orderedIDs)
        }
    }

    public func deleteColumn(id: String) throws {
        try write {
            let value = try requireColumn(id)
            guard try count("cards", "column_id = ?", [.text(id)]) == 0 else {
                throw WorkError.message("Mova ou exclua todas as tarefas desta coluna, incluindo as arquivadas, antes de removê-la.")
            }
            guard try count("columns", "project_id = ?", [.text(value.projectID)]) > 1 else {
                throw WorkError.message("O projeto precisa ter pelo menos uma coluna.")
            }
            try execute("DELETE FROM columns WHERE id = ?", [.text(id)])
            try normalize("columns", "project_id = ?", [.text(value.projectID)])
        }
    }

    @discardableResult
    public func createCard(projectID: String, columnID: String, title: String) throws -> WorkCard {
        try write {
            try requireColumn(columnID, projectID: projectID)
            let value = WorkCard(projectID: projectID, columnID: columnID, title: normalizedTitle(title), position: try count("cards", "column_id = ? AND is_archived = 0", [.text(columnID)]))
            try execute("INSERT INTO cards(id,project_id,column_id,title,body,labels,due_at,is_archived,position,created_at,updated_at) VALUES(?,?,?,?,?,?,?,?,?,?,?)", [.text(value.id), .text(projectID), .text(columnID), .text(value.title), .text(value.body), .text(try encodedLabels(value.labels)), .null, .bool(false), .integer(value.position), .real(value.createdAt.timeIntervalSince1970), .real(value.updatedAt.timeIntervalSince1970)])
            return value
        }
    }

    public func updateCard(_ value: WorkCard) throws {
        try write {
            let old = try requireCard(value.id)
            guard old.projectID == value.projectID else { throw WorkError.message("Não é possível transferir tarefas entre projetos.") }
            try requireColumn(value.columnID, projectID: old.projectID)
            if old.columnID != value.columnID { try move(old, toColumnID: value.columnID, beforeCardID: nil) }
            let due: Value
            if let date = value.dueDate {
                guard date.timeIntervalSince1970.isFinite else { throw WorkError.message("Escolha uma data de prazo válida.") }
                due = .real(date.timeIntervalSince1970)
            } else { due = .null }
            try execute("UPDATE cards SET title = ?,body = ?,labels = ?,due_at = ?,updated_at = ? WHERE id = ?", [.text(normalizedTitle(value.title)), .text(value.body), .text(try encodedLabels(value.labels)), due, .real(Date().timeIntervalSince1970), .text(value.id)])
        }
    }

    public func moveCard(id: String, toColumnID: String, beforeCardID: String?) throws {
        try write { try move(requireCard(id), toColumnID: toColumnID, beforeCardID: beforeCardID) }
    }

    public func archiveCard(id: String, archived: Bool) throws {
        try write {
            let old = try requireCard(id)
            guard old.isArchived != archived else { return }
            let position = try count("cards", "column_id = ? AND is_archived = ?", [.text(old.columnID), .bool(archived)])
            try execute("UPDATE cards SET is_archived = ?,position = ?,updated_at = ? WHERE id = ?", [.bool(archived), .integer(position), .real(Date().timeIntervalSince1970), .text(id)])
            try normalize("cards", "column_id = ? AND is_archived = ?", [.text(old.columnID), .bool(old.isArchived)])
        }
    }

    public func deleteCard(id: String) throws {
        try write {
            let old = try requireCard(id)
            try execute("DELETE FROM cards WHERE id = ?", [.text(id)])
            try normalize("cards", "column_id = ? AND is_archived = ?", [.text(old.columnID), .bool(old.isArchived)])
        }
    }

    public func addComment(_ value: WorkComment, attachments: [CardAttachment] = []) throws {
        try write {
            try requireUUID(value.id)
            _ = try requireCard(value.cardID)
            let body = trimmed(value.body)
            guard !body.isEmpty || !attachments.isEmpty else { throw WorkError.message("Escreva um comentário ou adicione uma imagem.") }
            guard value.createdAt.timeIntervalSince1970.isFinite, value.updatedAt.timeIntervalSince1970.isFinite else { throw WorkError.message("A data do comentário é inválida.") }
            try execute("INSERT INTO comments(id,card_id,body,created_at,updated_at) VALUES(?,?,?,?,?)", [.text(value.id), .text(value.cardID), .text(body), .real(value.createdAt.timeIntervalSince1970), .real(value.updatedAt.timeIntervalSince1970)])
            for var attachment in attachments {
                guard attachment.cardID == value.cardID, attachment.commentID == nil || attachment.commentID == value.id else {
                    throw WorkError.message("A imagem não pertence a este comentário e tarefa.")
                }
                attachment.commentID = value.id
                try insertAttachment(attachment)
            }
        }
    }

    public func updateComment(id: String, body: String) throws {
        try write {
            _ = try requireComment(id)
            let normalized = trimmed(body)
            let imageCount = try count("attachments", "comment_id = ?", [.text(id)])
            guard !normalized.isEmpty || imageCount > 0 else {
                throw WorkError.message("O comentário precisa de texto ou de uma imagem.")
            }
            try execute("UPDATE comments SET body = ?,updated_at = ? WHERE id = ?", [.text(normalized), .real(Date().timeIntervalSince1970), .text(id)])
        }
    }

    public func deleteComment(id: String) throws {
        try write {
            _ = try requireComment(id)
            try execute("DELETE FROM comments WHERE id = ?", [.text(id)])
        }
    }

    @discardableResult
    public func addCheck(cardID: String, title: String) throws -> CheckItem {
        try write {
            _ = try requireCard(cardID)
            let value = CheckItem(cardID: cardID, title: try requiredText(title, "Escreva o item do checklist."), position: try count("check_items", "card_id = ?", [.text(cardID)]))
            try execute("INSERT INTO check_items(id,card_id,title,is_completed,position) VALUES(?,?,?,?,?)", [.text(value.id), .text(cardID), .text(value.title), .bool(false), .integer(value.position)])
            return value
        }
    }

    public func updateCheck(_ value: CheckItem) throws {
        try write {
            let old = try requireCheck(value.id)
            guard old.cardID == value.cardID else { throw WorkError.message("O item não pertence a esta tarefa.") }
            try execute("UPDATE check_items SET title = ?,is_completed = ? WHERE id = ?", [.text(try requiredText(value.title, "Escreva o item do checklist.")), .bool(value.isCompleted), .text(value.id)])
        }
    }

    public func deleteCheck(id: String) throws {
        try write {
            let old = try requireCheck(id)
            try execute("DELETE FROM check_items WHERE id = ?", [.text(id)])
            try normalize("check_items", "card_id = ?", [.text(old.cardID)])
        }
    }

    public func addAttachments(_ attachments: [CardAttachment]) throws {
        try write { for value in attachments { try insertAttachment(value) } }
    }

    public func deleteAttachment(id: String) throws {
        try write {
            guard let value = try attachmentRows(" WHERE a.id = ?", [.text(id)]).first else { throw WorkError.message("A imagem não foi encontrada.") }
            if let commentID = value.commentID {
                let parent = try requireComment(commentID)
                let imageCount = try count("attachments", "comment_id = ?", [.text(commentID)])
                if parent.body.isEmpty && imageCount <= 1 {
                    throw WorkError.message("Adicione texto ao comentário antes de remover sua última imagem.")
                }
            }
            try execute("DELETE FROM attachments WHERE id = ?", [.text(id)])
        }
    }

    public func attachments(projectID: String? = nil, cardID: String? = nil, commentID: String? = nil) throws -> [CardAttachment] {
        try read {
            var predicates: [String] = []
            var values: [Value] = []
            if let projectID { predicates.append("c.project_id = ?"); values.append(.text(projectID)) }
            if let cardID { predicates.append("a.card_id = ?"); values.append(.text(cardID)) }
            if let commentID { predicates.append("a.comment_id = ?"); values.append(.text(commentID)) }
            return try attachmentRows(predicates.isEmpty ? "" : " WHERE " + predicates.joined(separator: " AND "), values)
        }
    }

    // MARK: - Operações internas dentro da transação do chamador

    private func move(_ old: WorkCard, toColumnID: String, beforeCardID: String?) throws {
        guard !old.isArchived else { throw WorkError.message("Restaure a tarefa antes de movê-la para outra posição ou coluna.") }
        try requireColumn(toColumnID, projectID: old.projectID)
        var target = try identifiers("cards", "column_id = ? AND is_archived = 0 AND id <> ?", [.text(toColumnID), .text(old.id)])
        let index: Int
        if let beforeCardID {
            let before = try requireCard(beforeCardID)
            guard before.columnID == toColumnID, !before.isArchived else { throw WorkError.message("A tarefa de referência não está ativa nesta coluna.") }
            if beforeCardID == old.id { return }
            guard let found = target.firstIndex(of: beforeCardID) else { throw WorkError.message("A ordem das tarefas mudou. Tente novamente.") }
            index = found
        } else { index = target.count }
        target.insert(old.id, at: index)
        let existing = try identifiers("cards", "column_id = ? AND is_archived = 0", [.text(old.columnID)])
        if old.columnID == toColumnID && existing == target { return }
        try execute("UPDATE cards SET column_id = ?,position = ?,updated_at = ? WHERE id = ?", [.text(toColumnID), .integer(index), .real(Date().timeIntervalSince1970), .text(old.id)])
        if old.columnID != toColumnID { try normalize("cards", "column_id = ? AND is_archived = 0", [.text(old.columnID)]) }
        try setPositions("cards", target)
    }

    private func insertColumn(_ value: WorkColumn) throws {
        try execute("INSERT INTO columns(id,project_id,name,position,is_completed) VALUES(?,?,?,?,?)", [.text(value.id), .text(value.projectID), .text(value.name), .integer(value.position), .bool(value.isCompleted)])
    }

    private func insertAttachment(_ value: CardAttachment) throws {
        try requireUUID(value.id)
        _ = try requireCard(value.cardID)
        if let commentID = value.commentID {
            guard try requireComment(commentID).cardID == value.cardID else { throw WorkError.message("A imagem não pertence a esta tarefa.") }
        }
        let parts = value.relativePath.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0] == "attachments", !parts[1].isEmpty, parts[1] != ".", parts[1] != "..", !value.relativePath.contains("\\"), !value.relativePath.contains("\0"), value.createdAt.timeIntervalSince1970.isFinite else {
            throw WorkError.message("O caminho da imagem é inválido.")
        }
        let name = try requiredText(value.originalName, "O nome da imagem é inválido.")
        try execute("INSERT INTO attachments(id,card_id,comment_id,original_name,relative_path,created_at) VALUES(?,?,?,?,?,?)", [.text(value.id), .text(value.cardID), value.commentID.map(Value.text) ?? .null, .text(name), .text(value.relativePath), .real(value.createdAt.timeIntervalSince1970)])
    }

    private func requireProject(_ id: String) throws -> WorkProject {
        guard let value = try rows("SELECT id,name,position,created_at FROM projects WHERE id = ?", [.text(id)], map: project).first else { throw WorkError.message("O projeto não foi encontrado.") }
        return value
    }

    private func requireColumn(_ id: String) throws -> WorkColumn {
        guard let value = try rows("SELECT id,project_id,name,position,is_completed FROM columns WHERE id = ?", [.text(id)], map: column).first else { throw WorkError.message("A coluna não foi encontrada.") }
        return value
    }

    private func requireColumn(_ id: String, projectID: String) throws {
        let value = try requireColumn(id)
        guard value.projectID == projectID else { throw WorkError.message("A coluna deve pertencer ao mesmo projeto da tarefa.") }
    }

    private func requireCard(_ id: String) throws -> WorkCard {
        guard let value = try rows(Self.cardSelect + " WHERE id = ?", [.text(id)], map: card).first else { throw WorkError.message("A tarefa não foi encontrada.") }
        return value
    }

    private func requireComment(_ id: String) throws -> WorkComment {
        guard let value = try rows("SELECT id,card_id,body,created_at,updated_at FROM comments WHERE id = ?", [.text(id)], map: comment).first else { throw WorkError.message("O comentário não foi encontrado.") }
        return value
    }

    private func requireCheck(_ id: String) throws -> CheckItem {
        guard let value = try rows("SELECT id,card_id,title,is_completed,position FROM check_items WHERE id = ?", [.text(id)], map: check).first else { throw WorkError.message("O item do checklist não foi encontrado.") }
        return value
    }

    private func attachmentRows(_ predicate: String, _ values: [Value]) throws -> [CardAttachment] {
        try rows("SELECT a.id,a.card_id,a.comment_id,a.original_name,a.relative_path,a.created_at FROM attachments a JOIN cards c ON c.id = a.card_id" + predicate + " ORDER BY a.created_at,a.id", values, map: attachment)
    }

    private func identifiers(_ table: String, _ predicate: String = "1 = 1", _ values: [Value] = []) throws -> [String] {
        try rows("SELECT id FROM \(table) WHERE \(predicate) ORDER BY position,id", values) { text($0, 0) }
    }

    private func count(_ table: String, _ predicate: String = "1 = 1", _ values: [Value] = []) throws -> Int {
        try scalar("SELECT COUNT(*) FROM \(table) WHERE \(predicate)", values)
    }

    private func normalize(_ table: String, _ predicate: String = "1 = 1", _ values: [Value] = []) throws {
        try setPositions(table, identifiers(table, predicate, values))
    }

    private func setPositions(_ table: String, _ ids: [String]) throws {
        for (position, id) in ids.enumerated() {
            try execute("UPDATE \(table) SET position = ? WHERE id = ? AND position <> ?", [.integer(position), .text(id), .integer(position)])
        }
    }

    private func trimmed(_ value: String) -> String { value.trimmingCharacters(in: .whitespacesAndNewlines) }
    private func normalizedTitle(_ value: String) -> String { let result = trimmed(value); return result.isEmpty ? "Sem título" : result }
    private func requiredText(_ value: String, _ message: String) throws -> String {
        let result = trimmed(value)
        guard !result.isEmpty, !result.contains("\0") else { throw WorkError.message(message) }
        return result
    }
    private func requireUUID(_ value: String) throws {
        guard UUID(uuidString: value) != nil else { throw WorkError.message("O identificador do registro é inválido.") }
    }
    private func encodedLabels(_ values: [String]) throws -> String {
        String(decoding: try JSONEncoder().encode(values), as: UTF8.self)
    }

    // MARK: - SQLite

    private enum Value {
        case text(String), integer(Int), real(Double), null
        static func bool(_ value: Bool) -> Value { .integer(value ? 1 : 0) }
    }

    private func read<T>(_ body: () throws -> T) throws -> T {
        lock.lock(); defer { lock.unlock() }
        return try transaction(immediate: false, body)
    }
    private func write<T>(_ body: () throws -> T) throws -> T {
        lock.lock(); defer { lock.unlock() }
        return try transaction(body)
    }
    private func transaction<T>(immediate: Bool = true, _ body: () throws -> T) throws -> T {
        try execute(immediate ? "BEGIN IMMEDIATE" : "BEGIN DEFERRED")
        do {
            let result = try body()
            try execute("COMMIT")
            return result
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }
    private func databaseError() -> WorkError {
        let code = sqlite3_extended_errcode(database)
        if code == SQLITE_BUSY || code == SQLITE_LOCKED { return .message("Os dados estão em uso. Tente novamente.") }
        if code == 1555 || code == 2067 { return .message("Este registro ou imagem já existe. Atualize a tela e tente novamente.") }
        if code == 787 { return .message("O registro relacionado não foi encontrado. Atualize a tela e tente novamente.") }
        return .message("Não foi possível acessar os dados locais. A operação não foi concluída.")
    }
    private func prepare(_ sql: String, _ values: [Value]) throws -> OpaquePointer {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else { throw databaseError() }
        guard sqlite3_bind_parameter_count(statement) == Int32(values.count) else {
            sqlite3_finalize(statement)
            throw WorkError.message("Não foi possível preparar a operação local.")
        }
        for (offset, value) in values.enumerated() {
            let index = Int32(offset + 1)
            let code: Int32
            switch value {
            case .text(let string):
                guard string.utf8.count <= Int(Int32.max) else { sqlite3_finalize(statement); throw WorkError.message("O texto é grande demais para salvar.") }
                code = string.withCString { sqlite3_bind_text(statement, index, $0, Int32(string.utf8.count), Self.transient) }
            case .integer(let integer): code = sqlite3_bind_int64(statement, index, Int64(integer))
            case .real(let real): code = sqlite3_bind_double(statement, index, real)
            case .null: code = sqlite3_bind_null(statement, index)
            }
            guard code == SQLITE_OK else { sqlite3_finalize(statement); throw databaseError() }
        }
        return statement
    }
    private func execute(_ sql: String, _ values: [Value] = []) throws {
        let statement = try prepare(sql, values); defer { sqlite3_finalize(statement) }
        var code = sqlite3_step(statement)
        while code == SQLITE_ROW { code = sqlite3_step(statement) }
        guard code == SQLITE_DONE else { throw databaseError() }
    }
    private func rows<T>(_ sql: String, _ values: [Value] = [], map: (OpaquePointer) throws -> T) throws -> [T] {
        let statement = try prepare(sql, values); defer { sqlite3_finalize(statement) }
        var result: [T] = []
        while true {
            let code = sqlite3_step(statement)
            if code == SQLITE_DONE { return result }
            guard code == SQLITE_ROW else { throw databaseError() }
            result.append(try map(statement))
        }
    }
    private func scalar(_ sql: String, _ values: [Value] = []) throws -> Int {
        try rows(sql, values) { Int(sqlite3_column_int64($0, 0)) }.first ?? 0
    }
    private func script(_ sql: String) throws {
        guard sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK else { throw databaseError() }
    }
    private func text(_ statement: OpaquePointer, _ index: Int32) -> String {
        guard let pointer = sqlite3_column_text(statement, index) else { return "" }
        return String(decoding: UnsafeBufferPointer(start: pointer, count: Int(sqlite3_column_bytes(statement, index))), as: UTF8.self)
    }
    private func project(_ s: OpaquePointer) -> WorkProject { WorkProject(id: text(s, 0), name: text(s, 1), position: Int(sqlite3_column_int64(s, 2)), createdAt: Date(timeIntervalSince1970: sqlite3_column_double(s, 3))) }
    private func column(_ s: OpaquePointer) -> WorkColumn { WorkColumn(id: text(s, 0), projectID: text(s, 1), name: text(s, 2), position: Int(sqlite3_column_int64(s, 3)), isCompleted: sqlite3_column_int(s, 4) != 0) }
    private func card(_ s: OpaquePointer) throws -> WorkCard {
        guard let data = text(s, 5).data(using: .utf8), let labels = try? JSONDecoder().decode([String].self, from: data) else { throw WorkError.message("As etiquetas desta tarefa estão em um formato inválido.") }
        return WorkCard(id: text(s, 0), projectID: text(s, 1), columnID: text(s, 2), title: text(s, 3), body: text(s, 4), labels: labels, dueDate: sqlite3_column_type(s, 6) == SQLITE_NULL ? nil : Date(timeIntervalSince1970: sqlite3_column_double(s, 6)), isArchived: sqlite3_column_int(s, 7) != 0, position: Int(sqlite3_column_int64(s, 8)), createdAt: Date(timeIntervalSince1970: sqlite3_column_double(s, 9)), updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(s, 10)))
    }
    private func comment(_ s: OpaquePointer) -> WorkComment { WorkComment(id: text(s, 0), cardID: text(s, 1), body: text(s, 2), createdAt: Date(timeIntervalSince1970: sqlite3_column_double(s, 3)), updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(s, 4))) }
    private func check(_ s: OpaquePointer) -> CheckItem { CheckItem(id: text(s, 0), cardID: text(s, 1), title: text(s, 2), isCompleted: sqlite3_column_int(s, 3) != 0, position: Int(sqlite3_column_int64(s, 4))) }
    private func attachment(_ s: OpaquePointer) -> CardAttachment { CardAttachment(id: text(s, 0), cardID: text(s, 1), commentID: sqlite3_column_type(s, 2) == SQLITE_NULL ? nil : text(s, 2), originalName: text(s, 3), relativePath: text(s, 4), createdAt: Date(timeIntervalSince1970: sqlite3_column_double(s, 5))) }

    private static let cardSelect = "SELECT id,project_id,column_id,title,body,labels,due_at,is_archived,position,created_at,updated_at FROM cards"
    private static let schema = """
    CREATE TABLE projects (
        id TEXT PRIMARY KEY NOT NULL, name TEXT NOT NULL CHECK(length(trim(name)) > 0),
        position INTEGER NOT NULL CHECK(position >= 0), created_at REAL NOT NULL
    );
    CREATE TABLE columns (
        id TEXT PRIMARY KEY NOT NULL, project_id TEXT NOT NULL, name TEXT NOT NULL CHECK(length(trim(name)) > 0),
        position INTEGER NOT NULL CHECK(position >= 0), is_completed INTEGER NOT NULL CHECK(is_completed IN (0,1)),
        UNIQUE(id,project_id), FOREIGN KEY(project_id) REFERENCES projects(id) ON DELETE CASCADE
    );
    CREATE TABLE cards (
        id TEXT PRIMARY KEY NOT NULL, project_id TEXT NOT NULL, column_id TEXT NOT NULL,
        title TEXT NOT NULL, body TEXT NOT NULL, labels TEXT NOT NULL, due_at REAL,
        is_archived INTEGER NOT NULL CHECK(is_archived IN (0,1)), position INTEGER NOT NULL CHECK(position >= 0),
        created_at REAL NOT NULL, updated_at REAL NOT NULL,
        FOREIGN KEY(project_id) REFERENCES projects(id) ON DELETE CASCADE,
        FOREIGN KEY(column_id,project_id) REFERENCES columns(id,project_id) ON DELETE CASCADE
    );
    CREATE TABLE comments (
        id TEXT PRIMARY KEY NOT NULL, card_id TEXT NOT NULL, body TEXT NOT NULL, created_at REAL NOT NULL, updated_at REAL NOT NULL,
        UNIQUE(id,card_id), FOREIGN KEY(card_id) REFERENCES cards(id) ON DELETE CASCADE
    );
    CREATE TABLE check_items (
        id TEXT PRIMARY KEY NOT NULL, card_id TEXT NOT NULL, title TEXT NOT NULL CHECK(length(trim(title)) > 0),
        is_completed INTEGER NOT NULL CHECK(is_completed IN (0,1)), position INTEGER NOT NULL CHECK(position >= 0),
        FOREIGN KEY(card_id) REFERENCES cards(id) ON DELETE CASCADE
    );
    CREATE TABLE attachments (
        id TEXT PRIMARY KEY NOT NULL, card_id TEXT NOT NULL, comment_id TEXT, original_name TEXT NOT NULL,
        relative_path TEXT NOT NULL UNIQUE, created_at REAL NOT NULL,
        FOREIGN KEY(card_id) REFERENCES cards(id) ON DELETE CASCADE,
        FOREIGN KEY(comment_id,card_id) REFERENCES comments(id,card_id) ON DELETE CASCADE
    );
    CREATE INDEX columns_project_order ON columns(project_id,position);
    CREATE INDEX cards_column_order ON cards(column_id,is_archived,position);
    CREATE INDEX cards_project ON cards(project_id,is_archived);
    CREATE INDEX comments_card_order ON comments(card_id,created_at);
    CREATE INDEX checks_card_order ON check_items(card_id,position);
    CREATE INDEX attachments_card ON attachments(card_id,comment_id);
    CREATE INDEX attachments_comment ON attachments(comment_id,card_id);
    """
}
