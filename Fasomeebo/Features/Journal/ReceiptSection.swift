import ImageIO
import SwiftUI

struct ReceiptSection: View {
    let receipts: [Attachment]
    let isAdding: Bool
    let failure: String?
    let add: () -> Void
    let open: (Attachment) -> Void
    let delete: (Attachment) -> Void

    var body: some View {
        Section {
            ForEach(receipts) { receipt in
                HStack {
                    Button { open(receipt) } label: {
                        HStack {
                            ReceiptThumbnail(receipt: receipt)
                            Text(receipt.fileName).lineLimit(1).truncationMode(.middle)
                            Spacer(minLength: 0)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .help("Afficher")
                    Button("Supprimer…", systemImage: "trash") { delete(receipt) }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("Supprimer…")
                        .accessibilityLabel("Supprimer «\u{00A0}\(receipt.fileName)\u{00A0}»")
                }
            }
            HStack {
                Button("Ajouter un justificatif…", action: add).disabled(isAdding)
                if isAdding { ProgressView().controlSize(.small) }
            }
            if let failure { ErrorLabel(message: failure) }
        } header: {
            Text("Justificatifs")
        } footer: {
            Text("Photos ou PDF. Vous pouvez aussi les glisser sur cette page. Les photos sont réduites et leur lieu de prise de vue est effacé.")
                .foregroundStyle(.secondary)
        }
    }
}

struct ReceiptThumbnail: View {
    let receipt: Attachment
    var size = CGSize(width: 36, height: 36)
    @State private var image: CGImage?

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 2).resizable().scaledToFill()
            } else {
                Image(systemName: receipt.mimeType == "application/pdf" ? "doc.text" : "photo")
                    .font(.title2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size.width, height: size.height)
        .background(.quaternary.opacity(image == nil && size.width > 36 ? 0.5 : 0))
        .clipShape(.rect(cornerRadius: 4))
        .accessibilityHidden(true)
        .task(id: receipt.id) {
            guard receipt.mimeType != "application/pdf" else { return }
            // Twice the size for the screen, and again for a long photo cut to fill the frame.
            let data = receipt.data, maxPixels = Int(size.width) * 4
            image = await Task.detached {
                CGImageSourceCreateWithData(data as CFData, nil).flatMap { ReceiptFile.thumbnail($0, maxPixels: maxPixels) }
            }.value
        }
    }
}
