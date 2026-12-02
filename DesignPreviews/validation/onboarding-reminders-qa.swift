import UIKit
import SwiftUI
import FirebaseAuth
import FirebaseDatabase
import UserNotifications
@testable import Applaz
@_cdecl("ApplazVoicePreview")
public func showPreview() {
 DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
  guard Auth.auth().currentUser == nil else { NSLog("ONBOARDING_QA_SKIPPED_SIGNED_IN"); return }
  Database.database().goOffline()
  var answers = OnboardingAnswers()
  answers.habits = ["Drink water", "Take a walk", "Read a few pages"]
  answers.goal = "Build a routine that makes me feel stronger."
  answers.nextStep = "Make time for a short walk"
  answers.weekly = ["Plan my meals", "Make time to rest"]
  answers.reflection = "An afternoon outside, just for me."
  var growing = OnboardingQuizView<EmptyView>.startingRows([])
  precondition(growing == [""])
  for index in 0..<5 {
   growing = OnboardingQuizView<EmptyView>.updatedRows(growing, index: index, text: "My task \(index + 1)")
   precondition(growing.count == min(index + 2, 5))
   precondition(OnboardingQuizView<EmptyView>.completedRows(growing).count == index + 1)
  }
  growing = OnboardingQuizView<EmptyView>.updatedRows(growing, index: 2, text: "")
  precondition(growing.count == 5 && OnboardingQuizView<EmptyView>.completedRows(growing).count == 4)
  precondition(OnboardingQuizView<EmptyView>.updatedRows([""], index: 0, text: "  ").count == 1)
  let blank = OnboardingAnswers()
  precondition(blank.habits.isEmpty && blank.weekly.isEmpty && blank.goal.isEmpty && blank.nextStep.isEmpty && blank.reflection.isEmpty)
  precondition(OnboardingQuizView<EmptyView>.lines("\n My habit \n\nSecond habit\n") == ["My habit", "Second habit"])
  var custom = OnboardingAnswers(); custom.habits = ["My daily task"]; custom.goal = "My own goal"; custom.weekly = ["My weekly task"]
  let customPlan = custom.notebooks()
  precondition(customPlan[0].notes[0].items.map(\.title) == custom.habits && customPlan[1].notes.count == 1 && customPlan[1].notes[0].body == custom.goal && customPlan[2].notes.count == 1 && customPlan[2].notes[0].items.map(\.title) == custom.weekly)
  let plan = answers.notebooks()
  precondition(plan.count == 3 && plan.allSatisfy { $0.isPrivate == true })
  precondition(Set(plan.map(\.id)).count == 3 && plan.map(\.id) == answers.notebooks().map(\.id))
  precondition(plan[0].notes[0].items.map(\.title) == answers.habits)
  precondition(plan[0].notes[0].recurrence == "daily" && plan[2].notes[0].recurrence == "weekly")
  precondition(plan[1].notes[0].body == answers.goal && plan[2].notes[1].body == answers.reflection)
  precondition(plan[2].notes[0].items.allSatisfy { $0.isWeekly && $0.recurrence == "weekly" })
  let decoded = try! WellnessCodec.decoder.decode(WellnessDocument.self, from: WellnessCodec.encoder.encode(WellnessDocument(notebooks: plan, initialized: true)))
  precondition(decoded.notebooks.count == 3 && decoded.notebooks.allSatisfy { $0.isPrivate == true })
  let store = WellnessStore.shared
  let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("PrivateWellness")
  let guestURL = directory.appendingPathComponent(Data("guest".utf8).base64EncodedString() + ".json")
  let backup = try? Data(contentsOf: guestURL)
  let oldClaim = UserDefaults.standard.string(forKey: "ApplazOnboardingOwner.v1")
  UserDefaults.standard.removeObject(forKey: "ApplazOnboardingOwner.v1")
  let first = "quiz-qa-" + UUID().uuidString, second = "quiz-qa-" + UUID().uuidString
  precondition(store.installOnboarding(answers)); precondition(store.installOnboarding(answers))
  precondition(store.notebooks.filter { plan.map(\.id).contains($0.id) }.count == 3)
  store.switchAccount(first)
  precondition(store.notebooks.filter { plan.map(\.id).contains($0.id) }.count == 3)
  store.switchAccount(second)
  precondition(!store.notebooks.contains { plan.map(\.id).contains($0.id) })
  if let backup { try! backup.write(to: guestURL, options: .atomic) } else { try? FileManager.default.removeItem(at: guestURL) }
  for uid in [first, second] { try? FileManager.default.removeItem(at: directory.appendingPathComponent(Data(uid.utf8).base64EncodedString() + ".json")) }
  if let oldClaim { UserDefaults.standard.set(oldClaim, forKey: "ApplazOnboardingOwner.v1") } else { UserDefaults.standard.removeObject(forKey: "ApplazOnboardingOwner.v1") }
  store.switchAccount("guest")
  let daily = ChecklistReminder(owner: "guest", key: "health:test:daily", notebookID: "test", noteID: "daily", title: "Morning habits", hour: 8, minute: 35, weekday: nil)
  var weekly = daily; weekly.key = "health:test:weekly"; weekly.weekday = 6
  let request = ChecklistReminders.request(daily), weeklyRequest = ChecklistReminders.request(weekly)
  let trigger = request.trigger as! UNCalendarNotificationTrigger
  precondition(trigger.repeats && trigger.dateComponents.hour == 8 && trigger.dateComponents.minute == 35 && trigger.dateComponents.weekday == nil && trigger.nextTriggerDate() != nil)
  let weeklyTrigger = weeklyRequest.trigger as! UNCalendarNotificationTrigger
  precondition(weeklyTrigger.repeats && weeklyTrigger.dateComponents.weekday == 6 && Calendar.current.component(.weekday, from: weeklyTrigger.nextTriggerDate()!) == 6)
  precondition(request.content.title == daily.title && request.content.userInfo["recipientID"] as? String == "guest")
  var otherOwner = daily; otherOwner.owner = "another-account"; precondition(otherOwner.id != daily.id)
  NSLog("ONBOARDING_AND_REMINDER_CHECKS_PASSED")
  let mode = ProcessInfo.processInfo.environment["APPLAZ_VOICE_PREVIEW"] ?? "quiz-0"
  let root: UIViewController
  if mode == "reminder" {
   root = UIHostingController(rootView: ChecklistReminderView(key: daily.key, title: "My daily habits", notebookID: "test", noteID: "daily", weekly: false))
  } else {
   let step = Int(mode.replacingOccurrences(of: "quiz-", with: "")) ?? 0
   UserDefaults.standard.set(false, forKey: "ApplazQuizComplete.v1")
   root = UIHostingController(rootView: NavigationView { OnboardingQuizView(answers: OnboardingAnswers(), step: step) { Text("Trial screen") } }.navigationViewStyle(.stack))
  }
  let app = UIApplication.shared.delegate as! AppDelegate
  app.window?.rootViewController = root; app.window?.makeKeyAndVisible()
  DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
   root.view.frame = CGRect(x: 0, y: 0, width: 402, height: 874); root.view.setNeedsLayout(); root.view.layoutIfNeeded()
   let format = UIGraphicsImageRendererFormat(); format.scale = 3
   let image = UIGraphicsImageRenderer(bounds: root.view.bounds, format: format).image { _ in root.view.drawHierarchy(in: root.view.bounds, afterScreenUpdates: true) }
   try! image.pngData()!.write(to: URL(fileURLWithPath: "/tmp/applaz-voice-preview/render-" + mode + ".png"))
   NSLog("ONBOARDING_PREVIEW_SAVED")
  }
 }
}
