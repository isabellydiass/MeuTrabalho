import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
import MeuTrabalhoCore
@testable import MeuTrabalhoImages

final class ImageStoreTests: XCTestCase {
    private var root: URL!
    private var dataDirectory: URL!
    private let cardID = UUID().uuidString

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("MeuTrabalho-ImagesTests-\(UUID().uuidString)", isDirectory: true)
        dataDirectory = root.appendingPathComponent("app", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let root { try? FileManager.default.removeItem(at: root) }
    }

    private func fixture(type: String = UTType.png.identifier, width: Int = 96, height: Int = 48) throws -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                              bytesPerRow: width * 4, space: colorSpace,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0.1, green: 0.55, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try XCTUnwrap(context.makeImage())
        let bytes = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(bytes, type as CFString, 1, nil) else {
            if type == UTType.heic.identifier { throw XCTSkip("Codificador HEIC indisponível nesta máquina.") }
            throw WorkError.message("Não foi possível preparar a imagem sintética do teste.")
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            if type == UTType.heic.identifier { throw XCTSkip("O sistema não conseguiu codificar a imagem HEIC sintética.") }
            throw WorkError.message("Falha ao codificar a imagem sintética do teste.")
        }
        return bytes as Data
    }

    private func children(_ url: URL) throws -> Set<String> {
        Set(try FileManager.default.contentsOfDirectory(atPath: url.path))
    }

    func testFileImportCopiesOriginalAndSurvivesDeletingSource() throws {
        let store = try ImageStore(dataDirectory: dataDirectory)
        let original = try fixture()
        let source = root.appendingPathComponent("Captura original.png")
        try original.write(to: source)
        let commentID = UUID().uuidString
        let attachment = try store.importFile(source, cardID: cardID, commentID: commentID)
        let managed = try XCTUnwrap(store.url(for: attachment))
        XCTAssertEqual(attachment.originalName, "Captura original.png")
        XCTAssertEqual(attachment.cardID, cardID)
        XCTAssertEqual(attachment.commentID, commentID)
        XCTAssertEqual(attachment.relativePath, "attachments/\(attachment.id).png")
        XCTAssertNotNil(UUID(uuidString: attachment.id))
        XCTAssertEqual(try Data(contentsOf: source), original, "Importar nunca move nem modifica a fonte.")
        XCTAssertEqual(try Data(contentsOf: managed), original, "PNG deve preservar os bytes originais.")
        try FileManager.default.removeItem(at: source)
        XCTAssertEqual(try Data(contentsOf: managed), original)
        XCTAssertNotNil(store.thumbnail(for: attachment))
    }

    func testActualContentDeterminesExtensionAndNameCannotAffectPath() throws {
        let store = try ImageStore(dataDirectory: dataDirectory)
        let png = try fixture()
        let attachment = try store.importData(png, suggestedName: "../../nome falso.jpeg", cardID: cardID)
        XCTAssertEqual(attachment.originalName, "../../nome falso.jpeg")
        XCTAssertEqual(attachment.relativePath, "attachments/\(attachment.id).png")
        let url = try XCTUnwrap(store.url(for: attachment))
        XCTAssertEqual(url.deletingLastPathComponent().standardizedFileURL, dataDirectory.appendingPathComponent("attachments", isDirectory: true).resolvingSymlinksInPath().standardizedFileURL)
        XCTAssertEqual(try Data(contentsOf: url), png)
        let disguised = root.appendingPathComponent("imagem.jpg")
        try png.write(to: disguised)
        XCTAssertTrue(try store.importFile(disguised, cardID: cardID).relativePath.hasSuffix(".png"))
    }

    func testJPEGAndHEICPreserveOriginalBytes() throws {
        let store = try ImageStore(dataDirectory: dataDirectory)
        for (type, ext) in [(UTType.jpeg.identifier, "jpg"), (UTType.heic.identifier, "heic")] {
            let original = try fixture(type: type)
            let source = root.appendingPathComponent("Fotografia.\(ext)")
            try original.write(to: source)
            let attachment = try store.importFile(source, cardID: cardID)
            XCTAssertTrue(attachment.relativePath.hasSuffix(".\(ext)"))
            XCTAssertEqual(try Data(contentsOf: XCTUnwrap(store.url(for: attachment))), original)
            XCTAssertEqual(try Data(contentsOf: source), original)
            XCTAssertNotNil(store.thumbnail(for: attachment))
            let tiny = try XCTUnwrap(store.thumbnail(for: attachment, maxDimension: 1))
            XCTAssertEqual(tiny.size, NSSize(width: 1, height: 1), "HEIC válido também aceita miniaturas mínimas.")
        }
    }

    func testTIFFClipboardIsConvertedToRealPNGButTIFFFileIsRejected() throws {
        let store = try ImageStore(dataDirectory: dataDirectory)
        let tiff = try fixture(type: UTType.tiff.identifier)
        let original = tiff
        let source = root.appendingPathComponent("clipboard.tiff")
        try tiff.write(to: source)
        XCTAssertThrowsError(try store.importFile(source, cardID: cardID))
        let attachment = try store.importData(tiff, suggestedName: "Imagem colada.tiff", cardID: cardID)
        let url = try XCTUnwrap(store.url(for: attachment))
        XCTAssertEqual(attachment.originalName, "Imagem colada.tiff")
        XCTAssertTrue(attachment.relativePath.hasSuffix(".png"))
        let bytes = try Data(contentsOf: url)
        let decoded = try XCTUnwrap(CGImageSourceCreateWithData(bytes as CFData, nil))
        XCTAssertEqual(CGImageSourceGetType(decoded) as String?, UTType.png.identifier)
        XCTAssertNotEqual(bytes, original)
        XCTAssertEqual(try Data(contentsOf: source), original)
        XCTAssertEqual(tiff, original)
    }

    func testInvalidDataAndFakeExtensionDoNotLeaveFiles() throws {
        let store = try ImageStore(dataDirectory: dataDirectory)
        let folder = dataDirectory.appendingPathComponent("attachments")
        let valid = try store.importData(fixture(), suggestedName: "válida.png", cardID: cardID)
        let before = try children(folder)
        let fake = root.appendingPathComponent("falsa.png")
        try Data("Isto é texto, não uma imagem.".utf8).write(to: fake)
        XCTAssertThrowsError(try store.importFile(fake, cardID: cardID))
        XCTAssertThrowsError(try store.importData(Data(), suggestedName: "vazia.png", cardID: cardID))
        XCTAssertThrowsError(try store.importData(Data([137,80,78,71,13,10,26,10]), suggestedName: "truncada.png", cardID: cardID))
        XCTAssertEqual(try children(folder), before)
        XCTAssertNotNil(store.url(for: valid))
        XCTAssertTrue(FileManager.default.fileExists(atPath: fake.path))
    }

    func testBothImportPathsEnforce25MiBBeforeDecoding() throws {
        let store = try ImageStore(dataDirectory: dataDirectory)
        let oversized = Data(repeating: 0, count: 25 * 1024 * 1024 + 1)
        let source = root.appendingPathComponent("grande.png")
        try oversized.write(to: source)
        XCTAssertThrowsError(try store.importData(oversized, suggestedName: "grande.png", cardID: cardID)) { error in
            XCTAssertTrue(error.localizedDescription.contains("25 MB"))
        }
        XCTAssertThrowsError(try store.importFile(source, cardID: cardID)) { error in
            XCTAssertTrue(error.localizedDescription.contains("25 MB"))
        }
        XCTAssertEqual(try children(dataDirectory.appendingPathComponent("attachments")), [])
        XCTAssertEqual(try source.resourceValues(forKeys: [.fileSizeKey]).fileSize, oversized.count)
    }

    func testTraversalAndUnmanagedNamesCannotReadOrRemoveOtherFiles() throws {
        let store = try ImageStore(dataDirectory: dataDirectory)
        let bytes = try fixture()
        let outside = root.appendingPathComponent("outside.png")
        try bytes.write(to: outside)
        let uuid = UUID().uuidString
        let paths = [outside.path, "../outside.png", "attachments/../outside.png", "attachments//\(uuid).png",
                     "attachments/\(uuid).png/../../outside.png", "attachments\\\(uuid).png", "attachments/manual.png"]
        for path in paths {
            let attachment = CardAttachment(cardID: cardID, originalName: "Imagem", relativePath: path)
            XCTAssertNil(store.url(for: attachment), path)
            XCTAssertNil(store.thumbnail(for: attachment), path)
            XCTAssertThrowsError(try store.remove(attachment), path)
            XCTAssertEqual(try Data(contentsOf: outside), bytes)
        }
    }

    func testSymlinkToOutsideIsNotOpenedOrRemoved() throws {
        let store = try ImageStore(dataDirectory: dataDirectory)
        let bytes = try fixture()
        let outside = root.appendingPathComponent("outside.png")
        try bytes.write(to: outside)
        let name = "\(UUID().uuidString).png"
        let link = dataDirectory.appendingPathComponent("attachments/\(name)")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)
        let attachment = CardAttachment(cardID: cardID, originalName: "Imagem", relativePath: "attachments/\(name)")
        XCTAssertNil(store.url(for: attachment))
        XCTAssertNil(store.thumbnail(for: attachment))
        XCTAssertThrowsError(try store.remove(attachment))
        XCTAssertEqual(try Data(contentsOf: outside), bytes)
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: link.path), outside.path)
    }

    func testSymlinkedAttachmentsDirectoryIsRejectedInitiallyAndAfterInitialization() throws {
        let outside = root.appendingPathComponent("outside", isDirectory: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
        let folder = dataDirectory.appendingPathComponent("attachments", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: folder, withDestinationURL: outside)
        XCTAssertThrowsError(try ImageStore(dataDirectory: dataDirectory))
        try FileManager.default.removeItem(at: folder)
        let store = try ImageStore(dataDirectory: dataDirectory)
        let attachment = try store.importData(fixture(), suggestedName: "Original.png", cardID: cardID)
        let savedDirectory = root.appendingPathComponent("saved-attachments", isDirectory: true)
        try FileManager.default.moveItem(at: folder, to: savedDirectory)
        try FileManager.default.createSymbolicLink(at: folder, withDestinationURL: outside)
        let outsideCopy = outside.appendingPathComponent(URL(fileURLWithPath: attachment.relativePath).lastPathComponent)
        let sentinel = Data("Nunca remover este arquivo externo".utf8)
        try sentinel.write(to: outsideCopy)
        XCTAssertNil(store.url(for: attachment))
        XCTAssertThrowsError(try store.remove(attachment))
        XCTAssertThrowsError(try store.importData(fixture(), suggestedName: "Nova.png", cardID: cardID))
        XCTAssertEqual(try Data(contentsOf: outsideCopy), sentinel)
        XCTAssertEqual(try children(outside), [outsideCopy.lastPathComponent])
    }

    func testThumbnailIsBoundedNSImageAndCacheCannotResurrectDeletedFile() throws {
        let store = try ImageStore(dataDirectory: dataDirectory)
        let attachment = try store.importData(fixture(width: 1024, height: 512), suggestedName: "Grande.png", cardID: cardID)
        let thumbnail: NSImage = try XCTUnwrap(store.thumbnail(for: attachment))
        let image = try XCTUnwrap(thumbnail.cgImage(forProposedRect: nil, context: nil, hints: nil))
        XCTAssertEqual(image.width, 320)
        XCTAssertEqual(image.height, 160)
        XCTAssertTrue(thumbnail === store.thumbnail(for: attachment))
        let small = try XCTUnwrap(store.thumbnail(for: attachment, maxDimension: 64))
        XCTAssertEqual(small.size.width, 64)
        XCTAssertEqual(small.size.height, 32)
        let bounded = try XCTUnwrap(store.thumbnail(for: attachment, maxDimension: 10000))
        XCTAssertLessThanOrEqual(max(bounded.size.width, bounded.size.height), 320)
        XCTAssertNil(store.thumbnail(for: attachment, maxDimension: 0))
        try store.remove(attachment)
        XCTAssertNil(store.url(for: attachment))
        XCTAssertNil(store.thumbnail(for: attachment))
        XCTAssertNoThrow(try store.remove(attachment), "Arquivo já ausente deve ser idempotente.")
    }

    func testFailedAtomicWriteLeavesExistingAttachmentsAndSourceIntact() throws {
        let store = try ImageStore(dataDirectory: dataDirectory)
        let bytes = try fixture()
        let source = root.appendingPathComponent("fonte.png")
        try bytes.write(to: source)
        let existing = try store.importFile(source, cardID: cardID)
        let folder = dataDirectory.appendingPathComponent("attachments", isDirectory: true)
        let before = try children(folder)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path) }
        XCTAssertThrowsError(try store.importFile(source, cardID: cardID))
        XCTAssertEqual(try children(folder), before, "Falha não deve deixar staging nem apagar imagens existentes.")
        XCTAssertEqual(try Data(contentsOf: source), bytes)
        XCTAssertNotNil(store.url(for: existing))
    }
}
