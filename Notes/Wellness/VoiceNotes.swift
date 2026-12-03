import SwiftUI
import AVFoundation
import FirebaseAuth
import CryptoKit
import Combine

struct VoiceRecording: Codable, Identifiable {
    var id: String
    var owner: String
    var scope: String
    var bytes: Int
    var duration: Double
    var createdAt: Double
    var pending: Bool = false
    var transcript: String? = nil
    var category: String? = nil
    var noteID: String? = nil
    var creator: String? = nil
}

@MainActor final class VoiceLibrary: ObservableObject {
    static let shared = VoiceLibrary()
    static let mediaLimit = 1_000_000
    @Published private(set) var recordings: [VoiceRecording] = []
    @Published var remoteVoiceBytes = 0
    @Published var remoteOtherPhotoBytes = 0
    private(set) var account = ""
    private var folder: URL {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let path = root.appendingPathComponent("VoiceNotes", isDirectory: true).appendingPathComponent(Data(account.utf8).base64EncodedString().replacingOccurrences(of: "/", with: "_"), isDirectory: true)
        try? FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        return path
    }
    func activate() {
        let uid = Auth.auth().currentUser?.uid ?? "guest"
        guard uid != account else { return }
        account = uid; remoteVoiceBytes = 0; remoteOtherPhotoBytes = 0
        recordings = (try? JSONDecoder().decode([VoiceRecording].self, from: Data(contentsOf: folder.appendingPathComponent("index.json")))) ?? []
    }
    func file(_ recording: VoiceRecording) -> URL {
        let name = SHA256.hash(data: Data((recording.owner + ":" + recording.id).utf8)).map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent(name + ".m4a")
    }
    func save(_ value: VoiceRecording, audio: Data? = nil) throws {
        if let audio { try audio.write(to: file(value), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
        var values = recordings
        if let i = values.firstIndex(where: { $0.owner == value.owner && $0.id == value.id }) { values[i] = value } else { values.append(value) }
        try JSONEncoder().encode(values).write(to: folder.appendingPathComponent("index.json"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        recordings = values
    }
    func remove(_ value: VoiceRecording) throws {
        let values = recordings.filter { !($0.id == value.id && $0.owner == value.owner) }
        try JSONEncoder().encode(values).write(to: folder.appendingPathComponent("index.json"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        recordings = values; try? FileManager.default.removeItem(at: file(value))
    }
    var localMediaBytes: Int {
        let photos = WellnessStore.shared.notebooks.flatMap(\.notes).flatMap { $0.attachments ?? [] }.reduce(0) { $0 + (Data(base64Encoded: $1)?.count ?? 0) }
        return photos + recordings.filter { $0.owner == account }.reduce(0) { $0 + $1.bytes }
    }
    var availableBytes: Int { max(0, Self.mediaLimit - remoteOtherPhotoBytes - max(localMediaBytes, localMediaBytes - recordings.filter { $0.owner == account && !$0.pending }.reduce(0) { $0 + $1.bytes } + remoteVoiceBytes)) }
}

@MainActor final class VoiceNoteController: NSObject, ObservableObject, AVAudioRecorderDelegate, AVAudioPlayerDelegate {
    @Published var recording = false
    @Published var elapsed = 0.0
    @Published var playing: String?
    @Published var working = false
    @Published var transcribing = false
    @Published var error: String?
    @Published var paywall = false
    @Published var accessGranted = false
    let scope: String
    let requestedOwner: String?
    let category: String?
    let noteID: String?
    private let library = VoiceLibrary.shared
    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var timer: Timer?
    private var temporary: URL?
    private var recordingAccount: String?
    private var observation: NSObjectProtocol?
    private var authObservation: NSObjectProtocol?
    private var authHandle: AuthStateDidChangeListenerHandle?
    var owner: String { requestedOwner ?? (Auth.auth().currentUser?.uid ?? "guest") }
    init(scope: String, owner: String?, category: String?, noteID: String?) {
        self.scope = scope; self.requestedOwner = owner; self.category = category; self.noteID = noteID
        super.init(); library.activate(); accessGranted = self.owner == library.account
        authHandle = Auth.auth().addStateDidChangeListener { [weak self] _, _ in Task { @MainActor in self?.stop(); self?.stopPlayback(); self?.library.activate() } }
        observation = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] _ in Task { @MainActor in self?.stop(); self?.stopPlayback() } }
        authObservation = NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in Task { @MainActor in self?.stop(); self?.stopPlayback() } }
    }
    deinit {
        timer?.invalidate(); recorder?.stop(); player?.stop()
        if let authHandle { Auth.auth().removeStateDidChangeListener(authHandle) }
        if let observation { NotificationCenter.default.removeObserver(observation) }
        if let authObservation { NotificationCenter.default.removeObserver(authObservation) }
    }
    private func payload(_ record: VoiceRecording? = nil) -> [String: Any] {
        var data: [String: Any] = ["owner": owner, "scope": scope]
        if let category { data["category"] = category }; if let noteID { data["noteID"] = noteID }; if let record { data["id"] = record.id }
        return data
    }
    func reload() async {
        library.activate(); guard owner != "guest" else { return }
        let uid = library.account
        do {
            let result = try await WellnessAPI.call("voiceList", payload(), expectedUID: uid)
            guard library.account == uid, (Auth.auth().currentUser?.uid ?? "guest") == uid else { return }
            accessGranted = true
            if owner == uid, let owned = result["ownedIDs"] as? [String] {
                let ids = Set(owned)
                for stale in library.recordings.filter({ $0.owner == uid && !$0.pending && !ids.contains($0.id) }) { try library.remove(stale) }
            }
            if owner == uid { library.remoteVoiceBytes = result["voiceBytes"] as? Int ?? 0; library.remoteOtherPhotoBytes = result["otherPhotoBytes"] as? Int ?? 0 }
            let cloudIDs = Set((result["recordings"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String })
            for stale in library.recordings.filter({ $0.owner == owner && $0.scope == scope && !$0.pending && !cloudIDs.contains($0.id) }) { try library.remove(stale) }
            for value in result["recordings"] as? [[String: Any]] ?? [] {
                guard let id = value["id"] as? String, let duration = value["duration"] as? Double, let bytes = value["bytes"] as? Int else { continue }
                var record = VoiceRecording(id: id, owner: owner, scope: scope, bytes: bytes, duration: duration, createdAt: value["createdAt"] as? Double ?? 0)
                record.creator = value["createdBy"] as? String ?? owner
                record.transcript = library.recordings.first { $0.owner == owner && $0.id == id }?.transcript
                try library.save(record)
            }
            for pending in library.recordings.filter({ $0.owner == owner && $0.scope == scope && $0.pending }) { try await upload(pending, uid: uid) }
        } catch { if owner != uid { accessGranted = false }; self.error = error.localizedDescription }
    }
    func start() {
        guard !recording, !working else { return }
        library.activate(); let account = library.account
        AVAudioSession.sharedInstance().requestRecordPermission { [weak self] allowed in
            Task { @MainActor in
                guard let self, self.library.account == account, (Auth.auth().currentUser?.uid ?? "guest") == account else { return }
                guard allowed else { self.error = "Allow microphone access in iPhone Settings to record a voice note."; return }
                do {
                    let available = self.library.availableBytes
                    guard available > 4096 else { throw WellnessAPI.failure("Media storage is full. Delete photos or voice notes to make room.") }
                    self.stopPlayback()
                    let session = AVAudioSession.sharedInstance(); try session.setCategory(.playAndRecord, mode: .spokenAudio, options: [.defaultToSpeaker, .allowBluetooth]); try session.setActive(true)
                    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
                    let recorder = try AVAudioRecorder(url: url, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 16000, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 16000])
                    recorder.delegate = self; self.recorder = recorder; self.temporary = url; self.recordingAccount = account; self.elapsed = 0
                    guard recorder.record(forDuration: Double(available - 4096) / 2000) else { throw WellnessAPI.failure("The microphone couldn’t start. Please try again.") }
                    self.recording = true; self.error = nil; CloudSaveWarning.recovered("voice-storage")
                    self.timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
                        Task { @MainActor in
                            guard let self, let recorder = self.recorder else { return }; self.elapsed = recorder.currentTime
                            if self.library.account != self.recordingAccount || (Auth.auth().currentUser?.uid ?? "guest") != self.recordingAccount { self.cancel(); return }
                            let count = ((try? FileManager.default.attributesOfItem(atPath: recorder.url.path)[.size]) as? NSNumber)?.intValue ?? 0
                            if count >= available - 4096 { self.stop() }
                        }
                    }
                } catch { self.error = error.localizedDescription; self.cancel() }
            }
        }
    }
    func stop() {
        guard recording else { return }
        recording = false; timer?.invalidate(); timer = nil; recorder?.stop()
        guard let url = temporary else { return }; temporary = nil
        defer { try? FileManager.default.removeItem(at: url); recorder = nil; try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        guard library.account == recordingAccount, (Auth.auth().currentUser?.uid ?? "guest") == recordingAccount else { return }
        do {
            let data = try Data(contentsOf: url); let duration = try AVAudioPlayer(data: data).duration
            guard duration > 0 else { throw WellnessAPI.failure("This recording couldn’t be read. Please try again.") }
            let record = VoiceRecording(id: UUID().uuidString, owner: owner, scope: scope, bytes: data.count, duration: duration, createdAt: Date().timeIntervalSince1970 * 1000, pending: owner != "guest", category: category, noteID: noteID, creator: library.account)
            try library.save(record, audio: data)
            if let uid = Auth.auth().currentUser?.uid { working = true; Task { do { try await upload(record, uid: uid); await reload() } catch { self.error = "Saved on this device. " + error.localizedDescription }; working = false } }
        } catch { self.error = error.localizedDescription }
    }
    private func cancel() { recording = false; recorder?.stop(); recorder = nil; timer?.invalidate(); timer = nil; if let temporary { try? FileManager.default.removeItem(at: temporary) }; temporary = nil; try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) { if recording { if flag { stop() } else { error = "Recording was interrupted. Please try again."; cancel() } } }
    private func upload(_ record: VoiceRecording, uid: String) async throws {
        var data = payload(record); data["audio"] = try Data(contentsOf: library.file(record)).base64EncodedString()
        let result = try await WellnessAPI.call("voiceUpload", data, expectedUID: uid)
        guard library.account == uid, Auth.auth().currentUser?.uid == uid else { return }
        var saved = record; saved.pending = false
        if let value = result["recording"] as? [String: Any], let duration = value["duration"] as? Double { saved.duration = duration }
        try library.save(saved)
    }
    func play(_ record: VoiceRecording) async {
        if playing == record.id { stopPlayback(); return }
        guard !working else { return }; working = true; defer { working = false }
        let uid = library.account
        do {
            stopPlayback()
            if record.owner != uid || !FileManager.default.fileExists(atPath: library.file(record).path) {
                let result = try await WellnessAPI.call("voiceDownload", payload(record), expectedUID: uid)
                guard library.account == uid, let encoded = result["audio"] as? String, let data = Data(base64Encoded: encoded) else { return }
                try library.save(record, audio: data)
            }
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio); try AVAudioSession.sharedInstance().setActive(true)
            player = try AVAudioPlayer(contentsOf: library.file(record)); player?.delegate = self
            if player?.play() == true { playing = record.id }
        } catch { self.error = error.localizedDescription }
    }
    func stopPlayback() { player?.stop(); player = nil; playing = nil; try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) { stopPlayback() }
    func remove(_ record: VoiceRecording) async {
        let uid = library.account; working = true; defer { working = false }
        do {
            stopPlayback()
            if Auth.auth().currentUser != nil { _ = try await WellnessAPI.call("voiceDelete", payload(record), expectedUID: uid) }
            guard library.account == uid else { return }; try library.remove(record); await reload()
        } catch { self.error = error.localizedDescription }
    }
    func canTranscribe(_ record: VoiceRecording) -> Bool {
        (record.creator ?? record.owner) == (Auth.auth().currentUser?.uid ?? "guest")
    }
    func transcribe(_ record: VoiceRecording) async {
        guard canTranscribe(record) else { return }
        guard SubscriptionCenter.shared.hasAppleSubscription else { paywall = true; return }
        working = true; transcribing = true; defer { working = false; transcribing = false }; let uid = library.account
        do {
            if record.pending { try await upload(record, uid: uid) }
            var request = payload(record); request["requestID"] = UUID().uuidString
            let result = try await SubscriptionCenter.shared.transcribeVoice(request)
            guard library.account == uid, let text = result["text"] as? String else { return }
            var edited = library.recordings.first { $0.id == record.id && $0.owner == record.owner } ?? record; edited.pending = false; edited.transcript = text; try library.save(edited)
        } catch { self.error = error.localizedDescription }
    }
}

struct VoiceNotesView: View {
    @StateObject private var controller: VoiceNoteController
    @ObservedObject private var library = VoiceLibrary.shared
    var canRecord: Bool
    var onTranscript: ((String) -> Void)?
    @State private var reviewedText = ""
    @State private var reviewing = false
    @State private var editingRecording: VoiceRecording?
    @State private var editError: String?
    init(scope: String, owner: String? = nil, category: String? = nil, noteID: String? = nil, canRecord: Bool = true, onTranscript: ((String) -> Void)? = nil) {
        _controller = StateObject(wrappedValue: VoiceNoteController(scope: scope, owner: owner, category: category, noteID: noteID)); self.canRecord = canRecord; self.onTranscript = onTranscript
    }
    init(controller: VoiceNoteController, canRecord: Bool = true, onTranscript: ((String) -> Void)? = nil) {
        _controller = StateObject(wrappedValue: controller); self.canRecord = canRecord; self.onTranscript = onTranscript
    }
    private var records: [VoiceRecording] { guard controller.accessGranted else { return [] }; return library.recordings.filter { $0.owner == controller.owner && $0.scope == controller.scope }.sorted { $0.createdAt < $1.createdAt } }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if canRecord {
                Button { controller.recording ? controller.stop() : controller.start() } label: {
                    HStack(spacing: 10) { Image(systemName: controller.recording ? "stop.circle" : "mic"); Text(controller.recording ? "Stop recording · \(Int(controller.elapsed))s" : "Record voice note"); Spacer() }.frame(minHeight: 44).contentShape(Rectangle())
                }.disabled(controller.working).accessibilityIdentifier("RecordVoiceNote")
            }
            ForEach(records) { record in
                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 12) {
                        Button { Task { await controller.play(record) } } label: { Image(systemName: controller.playing == record.id ? "stop.circle" : "play.circle").font(.system(size: 28)).frame(width: 44, height: 44) }.accessibilityLabel(controller.playing == record.id ? "Stop voice note" : "Play voice note")
                        VStack(alignment: .leading, spacing: 3) { Text("Voice note").font(.system(size: 15, weight: .medium)); Text("\(Int(record.duration) / 60):\(String(format: "%02d", Int(record.duration) % 60))").font(.system(size: 12)).foregroundColor(.secondary) }
                        Spacer()
                        if canRecord { Menu { Button("Delete voice note", role: .destructive) { Task { await controller.remove(record) } } } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44) } }
                    }
                    if let transcript = record.transcript {
                        Text(transcript).font(.system(size: 14)).foregroundColor(.black).textSelection(.enabled)
                        if controller.canTranscribe(record) { Button("Edit transcript") { editingRecording = record; reviewedText = transcript; reviewing = true }.font(.system(size: 13)) }
                        if onTranscript != nil { Button("Review & add to note") { editingRecording = nil; reviewedText = transcript; reviewing = true }.font(.system(size: 13)) }
                    } else if controller.canTranscribe(record) {
                        Button { Task { await controller.transcribe(record) } } label: { Label("Transcribe", systemImage: "sparkles") }.font(.system(size: 13)).disabled(controller.working || controller.recording)
                    }
                }.wellnessCard()
            }
            if controller.transcribing { AIThinkingOrb(size: 44) }
            else if controller.working { ProgressView().tint(.applazAccent) }
            if let error = controller.error { Text(error).font(.system(size: 12)).foregroundColor(.secondary) }
        }.foregroundColor(.black).tint(.applazAccent)
            .task { await controller.reload(); while !Task.isCancelled { do { try await Task.sleep(nanoseconds: 15_000_000_000) } catch { return }; if !controller.recording && !controller.working { await controller.reload() } } }
            .onDisappear { controller.stop(); controller.stopPlayback() }
            .onChange(of: controller.error) { value in if let value { CloudSaveWarning.report(WellnessAPI.failure(value), key: "voice-storage", savedLocally: true) } }
            .sheet(isPresented: $controller.paywall) { NavigationView { SubscriptionWelcomeView(onClose: { controller.paywall = false }, onPurchased: { controller.paywall = false }) } }
            .sheet(isPresented: $reviewing) { NavigationView { VStack { TextEditor(text: $reviewedText).padding(); if let editError { Text(editError).font(.caption) }; Button(editingRecording == nil ? "Add to note" : "Save transcript") { if var recording = editingRecording { do { recording.transcript = reviewedText; try library.save(recording); reviewing = false } catch { editError = error.localizedDescription } } else { onTranscript?(reviewedText); reviewing = false } }.buttonStyle(ApplazBubbleButtonStyle()).padding() }.navigationTitle("Transcript").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .navigationBarLeading) { Button("Cancel") { reviewing = false } } } } }
    }
}

