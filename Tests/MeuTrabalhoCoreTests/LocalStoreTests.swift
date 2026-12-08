import XCTest
import Foundation
import SQLite3
@testable import MeuTrabalhoCore

final class LocalStoreTests: XCTestCase {
    private var directory: URL!
    private var store: LocalStore!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("MeuTrabalhoTests-\(UUID().uuidString)", isDirectory: true)
        store = try LocalStore(directory: directory)
    }

    override func tearDownWithError() throws {
        store = nil
        if let directory, directory.lastPathComponent.hasPrefix("MeuTrabalhoTests-") {
            try FileManager.default.removeItem(at: directory)
        }
    }

    private func project(_ name: String = "Meu projeto") throws -> (WorkProject, [WorkColumn]) {
        let value = try store.createProject(name: name)
        return (value, try store.snapshot().columns.filter { $0.projectID == value.id }.sorted { $0.position < $1.position })
    }

    private func active(_ columnID: String) throws -> [WorkCard] {
        try store.snapshot().cards.filter { $0.columnID == columnID && !$0.isArchived }.sorted { $0.position < $1.position }
    }

    private func attachment(card: WorkCard, commentID: String? = nil, path: String? = nil) -> CardAttachment {
        let id = UUID().uuidString
        return CardAttachment(id: id, cardID: card.id, commentID: commentID, originalName: "Imagem ç 🐈.png", relativePath: path ?? "attachments/\(id).png")
    }

    func testEmptyDatabaseAndAtomicProjectDefaults() throws {
        let empty = try store.snapshot()
        XCTAssertTrue(empty.projects.isEmpty)
        XCTAssertTrue(empty.columns.isEmpty)
        XCTAssertTrue(empty.cards.isEmpty)
        XCTAssertThrowsError(try store.createProject(name: " \n\t"))
        XCTAssertTrue(try store.snapshot().projects.isEmpty)
        let (value, columns) = try project("  Planejamento  ")
        XCTAssertEqual(value.name, "Planejamento")
        XCTAssertEqual(columns.map(\.name), ["A fazer", "Em andamento", "Concluído"])
        XCTAssertEqual(columns.map(\.position), [0, 1, 2])
        XCTAssertEqual(columns.map(\.isCompleted), [false, false, true])
        try store.renameProject(id: value.id, name: " Trabalho ")
        XCTAssertEqual(try store.snapshot().projects.first?.name, "Trabalho")
        XCTAssertThrowsError(try store.renameProject(id: value.id, name: "  "))
        XCTAssertEqual(try store.snapshot().projects.first?.name, "Trabalho")
    }

    func testColumnsExactReorderAndMetadataOwnership() throws {
        let (p, columns) = try project()
        let (_, otherColumns) = try project("Outro")
        let reversed = columns.map(\.id).reversed().map { $0 }
        try store.reorderColumns(projectID: p.id, orderedIDs: reversed)
        let ordered = try store.snapshot().columns.filter { $0.projectID == p.id }
        XCTAssertEqual(ordered.map(\.id), reversed)
        XCTAssertEqual(ordered.map(\.position), [0, 1, 2])
        XCTAssertThrowsError(try store.reorderColumns(projectID: p.id, orderedIDs: [columns[0].id, columns[0].id, columns[2].id]))
        XCTAssertThrowsError(try store.reorderColumns(projectID: p.id, orderedIDs: [columns[0].id, columns[1].id]))
        XCTAssertThrowsError(try store.reorderColumns(projectID: p.id, orderedIDs: [columns[0].id, columns[1].id, otherColumns[0].id]))
        XCTAssertEqual(try store.snapshot().columns.filter { $0.projectID == p.id }.map(\.id), reversed)
        var edited = columns[0]
        edited.name = "  Revisão  "; edited.isCompleted = true; edited.position = 999
        try store.updateColumn(edited)
        let saved = try XCTUnwrap(store.snapshot().columns.first { $0.id == edited.id })
        XCTAssertEqual(saved.name, "Revisão")
        XCTAssertTrue(saved.isCompleted)
        XCTAssertEqual(saved.position, 2)
        edited.projectID = otherColumns[0].projectID
        XCTAssertThrowsError(try store.updateColumn(edited))
        let new = try store.createColumn(projectID: p.id, name: " Depois ", isCompleted: false)
        XCTAssertEqual(new.position, 3)
        XCTAssertEqual(new.name, "Depois")
    }

    func testColumnDeletionGuardsArchivedAndLastColumn() throws {
        let (p, columns) = try project()
        let card = try store.createCard(projectID: p.id, columnID: columns[0].id, title: "Arquivada")
        try store.archiveCard(id: card.id, archived: true)
        XCTAssertThrowsError(try store.deleteColumn(id: columns[0].id))
        XCTAssertEqual(try store.snapshot().columns.count, 3)
        try store.deleteCard(id: card.id)
        try store.deleteColumn(id: columns[0].id)
        XCTAssertEqual(try store.snapshot().columns.map(\.position), [0, 1])
        try store.deleteColumn(id: columns[1].id)
        XCTAssertThrowsError(try store.deleteColumn(id: columns[2].id))
        XCTAssertEqual(try store.snapshot().columns.map(\.id), [columns[2].id])
        XCTAssertEqual(try store.snapshot().columns.map(\.position), [0])
    }

    func testCardMetadataRoundTripAndProtectedFields() throws {
        let (p, columns) = try project()
        let original = try store.createCard(projectID: p.id, columnID: columns[0].id, title: " \n ")
        XCTAssertEqual(original.title, "Sem título")
        let storedOriginal = try store.detail(cardID: original.id).card
        var value = original
        value.title = "  Revisar SQL '); DROP TABLE cards; --  "
        value.body = "Texto 🐈 e ç\n\0continua"
        value.labels = ["Suporte", "ç 🐈", "a,b", "aspas\"", ""]
        value.dueDate = Date(timeIntervalSince1970: 1_800_000_000.5)
        value.position = 999; value.isArchived = true; value.createdAt = .distantPast
        try store.updateCard(value)
        let saved = try store.detail(cardID: original.id).card
        XCTAssertEqual(saved.title, "Revisar SQL '); DROP TABLE cards; --")
        XCTAssertEqual(saved.body, value.body)
        XCTAssertEqual(saved.labels, value.labels)
        XCTAssertEqual(saved.dueDate, value.dueDate)
        XCTAssertEqual(saved.position, 0)
        XCTAssertFalse(saved.isArchived)
        XCTAssertEqual(saved.createdAt, storedOriginal.createdAt)
        XCTAssertGreaterThanOrEqual(saved.updatedAt, original.updatedAt)
        value = saved; value.dueDate = nil; value.labels = []
        try store.updateCard(value)
        XCTAssertNil(try store.detail(cardID: value.id).card.dueDate)
        XCTAssertEqual(try store.detail(cardID: value.id).card.labels, [])
    }

    func testMoveOrderingRollbackAndCrossProjectGuard() throws {
        let (p, columns) = try project()
        let (other, otherColumns) = try project("Outro")
        let a = try store.createCard(projectID: p.id, columnID: columns[0].id, title: "A")
        let b = try store.createCard(projectID: p.id, columnID: columns[0].id, title: "B")
        let c = try store.createCard(projectID: p.id, columnID: columns[0].id, title: "C")
        let d = try store.createCard(projectID: p.id, columnID: columns[1].id, title: "D")
        try store.moveCard(id: c.id, toColumnID: columns[0].id, beforeCardID: a.id)
        XCTAssertEqual(try active(columns[0].id).map(\.id), [c.id, a.id, b.id])
        try store.moveCard(id: a.id, toColumnID: columns[1].id, beforeCardID: d.id)
        XCTAssertEqual(try active(columns[0].id).map(\.id), [c.id, b.id])
        XCTAssertEqual(try active(columns[0].id).map(\.position), [0, 1])
        XCTAssertEqual(try active(columns[1].id).map(\.id), [a.id, d.id])
        XCTAssertEqual(try active(columns[1].id).map(\.position), [0, 1])
        let before = try store.snapshot().cards
        XCTAssertThrowsError(try store.moveCard(id: a.id, toColumnID: otherColumns[0].id, beforeCardID: nil))
        XCTAssertThrowsError(try store.moveCard(id: a.id, toColumnID: columns[1].id, beforeCardID: b.id))
        XCTAssertThrowsError(try store.moveCard(id: a.id, toColumnID: columns[1].id, beforeCardID: UUID().uuidString))
        XCTAssertEqual(try store.snapshot().cards, before)
        var invalid = try store.detail(cardID: a.id).card
        invalid.columnID = otherColumns[0].id; invalid.title = "Não salvar"
        XCTAssertThrowsError(try store.updateCard(invalid))
        invalid = try store.detail(cardID: a.id).card; invalid.projectID = other.id
        XCTAssertThrowsError(try store.updateCard(invalid))
        XCTAssertEqual(try store.snapshot().cards, before)
        let unchanged = try store.detail(cardID: a.id).card
        try store.moveCard(id: a.id, toColumnID: columns[1].id, beforeCardID: a.id)
        XCTAssertEqual(try store.detail(cardID: a.id).card, unchanged)
        var changed = unchanged; changed.columnID = columns[2].id
        try store.updateCard(changed)
        XCTAssertEqual(try active(columns[1].id).map(\.id), [d.id])
        XCTAssertEqual(try active(columns[2].id).map(\.id), [a.id])
    }

    func testArchiveRestoreNormalizesGroupsAndPreventsDragging() throws {
        let (p, columns) = try project()
        let a = try store.createCard(projectID: p.id, columnID: columns[0].id, title: "A")
        let b = try store.createCard(projectID: p.id, columnID: columns[0].id, title: "B")
        let c = try store.createCard(projectID: p.id, columnID: columns[0].id, title: "C")
        try store.archiveCard(id: b.id, archived: true)
        XCTAssertEqual(try active(columns[0].id).map(\.id), [a.id, c.id])
        XCTAssertEqual(try active(columns[0].id).map(\.position), [0, 1])
        XCTAssertThrowsError(try store.moveCard(id: b.id, toColumnID: columns[1].id, beforeCardID: nil))
        XCTAssertThrowsError(try store.moveCard(id: a.id, toColumnID: columns[0].id, beforeCardID: b.id))
        var archived = try store.detail(cardID: b.id).card; archived.columnID = columns[1].id
        XCTAssertThrowsError(try store.updateCard(archived))
        try store.archiveCard(id: b.id, archived: false)
        XCTAssertEqual(try active(columns[0].id).map(\.id), [a.id, c.id, b.id])
        XCTAssertEqual(try active(columns[0].id).map(\.position), [0, 1, 2])
        try store.archiveCard(id: a.id, archived: true)
        try store.archiveCard(id: c.id, archived: true)
        try store.deleteCard(id: a.id)
        let remainingArchived = try store.snapshot().cards.filter(\.isArchived)
        XCTAssertEqual(remainingArchived.map(\.id), [c.id])
        XCTAssertEqual(remainingArchived.map(\.position), [0])
    }

    func testChecklistOwnershipNormalizationAndNoCardMutation() throws {
        let (p, columns) = try project()
        let card = try store.createCard(projectID: p.id, columnID: columns[0].id, title: "Preservar")
        let other = try store.createCard(projectID: p.id, columnID: columns[0].id, title: "Outro")
        let baselineCard = try store.detail(cardID: card.id).card
        let baselineOther = try store.detail(cardID: other.id).card
        XCTAssertThrowsError(try store.addCheck(cardID: card.id, title: " \n"))
        let first = try store.addCheck(cardID: card.id, title: "  Validar  ")
        let second = try store.addCheck(cardID: card.id, title: "Publicar")
        var edited = first; edited.title = " Validado "; edited.isCompleted = true; edited.position = 99
        try store.updateCheck(edited)
        let saved = try XCTUnwrap(store.detail(cardID: card.id).checklist.first)
        XCTAssertEqual(saved.title, "Validado"); XCTAssertTrue(saved.isCompleted); XCTAssertEqual(saved.position, 0)
        edited.cardID = other.id
        XCTAssertThrowsError(try store.updateCheck(edited))
        try store.deleteCheck(id: first.id)
        XCTAssertEqual(try store.detail(cardID: card.id).checklist.map(\.id), [second.id])
        XCTAssertEqual(try store.detail(cardID: card.id).checklist.map(\.position), [0])
        XCTAssertEqual(try store.detail(cardID: card.id).card, baselineCard)
        XCTAssertEqual(try store.detail(cardID: other.id).card, baselineOther)
    }

    func testCommentsImageOnlyAndTransactionalOwnership() throws {
        let (p, columns) = try project()
        let card = try store.createCard(projectID: p.id, columnID: columns[0].id, title: "Preservar")
        let other = try store.createCard(projectID: p.id, columnID: columns[0].id, title: "Outro")
        let baselineCard = try store.detail(cardID: card.id).card
        let baselineOther = try store.detail(cardID: other.id).card
        XCTAssertThrowsError(try store.addComment(WorkComment(cardID: card.id, body: " \n")))
        let original = WorkComment(cardID: card.id, body: " Primeiro ", createdAt: Date(timeIntervalSince1970: 100), updatedAt: Date(timeIntervalSince1970: 100))
        try store.addComment(original)
        let imageComment = WorkComment(cardID: card.id, body: " ", createdAt: Date(timeIntervalSince1970: 200))
        let image = attachment(card: card)
        try store.addComment(imageComment, attachments: [image])
        var detail = try store.detail(cardID: card.id)
        XCTAssertEqual(detail.comments.map(\.id), [original.id, imageComment.id])
        XCTAssertEqual(detail.comments.map(\.body), ["Primeiro", ""])
        XCTAssertEqual(detail.attachments.first?.commentID, imageComment.id)
        XCTAssertThrowsError(try store.updateComment(id: original.id, body: " "))
        XCTAssertThrowsError(try store.deleteAttachment(id: image.id))
        try store.updateComment(id: imageComment.id, body: " Agora tem texto ")
        try store.deleteAttachment(id: image.id)
        detail = try store.detail(cardID: card.id)
        XCTAssertEqual(detail.comments.last?.body, "Agora tem texto")
        XCTAssertTrue(detail.attachments.isEmpty)
        let invalid = WorkComment(cardID: card.id, body: "Não entra")
        XCTAssertThrowsError(try store.addComment(invalid, attachments: [attachment(card: card), attachment(card: other)]))
        XCTAssertEqual(try store.detail(cardID: card.id).comments.count, 2)
        XCTAssertTrue(try store.detail(cardID: card.id).attachments.isEmpty)
        try store.deleteComment(id: original.id)
        XCTAssertEqual(try store.detail(cardID: card.id).card, baselineCard)
        XCTAssertEqual(try store.detail(cardID: other.id).card, baselineOther)
    }

    func testAttachmentBatchFiltersCascadeAndPathSafety() throws {
        let (p, columns) = try project()
        let (otherProject, otherColumns) = try project("Outro")
        let card = try store.createCard(projectID: p.id, columnID: columns[0].id, title: "Com anexos")
        let other = try store.createCard(projectID: otherProject.id, columnID: otherColumns[0].id, title: "Outra")
        let baselineOther = try store.detail(cardID: other.id).card
        let comment = WorkComment(cardID: card.id, body: "Imagem")
        try store.addComment(comment)
        let direct = attachment(card: card)
        let inComment = attachment(card: card, commentID: comment.id)
        let otherImage = attachment(card: other)
        try store.addAttachments([direct, inComment, otherImage])
        XCTAssertEqual(try store.attachments().count, 3)
        XCTAssertEqual(try store.attachments(projectID: p.id).count, 2)
        XCTAssertEqual(try store.attachments(cardID: card.id, commentID: comment.id).map(\.id), [inComment.id])
        XCTAssertTrue(try store.attachments(projectID: otherProject.id, cardID: card.id).isEmpty)
        XCTAssertThrowsError(try store.addAttachments([attachment(card: other, commentID: comment.id)]))
        for path in ["/tmp/file.png", "attachments/../file.png", "attachments/..", "attachments/a/b.png", "attachments\\a.png", "../attachments/a.png"] {
            XCTAssertThrowsError(try store.addAttachments([attachment(card: card, path: path)]))
        }
        let first = attachment(card: card)
        var duplicate = attachment(card: card); duplicate.relativePath = direct.relativePath
        XCTAssertThrowsError(try store.addAttachments([first, duplicate]))
        XCTAssertFalse(try store.attachments().contains { $0.id == first.id })
        XCTAssertEqual(try store.attachments().count, 3)
        try store.deleteComment(id: comment.id)
        XCTAssertEqual(try store.attachments(cardID: card.id).map(\.id), [direct.id])
        try store.deleteProject(id: p.id)
        XCTAssertEqual(try store.attachments().map(\.id), [otherImage.id])
        XCTAssertEqual(try store.snapshot().projects.map(\.id), [otherProject.id])
        XCTAssertEqual(try store.snapshot().projects.map(\.position), [0])
        XCTAssertThrowsError(try store.detail(cardID: card.id))
        XCTAssertEqual(try store.detail(cardID: other.id).card, baselineOther)
    }

    func testPersistenceReopenAndMultipleConnections() throws {
        let (p, columns) = try project()
        var value = try store.createCard(projectID: p.id, columnID: columns[0].id, title: "Persistir")
        value.body = "Após reiniciar"; value.labels = ["Teste"]; value.dueDate = Date(timeIntervalSince1970: 1_800_000_000)
        try store.updateCard(value)
        let check = try store.addCheck(cardID: value.id, title: "Item")
        try store.addComment(WorkComment(cardID: value.id, body: "Comentário"))
        let image = attachment(card: value); try store.addAttachments([image])
        let expected = try store.detail(cardID: value.id)
        let second = try LocalStore(directory: directory)
        XCTAssertEqual(try second.detail(cardID: value.id).card, expected.card)
        XCTAssertEqual(try second.detail(cardID: value.id).checklist.map(\.id), [check.id])
        _ = try second.createCard(projectID: p.id, columnID: columns[0].id, title: "Outra conexão")
        XCTAssertEqual(try active(columns[0].id).map(\.position), [0, 1])
        store = nil
        store = try LocalStore(directory: directory)
        XCTAssertEqual(try store.detail(cardID: value.id).card, expected.card)
        XCTAssertEqual(try store.detail(cardID: value.id).comments, expected.comments)
        XCTAssertEqual(try store.attachments(cardID: value.id), expected.attachments)
    }

    func testSQLiteCompositeForeignKeysAndSchemaVersion() throws {
        let (p, _) = try project()
        let (_, foreignColumns) = try project("Outro")
        let path = directory.appendingPathComponent("trabalho.sqlite3").path
        var connection: OpaquePointer?
        XCTAssertEqual(sqlite3_open_v2(path, &connection, SQLITE_OPEN_READWRITE, nil), SQLITE_OK)
        let database = try XCTUnwrap(connection); defer { sqlite3_close_v2(database) }
        XCTAssertEqual(sqlite3_exec(database, "PRAGMA foreign_keys = ON", nil, nil, nil), SQLITE_OK)
        var statement: OpaquePointer?
        let sql = "INSERT INTO cards(id,project_id,column_id,title,body,labels,is_archived,position,created_at,updated_at) VALUES(?,?,?,'x','','[]',0,0,0,0)"
        XCTAssertEqual(sqlite3_prepare_v2(database, sql, -1, &statement, nil), SQLITE_OK)
        let query = try XCTUnwrap(statement); defer { sqlite3_finalize(query) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (index, value) in [UUID().uuidString, p.id, foreignColumns[0].id].enumerated() {
            _ = value.withCString { sqlite3_bind_text(query, Int32(index + 1), $0, -1, transient) }
        }
        XCTAssertEqual(sqlite3_step(query), SQLITE_CONSTRAINT)
        XCTAssertEqual(sqlite3_extended_errcode(database), 787)
        XCTAssertTrue(try store.snapshot().cards.isEmpty)
        var pragma: OpaquePointer?
        XCTAssertEqual(sqlite3_prepare_v2(database, "PRAGMA user_version", -1, &pragma, nil), SQLITE_OK)
        let version = try XCTUnwrap(pragma); defer { sqlite3_finalize(version) }
        XCTAssertEqual(sqlite3_step(version), SQLITE_ROW)
        XCTAssertEqual(sqlite3_column_int(version, 0), 1)
    }

    func testFutureSchemaFailsClosedWithoutChangingData() throws {
        let (p, columns) = try project()
        let card = try store.createCard(projectID: p.id, columnID: columns[0].id, title: "Não apagar")
        let baselineCard = try store.detail(cardID: card.id).card
        store = nil
        let file = directory.appendingPathComponent("trabalho.sqlite3")
        var connection: OpaquePointer?
        XCTAssertEqual(sqlite3_open_v2(file.path, &connection, SQLITE_OPEN_READWRITE, nil), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(connection, "PRAGMA user_version = 99", nil, nil, nil), SQLITE_OK)
        sqlite3_close_v2(connection)
        let before = try Data(contentsOf: file)
        XCTAssertThrowsError(try LocalStore(directory: directory)) { error in XCTAssertTrue(error.localizedDescription.contains("versão mais recente")) }
        XCTAssertEqual(try Data(contentsOf: file), before)
        XCTAssertEqual(sqlite3_open_v2(file.path, &connection, SQLITE_OPEN_READWRITE, nil), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(connection, "PRAGMA user_version = 1", nil, nil, nil), SQLITE_OK)
        sqlite3_close_v2(connection)
        store = try LocalStore(directory: directory)
        XCTAssertEqual(try store.detail(cardID: card.id).card, baselineCard)
    }
}
