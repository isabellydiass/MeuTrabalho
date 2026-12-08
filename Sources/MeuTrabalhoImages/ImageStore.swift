import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers
import MeuTrabalhoCore

/// Cópias locais gerenciadas. Os nomes fornecidos pelo usuário são somente metadados.
public final class ImageStore {
    private static let maximumBytes = 25 * 1024 * 1024
    private static let maximumThumbnailDimension = 320
    private let directory: URL
    private let fileManager = FileManager.default
    private let cache = NSCache<NSString, NSImage>()

    public init(dataDirectory: URL) throws {
        guard dataDirectory.isFileURL else {
            throw WorkError.message("A pasta de imagens precisa estar neste computador.")
        }
        let base = dataDirectory.standardizedFileURL.resolvingSymlinksInPath()
        let target = base.appendingPathComponent("attachments", isDirectory: true)
        guard (try? FileManager.default.destinationOfSymbolicLink(atPath: target.path)) == nil else {
            throw WorkError.message("A pasta de imagens não pode ser um link simbólico.")
        }
        do {
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            let values = try target.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard values.isDirectory == true, values.isSymbolicLink != true,
                  target.resolvingSymlinksInPath().standardizedFileURL == target.standardizedFileURL else {
                throw WorkError.message("A pasta de imagens não é segura para salvar arquivos.")
            }
        } catch let error as WorkError {
            throw error
        } catch {
            throw WorkError.message("Não foi possível preparar a pasta de imagens.")
        }
        directory = target.standardizedFileURL
        cache.countLimit = 128
        cache.totalCostLimit = 32 * 1024 * 1024
    }

    public func importFile(_ source: URL, cardID: String, commentID: String? = nil) throws -> CardAttachment {
        guard source.isFileURL else { throw WorkError.message("Selecione uma imagem salva neste computador.") }
        let bytes: Data
        do {
            let readable = source.resolvingSymlinksInPath()
            let values = try readable.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values.isRegularFile == true else { throw WorkError.message("Selecione um arquivo de imagem válido.") }
            guard let size = values.fileSize, size <= Self.maximumBytes else { throw Self.sizeError }
            bytes = try Data(contentsOf: readable, options: .mappedIfSafe)
        } catch let error as WorkError {
            throw error
        } catch {
            throw WorkError.message("Não foi possível ler a imagem selecionada.")
        }
        return try save(bytes, originalName: source.lastPathComponent, cardID: cardID,
                        commentID: commentID, allowTIFF: false)
    }

    public func importData(_ data: Data, suggestedName: String, cardID: String,
                           commentID: String? = nil) throws -> CardAttachment {
        try save(data, originalName: suggestedName, cardID: cardID, commentID: commentID, allowTIFF: true)
    }

    public func url(for attachment: CardAttachment) -> URL? {
        managedURL(relativePath: attachment.relativePath, requireExisting: true)
    }

    public func thumbnail(for attachment: CardAttachment, maxDimension: Int = 320) -> NSImage? {
        guard maxDimension > 0, let url = url(for: attachment) else { return nil }
        let dimension = min(maxDimension, Self.maximumThumbnailDimension)
        let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        let key = "\(attachment.relativePath)|\(dimension)|\(values?.fileSize ?? 0)|\(values?.contentModificationDate?.timeIntervalSince1970 ?? 0)" as NSString
        if let existing = cache.object(forKey: key) { return existing }
        guard let source = CGImageSourceCreateWithURL(url as CFURL,
                                                      [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = Self.decodedThumbnail(source, dimension: dimension) else { return nil }
        let thumbnail = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
        cache.setObject(thumbnail, forKey: key, cost: image.width * image.height * 4)
        return thumbnail
    }

    public func remove(_ attachment: CardAttachment) throws {
        guard let url = managedURL(relativePath: attachment.relativePath, requireExisting: false) else {
            throw WorkError.message("O arquivo não pertence à pasta de imagens do aplicativo.")
        }
        guard fileManager.fileExists(atPath: url.path) else { return }
        do { try fileManager.removeItem(at: url); cache.removeAllObjects() }
        catch { throw WorkError.message("Não foi possível remover a imagem do computador.") }
    }

    private static var sizeError: WorkError { .message("Cada imagem pode ter no máximo 25 MB.") }

    private func safeDirectory() -> Bool {
        guard (try? fileManager.destinationOfSymbolicLink(atPath: directory.path)) == nil,
              directory.resolvingSymlinksInPath().standardizedFileURL == directory,
              let values = try? directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]) else { return false }
        return values.isDirectory == true && values.isSymbolicLink != true
    }