enum VoiceScope {
    static func forNote(_ note: NoteList) -> String? {
        if let scope = existing(in: note.noteDescriptionText ?? "") { return scope }
        if let category = note.parentCategoryKey, category.hasPrefix("wellness-"), let id = note.noteKey { return "health:" + String(category.dropFirst(9)) + ":" + id }
        return nil
    }

    static func existing(in html: String) -> String? {
        guard let range = html.range(of: "data-applaz-voice-scope=\"[A-Za-z0-9_:-]+\"", options: .regularExpression) else { return nil }
        return String(html[range]).replacingOccurrences(of: "data-applaz-voice-scope=\"", with: "").replacingOccurrences(of: "\"", with: "")
    }
    static func escaped(_ text: String) -> String { text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\n", with: "<br>") }
    static func marker(_ scope: String) -> String { "<span data-applaz-voice-scope=\"\(scope)\" contenteditable=\"false\" aria-hidden=\"true\"></span>" }
}

enum NoteKind: String, CaseIterable, Identifiable {
    case text, checklist, voice
    var id: String { rawValue }
    var title: String { self == .text ? "Text" : self == .checklist ? "Checklist" : "Voice note" }
}
private struct VoicePanelHeight: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
private struct VoiceMeasuredPanel: View {
    var controller: VoiceNoteController
    var transcript: (String) -> Void
    var measured: (CGFloat) -> Void
    var body: some View {
        VoiceNotesView(controller: controller, onTranscript: transcript).padding(.vertical, 4).fixedSize(horizontal: false, vertical: true)
            .background(GeometryReader { proxy in Color.clear.preference(key: VoicePanelHeight.self, value: proxy.size.height) })
            .onPreferenceChange(VoicePanelHeight.self, perform: measured)
    }
}
@MainActor final class VoiceInlinePanelController: UIViewController {
    let scope: String
    private let audio: VoiceNoteController
    var onTranscript: (String) -> Void
    var heightChanged: ((CGFloat) -> Void)?
    init(scope: String, onTranscript: @escaping (String) -> Void) { self.scope = scope; self.audio = VoiceNoteController(scope: scope, owner: nil, category: nil, noteID: nil); self.onTranscript = onTranscript; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    func stopRecording() { audio.stop(); audio.stopPlayback() }
    override func viewDidLoad() {
        super.viewDidLoad(); view.backgroundColor = .clear
        let host = UIHostingController(rootView: VoiceMeasuredPanel(controller: audio, transcript: onTranscript, measured: { [weak self] value in self?.heightChanged?(max(60, value)) }))
        host.view.backgroundColor = .clear; addChild(host); view.addSubview(host.view); host.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor), host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor), host.view.topAnchor.constraint(equalTo: view.topAnchor), host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)])
        host.didMove(toParent: self)
    }
}
extension WellnessTextNote {
    var selectedKind: NoteKind {
        get {
            if let kind = noteKind.flatMap(NoteKind.init(rawValue:)) { return kind }
            let html = richHTML ?? body
            return html.contains("data-applaz-note-type") ? VoiceScope.kind(in: html) : (isChecklist ? .checklist : .text)
        }
        set { noteKind = newValue.rawValue; isChecklist = newValue == .checklist }
    }
}
extension VoiceScope {
    static func kind(in html: String) -> NoteKind {
        for kind in NoteKind.allCases where html.contains("data-applaz-note-type=\"" + kind.rawValue + "\"") { return kind }
        return html.contains("data-layout=\"checklist\"") ? .checklist : .text
    }
    static func settingKind(_ kind: NoteKind, in html: String) -> String {
        let clean = html.replacingOccurrences(of: "<span data-applaz-note-type=\"(?:text|checklist|voice)\"[^>]*></span>", with: "", options: .regularExpression)
        return clean + "<span data-applaz-note-type=\"" + kind.rawValue + "\" contenteditable=\"false\" aria-hidden=\"true\"></span>"
    }
}

