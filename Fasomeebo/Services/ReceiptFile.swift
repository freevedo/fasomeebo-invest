import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

enum ReceiptError: LocalizedError, Equatable {
    case unreadable(String)

    var errorDescription: String? {
        switch self {
        case .unreadable(let name):
            String(localized: "«\u{00A0}\(name)\u{00A0}» n’est pas une photo ou un PDF lisible. Rien n’a été ajouté.")
        }
    }
}

/// A photo or PDF chosen by the owner, ready to be stored. A PDF is kept as it is. A photo becomes
/// a JPEG of at most 2,000 px, drawn anew so that none of its metadata, such as the location, is kept.
struct ReceiptFile: Sendable {
    static let maxPixels = 2_000

    let name: String
    let mimeType: String
    let data: Data

    init(url: URL) throws {
        // Files from the open panel need this; for dropped ones it may return false and still be readable.
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        try self.init(name: url.lastPathComponent, data: Data(contentsOf: url))
    }

    init(name: String, data: Data) throws {
        // PDF first: ImageIO would read one too, as a picture of its first page.
        if data.prefix(1_024).range(of: Data("%PDF-".utf8)) != nil {
            guard PDFDocument(data: data) != nil else { throw ReceiptError.unreadable(name) }
            self.init(name: Self.name(name, extension: "pdf"), mimeType: "application/pdf", data: data)
        } else {
            guard let jpeg = Self.jpeg(data) else { throw ReceiptError.unreadable(name) }
            self.init(name: Self.name(name, extension: "jpg"), mimeType: "image/jpeg", data: jpeg)
        }
    }

    private init(name: String, mimeType: String, data: Data) {
        self.name = name
        self.mimeType = mimeType
        self.data = data
    }

    private static func name(_ name: String, extension ext: String) -> String {
        (name as NSString).deletingPathExtension + "." + ext
    }

    private static func jpeg(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = thumbnail(source, maxPixels: maxPixels),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        // JPEG has no transparency, which would turn black.
        let area = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(area)
        context.draw(image, in: area)

        let output = NSMutableData()
        guard let drawn = context.makeImage(),
              let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, drawn, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? output as Data : nil
    }

    /// Upright, and never larger than the original.
    static func thumbnail(_ source: CGImageSource, maxPixels: Int) -> CGImage? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: min(maxPixels, max(width, height)),
        ] as CFDictionary)
    }
}

/// Copies for the preview, which can only show files.
enum ReceiptPreview {
    private static var folder: URL {
        FileManager.default.temporaryDirectory.appending(path: "Receipts", directoryHint: .isDirectory)
    }

    static func write(_ attachment: Attachment) throws -> URL {
        let own = folder.appending(path: attachment.id.uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
        // The name may come from a restored file: it must not lead to another folder.
        let url = own.appending(path: attachment.fileName.replacingOccurrences(of: "/", with: "-"))
        try attachment.data.write(to: url)
        return url
    }

    /// At launch rather than on closing: a receipt opened in Preview still needs its file.
    static func removeAll() { try? FileManager.default.removeItem(at: folder) }
}
