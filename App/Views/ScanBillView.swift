import PhotosUI
import SwiftUI

/// Camera / photo → Vision OCR → on-device LLM → review form.
struct ScanBillView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AIService.self) private var ai

    var loadSharedImageOnAppear: Bool = false

    enum Phase: Equatable {
        case choose, camera, reading, thinking(String), review, failed(String)
    }

    @State private var phase: Phase = .choose
    @State private var photoItem: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var lines: [String] = []
    @State private var draft = EntryDraft()
    @State private var showReview = false
    @State private var didCheckShared = false

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Scan a bill")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
                .navigationDestination(isPresented: $showReview) {
                    EntryEditorView(draft: draft) { dismiss() }
                }
        }
        .fullScreenCover(isPresented: Binding(get: { phase == .camera }, set: { if !$0 && phase == .camera { phase = .choose } })) {
            DocumentScannerView { pages in
                phase = .reading
                Task { await process(pages) }
            } onCancel: {
                phase = .choose
            }
            .ignoresSafeArea()
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                phase = .reading
                if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                    await process([img])
                } else {
                    phase = .failed("Couldn't load that photo.")
                }
                photoItem = nil
            }
        }
        .task {
            guard loadSharedImageOnAppear, !didCheckShared else { return }
            didCheckShared = true
            if let shared = SharedShareInbox.consumePendingImage() {
                phase = .reading
                await process([shared])
            } else {
                phase = .failed("No shared photo was found. Try sharing it again from Photos.")
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .choose, .camera:
            chooser
        case .reading:
            progress("Reading text with Vision…", systemImage: "text.viewfinder")
        case .thinking(let engine):
            progress("Understanding the bill with \(engine)…", systemImage: "sparkles")
        case .review:
            chooser
        case .failed(let message):
            ContentUnavailableView {
                Label("Couldn't read the bill", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("Try again") { phase = .choose }
                Button("Enter manually") {
                    draft = EntryDraft()
                    draft.source = .receipt
                    draft.receiptImage = image?.compressedForStorage()
                    showReview = true
                }
            }
        }
    }

    private var chooser: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "doc.text.viewfinder")
                .font(.system(size: 72))
                .foregroundStyle(.tint)
                .symbolEffect(.pulse)
            Text("Capture a bill, receipt or invoice.\nEverything is processed on this iPhone.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Spacer()
            if DocumentScannerView.isSupported {
                Button { phase = .camera } label: {
                    Label("Scan with camera", systemImage: "camera.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
            PhotosPicker(selection: $photoItem, matching: .images) {
                Label("Choose from Photos", systemImage: "photo.on.rectangle").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
        .padding()
    }

    private func progress(_ title: String, systemImage: String) -> some View {
        VStack(spacing: 16) {
            if let image {
                Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 280)
                    .clipShape(.rect(cornerRadius: 12))
                    .overlay { RoundedRectangle(cornerRadius: 12).stroke(.tint.opacity(0.4)) }
            }
            ProgressView()
            Label(title, systemImage: systemImage).foregroundStyle(.secondary)
        }
        .padding()
    }

    private func process(_ pages: [UIImage]) async {
        guard let first = pages.first else { phase = .choose; return }
        image = first
        do {
            var allLines: [String] = []
            for page in pages.prefix(3) {
                allLines += try await ReceiptOCR.recognizeLines(in: page)
            }
            lines = allLines
            guard !allLines.isEmpty else {
                phase = .failed("No text was found. Try better lighting and keep the bill flat.")
                return
            }
            let engine = await ai.resolveEngine()
            phase = .thinking(engine.title)
            let result = await ai.extract(.receipt(lines: allLines))
            if let error = result.aiError {
                phase = .failed(error)
                return
            }
            let imageData = first.compressedForStorage()
            if let parsed = result.parsed {
                draft = EntryDraft(parsed: parsed, source: .receipt, rawText: allLines.joined(separator: "\n"),
                                   image: imageData, engine: result.engineUsed)
            } else {
                draft = EntryDraft()
                draft.source = .receipt
                draft.receiptImage = imageData
                draft.rawText = allLines.joined(separator: "\n")
                draft.confidence = 0.2
                draft.engineUsed = result.engineUsed
            }
            phase = .review
            showReview = true
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }
}
