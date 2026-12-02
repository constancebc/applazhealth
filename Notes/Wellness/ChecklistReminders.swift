import SwiftUI
import UIKit
import UserNotifications
import FirebaseAuth
import CryptoKit

struct ChecklistReminder: Codable, Identifiable {
    var owner: String
    var key: String
    var notebookID: String?
    var noteID: String?
    var title: String
    var hour: Int
    var minute: Int
    var weekday: Int?
    var collaborationID: String? = nil
    var id: String { "applaz.checklist." + SHA256.hash(data: Data((owner + ":" + key).utf8)).map { String(format: "%02x", $0) }.joined() }
    var components: DateComponents { var value = DateComponents(); value.hour = hour; value.minute = minute; value.weekday = weekday; return value }
}

@MainActor final class ChecklistReminders: ObservableObject {
    static let shared = ChecklistReminders()
    @Published private(set) var reminders: [ChecklistReminder] = []
    private(set) var owner = "guest"
    private var generation = UUID()
    private let center = UNUserNotificationCenter.current()
    private var work: Task<Void, Never>?
    private var file: URL {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("ChecklistReminders", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let name = SHA256.hash(data: Data(owner.utf8)).map { String(format: "%02x", $0) }.joined()
        return root.appendingPathComponent(name + ".json")
    }
    func activate(owner: String, notebooks: [WellnessNotebook]) {
        generation = UUID(); self.owner = owner
        reminders = (try? JSONDecoder().decode([ChecklistReminder].self, from: Data(contentsOf: file))) ?? []
        reconcile(notebooks: notebooks)
    }
    func reminder(key: String) -> ChecklistReminder? { reminders.first { $0.key == key } }
    private func persist() throws { try JSONEncoder().encode(reminders).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
    func save(_ reminder: ChecklistReminder) async throws {
        work?.cancel()
        let pendingWork = work
        let token = generation
        await pendingWork?.value
        let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
        guard granted else { throw WellnessAPI.failure("Allow notifications in iPhone Settings to receive checklist reminders.") }
        guard token == generation, reminder.owner == owner else { throw WellnessAPI.failure("Your account changed. Reopen the checklist.") }
        try await center.add(Self.request(reminder))
        guard token == generation else { center.removePendingNotificationRequests(withIdentifiers: [reminder.id]); return }
        let prior = reminders
        reminders.removeAll { $0.key == reminder.key }; reminders.append(reminder)
        do { try persist() } catch { reminders = prior; center.removePendingNotificationRequests(withIdentifiers: [reminder.id]); throw error }
    }
    func remove(key: String) throws {
        guard reminders.contains(where: { $0.key == key }) else { return }
        work?.cancel()
        let ids = reminders.filter { $0.key == key }.map(\.id)
        let previous = reminders; reminders.removeAll { $0.key == key }
        do { try persist() } catch { reminders = previous; throw error }
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }
    func removePrefix(_ prefix: String) { for key in reminders.filter({ $0.key.hasPrefix(prefix) }).map(\.key) { try? remove(key: key) } }
    func reconcileCollaborations(_ notebooks: [CollaborativeNotebook]) {
        let allowed = Set(notebooks.map(\.id))
        for reminder in reminders where reminder.collaborationID.map({ !allowed.contains($0) }) == true { try? remove(key: reminder.key) }
    }
    func removeLegacyNotebook(_ notebook: Note) {
        for note in notebook.noteBody ?? [] {
            if let scope = VoiceScope.existing(in: note.descriptionText ?? "") { try? remove(key: "legacy:" + scope) }
            if let id = note.noteKey { try? remove(key: "legacy-note:" + id) }
        }
    }
    func updateTitle(key: String, title: String) {
        guard let index = reminders.firstIndex(where: { $0.key == key }), reminders[index].title != title else { return }
        reminders[index].title = title; try? persist(); reconcile(notebooks: WellnessStore.shared.notebooks)
    }
    func reconcile(notebooks: [WellnessNotebook]) {
        var changed = false
        reminders = reminders.filter { reminder in
            guard let bookID = reminder.notebookID, let noteID = reminder.noteID else { return true }
            guard let book = notebooks.first(where: { $0.id == bookID }), let note = book.notes.first(where: { $0.id == noteID }), note.isChecklist, note.recurrence != "once" else { changed = true; return false }
            return true
        }.map { reminder in
            var value = reminder
            if let bookID = value.notebookID, let noteID = value.noteID, let note = notebooks.first(where: { $0.id == bookID })?.notes.first(where: { $0.id == noteID }) {
                if value.title != note.title { value.title = note.title; changed = true }
                if note.recurrence == "weekly", value.weekday == nil { value.weekday = Calendar.current.component(.weekday, from: Date()); changed = true }
                if note.recurrence != "weekly", value.weekday != nil { value.weekday = nil; changed = true }
            }
            return value
        }
        if changed { try? persist() }
        let previous = work
        work?.cancel()
        let token = generation; let values = reminders
        work = Task {
            await previous?.value
            guard !Task.isCancelled, token == generation else { return }
            let pending = await center.pendingNotificationRequests()
            guard !Task.isCancelled, token == generation else { return }
            let active = Set(values.map(\.id))
            center.removePendingNotificationRequests(withIdentifiers: pending.filter { $0.identifier.hasPrefix("applaz.checklist.") && !active.contains($0.identifier) }.map(\.identifier))
            let delivered = await center.deliveredNotifications()
            guard !Task.isCancelled, token == generation else { return }
            center.removeDeliveredNotifications(withIdentifiers: delivered.filter { $0.request.identifier.hasPrefix("applaz.checklist.") && !active.contains($0.request.identifier) }.map { $0.request.identifier })
            for reminder in values {
                guard !Task.isCancelled, token == generation else { return }
                try? await center.add(Self.request(reminder))
                if Task.isCancelled || token != generation { center.removePendingNotificationRequests(withIdentifiers: [reminder.id]); return }
            }
        }
    }
    static func request(_ reminder: ChecklistReminder) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = reminder.title
        content.body = "A little check-in? Fill out your checklist."
        content.sound = .default
        content.userInfo = ["applazChecklistReminder": true, "recipientID": reminder.owner, "notebookID": reminder.notebookID ?? "", "noteID": reminder.noteID ?? "", "collaborationID": reminder.collaborationID ?? ""]
        return UNNotificationRequest(identifier: reminder.id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: reminder.components, repeats: true))
    }
    static func open(_ info: [AnyHashable: Any]) {
        guard info["recipientID"] as? String == (Auth.auth().currentUser?.uid ?? "guest") else { return }
        if let shared = info["collaborationID"] as? String, !shared.isEmpty {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { if info["recipientID"] as? String == (Auth.auth().currentUser?.uid ?? "guest"), let presenter = UIApplication.topViewController() { CollaborationPresentation.open(shared, from: presenter) } }; return
        }
        guard let book = info["notebookID"] as? String, let note = info["noteID"] as? String,
              WellnessStore.shared.notebooks.first(where: { $0.id == book })?.notes.contains(where: { $0.id == note }) == true else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            guard info["recipientID"] as? String == (Auth.auth().currentUser?.uid ?? "guest"), let presenter = UIApplication.topViewController() else { return }
            if presenter.navigationController != nil { WellnessPresentation.noteEditor(notebookID: book, noteID: note, from: presenter) }
        }
    }
}

