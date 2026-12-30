import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import SwiftData
import Testing
import UniformTypeIdentifiers
@testable import Fasomeebo

@MainActor
struct ReceiptTests {
    private let day = Day(rawValue: 20260110)!

    /// A red picture, or a fully transparent one.
    private func picture(
        _ width: Int, _ height: Int, type: UTType = .jpeg, alpha: CGFloat = 1, properties: [CFString: Any] = [:]
    ) -> Data {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: alpha))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, properties as CFDictionary)
        CGImageDestinationFinalize(destination)
        return data as Data
    }

    private func properties(_ data: Data) throws -> [CFString: Any] {
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        return try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
    }

    private func size(_ data: Data) throws -> [Int?] {
        let properties = try properties(data)
        return [properties[kCGImagePropertyPixelWidth] as? Int, properties[kCGImagePropertyPixelHeight] as? Int]
    }

    private var pdf: Data {
        let document = PDFDocument()
        document.insert(PDFPage(), at: 0)
        return document.dataRepresentation()!
    }

    @Test func photoIsReducedTurnedUprightAndLosesItsLocation() throws {
        let original = picture(3_000, 1_500, properties: [
            kCGImagePropertyOrientation: 6,
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 12.25, kCGImagePropertyGPSLatitudeRef: "N",
                kCGImagePropertyGPSLongitude: 2.36, kCGImagePropertyGPSLongitudeRef: "W",
            ],
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: "secret"],
        ])
        #expect(try properties(original)[kCGImagePropertyGPSDictionary] != nil)

        let receipt = try ReceiptFile(name: "IMG_1.HEIC", data: original)
        #expect(receipt.name == "IMG_1.jpg" && receipt.mimeType == "image/jpeg")
        #expect(try size(receipt.data) == [1_000, 2_000])
        let kept = try properties(receipt.data)
        #expect(kept[kCGImagePropertyGPSDictionary] == nil)
        #expect(kept[kCGImagePropertyOrientation] as? Int ?? 1 == 1)
        #expect((kept[kCGImagePropertyExifDictionary] as? [CFString: Any])?[kCGImagePropertyExifUserComment] == nil)
    }

    @Test func smallPhotoKeepsItsSizeAndTransparencyTurnsWhite() throws {
        let receipt = try ReceiptFile(name: "scan.png", data: picture(40, 30, type: .png, alpha: 0))
        #expect(try size(receipt.data) == [40, 30])
        let image = try #require(NSBitmapImageRep(data: receipt.data)?.colorAt(x: 20, y: 15))
        #expect(image.redComponent > 0.98 && image.greenComponent > 0.98 && image.blueComponent > 0.98)
    }

    @Test func pdfIsKeptAsItIsAndOtherFilesAreRefused() throws {
        let pdf = pdf
        let receipt = try ReceiptFile(name: "facture", data: pdf)
        #expect(receipt.data == pdf && receipt.name == "facture.pdf" && receipt.mimeType == "application/pdf")
        #expect(throws: ReceiptError.unreadable("a.jpg")) { try ReceiptFile(name: "a.jpg", data: Data("texte".utf8)) }
        #expect(throws: ReceiptError.unreadable("b.pdf")) { try ReceiptFile(name: "b.pdf", data: Data("%PDF-1.4".utf8)) }
    }

    /// The acceptance rule: a photo is attached, exported and restored.
    @Test func receiptsAreStoredExportedRestoredAndDeleted() throws {
        let container = try Store.inMemory()
        let repository = Repository(container)
        let owner = try repository.seedOwner()
        let issa = try repository.addPerson(name: "Issa", role: .manager)
        let project = try repository.addProject(name: "Verger", kind: .plantation, startDay: day)
        let transfer = try repository.save(TransferFields(
            day: day, sender: owner, recipient: issa, amount: Money(minor: 5, currency: .xof), receivedXOF: 5))
        let expense = try repository.save(
            ExpenseFields(day: day, amountXOF: 3, project: project, payer: issa, category: .labour))
        try repository.add([ReceiptFile(name: "a.png", data: picture(40, 30, type: .png)), ReceiptFile(name: "b.pdf", data: pdf)], to: expense)
        try repository.add([ReceiptFile(name: "c.pdf", data: pdf)], to: transfer)
        #expect(Set(JournalEntry.expense(expense).receipts.map(\.fileName)) == ["a.jpg", "b.pdf"])

        let folder = FileManager.default.temporaryDirectory.appending(path: "ReceiptTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let written = try BackupFolder.write(
            repository.backupContent(), attachments: repository.attachments(), into: folder, on: day)
        let restored = Repository(try Store.inMemory())
        try restored.restore(CheckedBackup(folder: written))
        #expect(try restored.backupContent() == repository.backupContent())
        #expect(try restored.attachments().map(\.data) == repository.attachments().map(\.data))

        let photo = try #require(JournalEntry.expense(expense).receipts.first { $0.fileName == "a.jpg" })
        try repository.delete(photo)
        #expect(JournalEntry.expense(expense).receipts.map(\.fileName) == ["b.pdf"])
        try repository.delete(expense)
        #expect(try repository.attachments().map(\.fileName) == ["c.pdf"])
        // Its files may still have been loading.
        try repository.add([ReceiptFile(name: "d.pdf", data: pdf)], to: expense)
        #expect(try repository.attachments().count == 1)
    }

    @Test func previewStaysInItsFolder() throws {
        let receipt = Attachment(fileName: "../../x.pdf", mimeType: "application/pdf", data: Data([1]), sha256: "")
        let url = try ReceiptPreview.write(receipt)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        #expect(url.deletingLastPathComponent().lastPathComponent == receipt.id.uuidString)
        #expect(try Data(contentsOf: url) == Data([1]))
    }
}