    private func managedURL(relativePath: String, requireExisting: Bool) -> URL? {
        guard safeDirectory(), !relativePath.hasPrefix("/"), !relativePath.contains("\\"),
              !relativePath.contains("\0") else { return nil }
        let parts = relativePath.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0] == "attachments" else { return nil }
        let name = String(parts[1])
        let nameURL = URL(fileURLWithPath: name)
        guard UUID(uuidString: nameURL.deletingPathExtension().lastPathComponent) != nil,
              ["png", "jpg", "jpeg", "heic"].contains(nameURL.pathExtension.lowercased()) else { return nil }
        let result = directory.appendingPathComponent(name, isDirectory: false)
        guard result.deletingLastPathComponent().standardizedFileURL == directory,
              (try? fileManager.destinationOfSymbolicLink(atPath: result.path)) == nil,
              result.resolvingSymlinksInPath().standardizedFileURL == result.standardizedFileURL else { return nil }
        if fileManager.fileExists(atPath: result.path) {
            guard let values = try? result.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
                  values.isRegularFile == true, values.isSymbolicLink != true else { return nil }
        } else if requireExisting { return nil }
        return result
    }

    private func save(_ input: Data, originalName: String, cardID: String, commentID: String?,
                      allowTIFF: Bool) throws -> CardAttachment {
        guard input.count <= Self.maximumBytes else { throw Self.sizeError }
        guard !input.isEmpty,
              let source = CGImageSourceCreateWithData(input as CFData,
                                                        [kCGImageSourceShouldCache: false] as CFDictionary),
              let type = CGImageSourceGetType(source) as String?,
              CGImageSourceGetCount(source) > 0,
              CGImageSourceGetStatus(source) == .statusComplete,
              Self.decodedThumbnail(source, dimension: 64) != nil else {
            throw WorkError.message("O arquivo não contém uma imagem válida.")
        }
        var data = input
        let ext: String
        switch type {
        case UTType.png.identifier: ext = "png"
        case UTType.jpeg.identifier: ext = "jpg"
        case UTType.heic.identifier: ext = "heic"
        case UTType.tiff.identifier where allowTIFF:
            data = try Self.pngData(from: source); ext = "png"
        default:
            throw WorkError.message("Use imagens PNG, JPEG ou HEIC. Imagens TIFF podem ser coladas.")
        }
        guard data.count <= Self.maximumBytes else { throw Self.sizeError }
        guard !originalName.contains("\0") else { throw WorkError.message("O nome da imagem é inválido.") }
        guard safeDirectory() else { throw WorkError.message("A pasta de imagens está indisponível ou não é segura.") }
        let id = UUID().uuidString
        let relativePath = "attachments/\(id).\(ext)"
        let destination = directory.appendingPathComponent("\(id).\(ext)")
        let staging = directory.appendingPathComponent(".\(UUID().uuidString).importing")
        defer {
            // Esta URL aleatória é criada somente nesta operação; nunca limpar arquivos de terceiros.
            if safeDirectory(), (try? fileManager.destinationOfSymbolicLink(atPath: staging.path)) == nil {
                try? fileManager.removeItem(at: staging)
            }
        }
        do {
            try data.write(to: staging, options: .atomic)
            try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: staging.path)
            guard safeDirectory() else { throw WorkError.message("A pasta de imagens foi alterada durante a importação.") }
            try fileManager.moveItem(at: staging, to: destination)
        } catch let error as WorkError {
            throw error
        } catch {
            throw WorkError.message("Não foi possível salvar a imagem no computador.")
        }
        let displayName = originalName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Imagem.\(ext)" : originalName
        return CardAttachment(id: id, cardID: cardID, commentID: commentID,
                              originalName: displayName, relativePath: relativePath)
    }

    private static func decodedThumbnail(_ source: CGImageSource, dimension: Int) -> CGImage? {
        // O decoder HEIC pode recusar destinos de 1–2 pixels embora o arquivo seja válido.
        // Decodificar uma miniatura pequena e reduzi-la mantém a API e o uso de memória limitados.
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(16, dimension)
        ] as CFDictionary) else { return nil }
        guard max(image.width, image.height) > dimension else { return image }
        let ratio = Double(dimension) / Double(max(image.width, image.height))
        let width = max(1, Int((Double(image.width) * ratio).rounded(.down)))
        let height = max(1, Int((Double(image.height) * ratio).rounded(.down)))
        guard let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    private static func pngData(from source: CGImageSource) throws -> Data {
        guard let image = CGImageSourceCreateImageAtIndex(source, 0,
                                                         [kCGImageSourceShouldCache: false] as CFDictionary) else {
            throw WorkError.message("Não foi possível converter a imagem colada para PNG.")
        }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            throw WorkError.message("Não foi possível preparar a imagem colada.")
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw WorkError.message("Não foi possível salvar a imagem colada em PNG.")
        }
        return data as Data
    }
}