struct ChecklistReminderView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var reminders = ChecklistReminders.shared
    var key: String
    var title: String
    var notebookID: String? = nil
    var noteID: String? = nil
    var weekly: Bool
    var collaborationID: String? = nil
    @State private var sessionOwner = Auth.auth().currentUser?.uid ?? "guest"
    @State private var time = Calendar.current.date(from: DateComponents(hour: 20, minute: 0)) ?? Date()
    @State private var weekday = Calendar.current.component(.weekday, from: Date())
    @State private var error: String?
    @State private var saving = false
    @State private var denied = false
    var body: some View {
        NavigationView { ZStack { WellnessBackground(); ScrollView { VStack(alignment: .leading, spacing: 22) {
            Text(title).font(.system(size: 20, weight: .medium))
            Text(weekly ? "A little weekly check-in, at your time." : "A little daily check-in, at your time.").foregroundColor(.secondary)
            DatePicker("Remind me at", selection: $time, displayedComponents: .hourAndMinute).datePickerStyle(.wheel).labelsHidden().frame(maxWidth: .infinity)
            if weekly { Picker("Day", selection: $weekday) { ForEach(1...7, id: \.self) { day in Text(Calendar.current.weekdaySymbols[day - 1]).tag(day) } }.pickerStyle(.menu) }
            Button("Save reminder") { save() }.buttonStyle(ApplazBubbleButtonStyle()).disabled(saving)
            if reminders.reminder(key: key) != nil { Button("Turn off reminder") { do { try reminders.remove(key: key); dismiss() } catch { self.error = error.localizedDescription } }.frame(maxWidth: .infinity, minHeight: 44).disabled(saving) }
            if let error { Text(error).font(.footnote).foregroundColor(.secondary) }
            if denied { Button("Open iPhone Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } } }
            Spacer(minLength: 0)
        }.padding(24).frame(maxWidth: 560).frame(maxWidth: .infinity) } }.foregroundColor(.black).tint(.applazAccent).navigationTitle("Checklist reminder").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .navigationBarLeading) { Button("Cancel") { dismiss() }.disabled(saving) } }
        }.navigationViewStyle(.stack).onAppear {
            if let value = reminders.reminder(key: key) { time = Calendar.current.date(from: DateComponents(hour: value.hour, minute: value.minute)) ?? Date(); weekday = value.weekday ?? weekday }
            Task { denied = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied }
        }
    }
    private func save() {
        let owner = sessionOwner
        guard owner == (Auth.auth().currentUser?.uid ?? "guest") else { error = "Your account changed. Reopen the checklist."; return }
        let value = ChecklistReminder(owner: owner, key: key, notebookID: notebookID, noteID: noteID, title: title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "My checklist" : title.trimmingCharacters(in: .whitespacesAndNewlines), hour: Calendar.current.component(.hour, from: time), minute: Calendar.current.component(.minute, from: time), weekday: weekly ? weekday : nil, collaborationID: collaborationID)
        saving = true; error = nil
        Task { do { try await reminders.save(value); dismiss() } catch { self.error = error.localizedDescription; denied = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied }; saving = false }
    }
}
