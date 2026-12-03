import SwiftUI
import UIKit
import RichEditorView

struct WellnessRichEditor: UIViewRepresentable {
    @Binding var html: String
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> RichEditorView {
        let editor = RichEditorView()
        editor.delegate = context.coordinator
        editor.placeholder = "Write a few thoughts…"
        editor.backgroundColor = ApplazAppearance.surface
        editor.webView.isOpaque = false; editor.webView.backgroundColor = .clear
        let toolbar = RichEditorToolbar(frame: CGRect(x: 0, y: 0, width: UIScreen.main.bounds.width, height: 44))
        toolbar.options = [RichEditorDefaultOption.bold, RichEditorDefaultOption.italic, RichEditorDefaultOption.orderedList, RichEditorDefaultOption.unorderedList]
        toolbar.editor = editor; editor.inputAccessoryView = toolbar
        context.coordinator.toolbar = toolbar
        editor.html = html
        return editor
    }
    func updateUIView(_ view: RichEditorView, context: Context) {
        context.coordinator.parent = self
        if view.html != html { view.html = html }
    }
    final class Coordinator: NSObject, RichEditorDelegate {
        var parent: WellnessRichEditor
        var toolbar: RichEditorToolbar?
        init(_ parent: WellnessRichEditor) { self.parent = parent }
        func richEditor(_ editor: RichEditorView, contentDidChange content: String) { if parent.html != content { parent.html = content } }
        func richEditorDidLoad(_ editor: RichEditorView) {
            editor.setFontSize(16)
            editor.runJS("(function(){var s=document.createElement('style');s.textContent='html,body{background:transparent;color:black}#editor{box-sizing:border-box;padding:16px;line-height:1.5}';document.head.appendChild(s)})();")
        }
    }
}
struct WellnessNotePhotos: View {
    @ObservedObject private var store = WellnessStore.shared
    var notebookID: String
    var noteID: String
    var onTranscript: ((String) -> Void)? = nil
    @State private var picker = false
    @State private var transcription = false
    @State private var error: String?
    private var photos: [String] { store.notebooks.first { $0.id == notebookID }?.notes.first { $0.id == noteID }?.attachments ?? [] }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 20) {
                Button { picker = true } label: { Label("Add photo", systemImage: "photo") }
                Button { transcription = true } label: { Label("Transcribe photo", systemImage: "text.viewfinder") }
            }.font(.subheadline)
            ScrollView(.horizontal, showsIndicators: false) { HStack { ForEach(Array(photos.enumerated()), id: \.offset) { index, encoded in
                if let data = Data(base64Encoded: encoded), let image = UIImage(data: data) { Image(uiImage: image).resizable().scaledToFill().frame(width: 110, height: 110).clipped().cornerRadius(12).contextMenu { Button("Remove photo", role: .destructive) { update { $0.remove(at: index) } } } }
            } } }
            if let error { Text(error).font(.caption) }
        }.sheet(isPresented: $transcription) {
            JournalPhotoTranscriptionView { image, text, complete in
                guard let data = ApplazImagePayload.jpeg(from: image), var notebook = store.notebooks.first(where: { $0.id == notebookID }), let index = notebook.notes.firstIndex(where: { $0.id == noteID }) else { complete(false); return }
                VoiceLibrary.shared.activate()
                guard data.count <= VoiceLibrary.shared.availableBytes else { CloudSaveWarning.report(WellnessAPI.failure("Media storage is full."), key: "photo-picker", savedLocally: true); complete(false); return }
                notebook.notes[index].attachments = (notebook.notes[index].attachments ?? []) + [data.base64EncodedString()]
                if onTranscript == nil {
                    let html = notebook.notes[index].richHTML ?? VoiceScope.escaped(notebook.notes[index].body)
                    notebook.notes[index].body += (notebook.notes[index].body.isEmpty ? "" : "\n") + text
                    notebook.notes[index].richHTML = html + "<p>" + VoiceScope.escaped(text) + "</p>"
                }
                store.update(notebook); onTranscript?(text); complete(true)
            }
        }.sheet(isPresented: $picker) { MealPhotoPicker { image in
            guard let data = ApplazImagePayload.jpeg(from: image) else { error = "This photo couldn’t be prepared. Please choose another."; return }
            VoiceLibrary.shared.activate()
            guard data.count <= VoiceLibrary.shared.availableBytes else {
                CloudSaveWarning.report(WellnessAPI.failure("Media storage is full."), key: "photo-picker", savedLocally: true)
                return
            }
            CloudSaveWarning.recovered("photo-picker")
            update { $0.append(data.base64EncodedString()) }
        } }
    }
    private func update(_ edit: (inout [String]) -> Void) {
        guard var n = store.notebooks.first(where: { $0.id == notebookID }), let i = n.notes.firstIndex(where: { $0.id == noteID }) else { return }
        var value = n.notes[i].attachments ?? []; edit(&value); n.notes[i].attachments = value; store.update(n)
    }
}
