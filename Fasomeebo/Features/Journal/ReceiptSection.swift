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

private struct ReceiptThumbnail: View {
    let receipt: Attachment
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
        .frame(width: 36, height: 36)
        .clipShape(.rect(cornerRadius: 4))
        .accessibilityHidden(true)
        .task(id: receipt.id) {
            guard receipt.mimeType != "application/pdf",
                  let source = CGImageSourceCreateWithData(receipt.data as CFData, nil) else { return }
            image = ReceiptFile.thumbnail(source, maxPixels: 144)
        }
    }
}