@MainActor final class VoiceFeedPanelController: UIViewController {
    private let audio: VoiceNoteController
    private let stack = UIStackView()
    private var subscriptions = Set<AnyCancellable>()
    var heightChanged: ((CGFloat) -> Void)?
    init(scope: String, owner: String, category: String?, noteID: String?) {
        audio = VoiceNoteController(scope: scope, owner: owner, category: category, noteID: noteID)
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    func stopPlayback() { audio.stopPlayback() }
    override func viewDidLoad() {
        super.viewDidLoad(); view.backgroundColor = .clear
        stack.axis = .vertical; stack.spacing = 10; view.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo: view.leadingAnchor), stack.trailingAnchor.constraint(equalTo: view.trailingAnchor), stack.topAnchor.constraint(equalTo: view.topAnchor), stack.bottomAnchor.constraint(equalTo: view.bottomAnchor)])
        VoiceLibrary.shared.$recordings.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.refresh() }.store(in: &subscriptions)
        audio.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] _ in DispatchQueue.main.async { self?.refresh() } }.store(in: &subscriptions)
        refresh(); Task { await audio.reload() }
    }
    private func refresh() {
        guard isViewLoaded else { return }
        children.forEach { $0.willMove(toParent: nil); $0.view.removeFromSuperview(); $0.removeFromParent() }
        stack.arrangedSubviews.forEach { stack.removeArrangedSubview($0); $0.removeFromSuperview() }
        let records = audio.accessGranted ? VoiceLibrary.shared.recordings.filter { $0.owner == audio.owner && $0.scope == audio.scope }.sorted { $0.createdAt < $1.createdAt } : []
        for record in records {
            let play = UIButton(type: .system)
            play.tintColor = ApplazAppearance.accent
            play.setImage(UIImage(systemName: audio.playing == record.id ? "stop.circle" : "play.circle", withConfiguration: UIImage.SymbolConfiguration(pointSize: 28)), for: .normal)
            play.setTitle("  Voice note   \(Int(record.duration) / 60):\(String(format: "%02d", Int(record.duration) % 60))", for: .normal)
            play.titleLabel?.font = ApplazAppearance.font(14); play.contentHorizontalAlignment = .leading
            play.heightAnchor.constraint(equalToConstant: 48).isActive = true
            play.accessibilityLabel = audio.playing == record.id ? "Stop voice note" : "Play voice note"
            play.addAction(UIAction { [weak self] _ in Task { await self?.audio.play(record) } }, for: .touchUpInside)
            stack.addArrangedSubview(play)
            if let transcript = record.transcript {
                let label = UILabel(); label.text = transcript; label.numberOfLines = 0; label.font = ApplazAppearance.font(14); label.textColor = .black; stack.addArrangedSubview(label)
            }
        }
        if audio.transcribing {
            let orb = UIHostingController(rootView: AIThinkingOrb(size: 44)); addChild(orb); orb.view.backgroundColor = .clear; orb.view.heightAnchor.constraint(equalToConstant: 48).isActive = true; stack.addArrangedSubview(orb.view); orb.didMove(toParent: self)
        }
        if let error = audio.error { let label = UILabel(); label.text = error; label.numberOfLines = 0; label.font = ApplazAppearance.font(12); label.textColor = .secondaryLabel; stack.addArrangedSubview(label) }
        if audio.paywall, presentedViewController == nil {
            audio.paywall = false
            present(UIHostingController(rootView: NavigationView { SubscriptionWelcomeView(onClose: { [weak self] in self?.dismiss(animated: true) }, onPurchased: { [weak self] in self?.dismiss(animated: true) }) }), animated: true)
        }
        view.setNeedsLayout()
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard view.bounds.width > 0 else { return }
        let size = stack.systemLayoutSizeFitting(CGSize(width: view.bounds.width, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
        heightChanged?(ceil(size.height))
    }
}
