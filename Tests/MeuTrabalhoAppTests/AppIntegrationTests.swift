import XCTest
import AppKit
import MeuTrabalhoCore
@testable import MeuTrabalho

final class AppIntegrationTests: XCTestCase {
    @MainActor
    func testCommentImagesAreCopiedPersistedAndRemovedWithCard() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try makeImage(at: root.appendingPathComponent("original.png"))
        let data = root.appendingPathComponent("data")
        let model = AppModel(dataDirectory: data)
        let project = try XCTUnwrap(model.createProject(name: "Projeto pessoal"))
        var card = try XCTUnwrap(model.createCard(projectID: project.id, columnID: nil))
        card.title = "Revisar tela"
        card.body = "Conferir o espaçamento"
        XCTAssertTrue(model.saveCard(card))
        XCTAssertTrue(model.addComment(cardID: card.id, body: "Imagem de referência", imageURLs: [source]))
        let attachment = try XCTUnwrap(model.detail?.attachments.first)
        let copied = try XCTUnwrap(model.attachmentURL(attachment))
        XCTAssertNotEqual(copied, source)
        try FileManager.default.removeItem(at: source)
        XCTAssertTrue(FileManager.default.fileExists(atPath: copied.path))
        let reopened = try LocalStore(directory: data)
        let detail = try reopened.detail(cardID: card.id)
        XCTAssertEqual(detail.card.title, "Revisar tela")
        XCTAssertEqual(detail.comments.first?.body, "Imagem de referência")
        XCTAssertEqual(detail.attachments.first?.commentID, detail.comments.first?.id)
        XCTAssertTrue(model.deleteCard(id: card.id))
        XCTAssertFalse(FileManager.default.fileExists(atPath: copied.path))
        XCTAssertTrue(try reopened.snapshot().cards.isEmpty)
    }

    @MainActor
    func testFailedDatabaseOrImageImportLeavesNoPartialAttachments() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try makeImage(at: root.appendingPathComponent("original.png"))
        let data = root.appendingPathComponent("data")
        let model = AppModel(dataDirectory: data)
        // Import succeeds, then the database rejects a missing card; the copy must be removed.
        XCTAssertFalse(model.addComment(cardID: UUID().uuidString, body: "Teste", imageURLs: [source]))
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: data.appendingPathComponent("attachments").path).isEmpty)
        let project = try XCTUnwrap(model.createProject(name: "Teste"))
        let card = try XCTUnwrap(model.createCard(projectID: project.id, columnID: nil))
        let invalid = root.appendingPathComponent("not-image.png")
        try Data("not an image".utf8).write(to: invalid)
        // A later invalid image must also remove the first successful temporary copy.
        XCTAssertFalse(model.addComment(cardID: card.id, body: "Teste", imageURLs: [source, invalid]))
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: data.appendingPathComponent("attachments").path).isEmpty)
        XCTAssertTrue(try LocalStore(directory: data).detail(cardID: card.id).comments.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
        XCTAssertNotNil(model.errorMessage)
    }

    private func makeImage(at url: URL) throws -> URL {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        try bitmap.representation(using: .png, properties: [:])!.write(to: url)
        return url
    }
}
