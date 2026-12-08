import SwiftUI
import AppKit
import MeuTrabalhoCore

struct CardImageSection: View {
    @EnvironmentObject var model: AppModel
    let cardID: String
    let attachments: [CardAttachment]
    let readOnly: Bool
    @State private var targeted = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Imagens", systemImage: "photo.on.rectangle").font(.headline)
                Spacer()
                if !readOnly {
                    Button { let urls = ViewImagePicker.choose(); if !urls.isEmpty { _ = model.attachFiles(urls, cardID: cardID, commentID: nil) } } label: { Label("Importar", systemImage: "plus") }
                    Button { _ = model.pasteImage(cardID: cardID, commentID: nil) } label: { Label("Colar imagem", systemImage: "doc.on.clipboard") }
                }
            }
            AttachmentGrid(attachments: attachments, readOnly: readOnly)
            if !readOnly {
                VStack(spacing: 7) {
                    Image(systemName: "square.and.arrow.down").font(.title3)
                    Text("Solte imagens aqui ou use Importar").font(.callout)
                    Text("PNG, JPEG ou HEIC. Para colar com ⌘V, selecione esta área.").font(.caption)
                }
                .foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(20)
                .background(targeted ? Color.green.opacity(0.08) : Color.clear, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(targeted || focused ? Color.green : Color.primary.opacity(0.15), style: StrokeStyle(lineWidth: 1, dash: [5])))
                .contentShape(Rectangle()).focusable().focused($focused)
                .onTapGesture { focused = true }
                .onPasteCommand(of: [.png, .jpeg, .tiff, .heic]) { _ in _ = model.pasteImage(cardID: cardID, commentID: nil) }
                .dropDestination(for: URL.self) { urls, _ in model.attachFiles(urls, cardID: cardID, commentID: nil) } isTargeted: { targeted = $0 }
                .accessibilityLabel("Área para soltar ou colar imagens")
            }
        }
    }
}

struct AttachmentGrid: View {
    @EnvironmentObject var model: AppModel
    let attachments: [CardAttachment]
    let readOnly: Bool
    @State private var confirmation: ViewConfirmation?
    private let columns = [GridItem(.adaptive(minimum: 130, maximum: 180), spacing: 12)]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
            ForEach(attachments) { attachment in
                Button { open(attachment) } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        thumbnail(attachment).frame(height: 100).frame(maxWidth: .infinity)
                            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        Text(attachment.originalName).font(.caption).lineLimit(1).foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain).help(attachment.originalName)
                .accessibilityLabel("Abrir imagem \(attachment.originalName)")
                .contextMenu {
                    Button("Abrir imagem") { open(attachment) }
                    Button("Mostrar no Finder") { if let url = model.attachmentURL(attachment) { ViewImagePicker.reveal(url) } }
                    if !readOnly {
                        Divider()
                        Button("Remover imagem…", role: .destructive) {
                            confirmation = ViewConfirmation(title: "Remover imagem?", message: "A cópia gerenciada de “\(attachment.originalName)” será excluída. O arquivo original não será alterado.", actionTitle: "Remover imagem") { _ = model.deleteAttachment(attachment) }
                        }
                    }
                }
            }
        }.workConfirmation($confirmation)
    }

    @ViewBuilder private func thumbnail(_ attachment: CardAttachment) -> some View {
        if let image = model.thumbnail(attachment) { Image(nsImage: image).resizable().scaledToFit() }
        else { Image(systemName: "photo.badge.exclamationmark").font(.title).foregroundStyle(.secondary) }
    }

    private func open(_ attachment: CardAttachment) {
        if let url = model.attachmentURL(attachment) { NSWorkspace.shared.open(url) }
    }
}
