import UIKit
import SwiftUI
import FirebaseAuth

@MainActor enum WellnessOnboarding {
    static func home() -> UIViewController {
        let dashboard = UIStoryboard(name: "SocialMain", bundle: nil).instantiateViewController(withIdentifier: "DashboardController") as! DashboardController
        dashboard.loadViewIfNeeded(); dashboard.setupCenterButton(); dashboard.selectedIndex = 0
        return dashboard
    }
    static func welcome(navigation: UINavigationController) -> UIViewController {
        WellnessHostingController(rootView: NavigationView {
            OnboardingQuizView { SubscriptionWelcomeView(onClose: { [weak navigation] in
                UserDefaults.standard.set(true, forKey: "ApplazWelcomeSeen.v1")
                UserDefaults.standard.set(Auth.auth().currentUser == nil, forKey: Guest_Key)
                navigation?.setViewControllers([home()], animated: false)
            }, onPurchased: { [weak navigation] in
                UserDefaults.standard.set(true, forKey: "ApplazWelcomeSeen.v1")
                let destination = Auth.auth().currentUser == nil ? UIStoryboard(name: "Authorization", bundle: nil).instantiateViewController(withIdentifier: "SignInScene") : home()
                navigation?.setViewControllers([destination], animated: true)
            }) }
        }.navigationViewStyle(.stack))
    }
}

struct OnboardingAnswers {
    var id = UUID().uuidString
    var habits: [String] = []
    var goal = ""
    var nextStep = ""
    var weekly: [String] = []
    var reflection = ""
    func notebooks() -> [WellnessNotebook] {
        let daily = WellnessTextNote(id: "onboarding-daily", title: "My daily habits", body: "", items: habits.map { HabitItem(title: $0) }, isChecklist: true, noteKind: "checklist", recurrence: "daily")
        let goalNote = WellnessTextNote(id: "onboarding-goal", title: "What I’m working toward", body: goal)
        let steps = nextStep.split(separator: "\n").map { HabitItem(title: String($0), recurrence: "once") }
        let goalSteps = WellnessTextNote(id: "onboarding-steps", title: "My next steps", body: "", items: steps, isChecklist: true, noteKind: "checklist", recurrence: "once")
        let reset = WellnessTextNote(id: "onboarding-weekly", title: "My weekly reset", body: "", items: weekly.map { HabitItem(title: $0, recurrence: "weekly", isWeekly: true) }, isChecklist: true, noteKind: "checklist", recurrence: "weekly")
        return [
            WellnessNotebook(id: "onboarding-" + id + "-habits", name: "My daily habits", kind: "checklist", items: [], notes: [daily], isPrivate: true),
            WellnessNotebook(id: "onboarding-" + id + "-goals", name: "My goals", kind: "text", items: [], notes: steps.isEmpty ? [goalNote] : [goalNote, goalSteps], isPrivate: true),
            WellnessNotebook(id: "onboarding-" + id + "-weekly", name: "My weekly reset", kind: "checklist", items: [], notes: [reset, WellnessTextNote(id: "onboarding-reflection", title: "A little space for me", body: reflection)], isPrivate: true)
        ]
    }
}
struct OnboardingQuizView<Paywall: View>: View {
    var paywall: () -> Paywall
    @State private var step = 0
    @State private var answers = OnboardingAnswers()
    @State private var customHabit = ""
    @State private var customWeekly = ""
    @State private var finished = UserDefaults.standard.bool(forKey: "ApplazQuizComplete.v1")
    @State private var error: String?
    init(answers: OnboardingAnswers = OnboardingAnswers(), step: Int = 0, @ViewBuilder paywall: @escaping () -> Paywall) {
        self.paywall = paywall; _answers = State(initialValue: answers); _step = State(initialValue: step)
    }
    private let habits = ["Drink water", "Take a walk", "Stretch", "Read a few pages", "Take my vitamins", "Write a few lines"]
    private let weekly = ["Plan my meals", "Make time to rest", "Move my body", "Catch up with a friend", "Plan the week ahead"]
    var body: some View {
        Group {
            if finished { paywall() }
            else {
                ZStack { WellnessBackground(); VStack(spacing: 0) {
                    HStack { if step > 0 { Button { step -= 1 } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) } }; Spacer(); Text("Applaz").font(.system(size: 20, weight: .medium)); Spacer(); Text("\(step + 1) of 3").font(.caption).foregroundColor(.secondary) }.padding(.horizontal, 20)
                    ScrollView { VStack(alignment: .leading, spacing: 20) {
                        HStack(spacing: 8) { ForEach(0..<3) { index in Capsule().fill(index <= step ? Color.applazAccent.opacity(0.65) : Color.white.opacity(0.65)).frame(height: 4) } }
                        Image(systemName: step == 0 ? "checklist" : step == 1 ? "sparkle" : "calendar").font(.system(size: 30, weight: .light)).foregroundColor(.applazAccent).padding(.top, 16)
                        Text(step == 0 ? "A little progress, every day." : step == 1 ? "What are you working toward?" : "Make a little room for you.").font(.system(size: 26, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                        Text(step == 0 ? "Choose the habits you’d like on your daily checklist." : step == 1 ? "Fill in your goal and the first small step you’ll take." : "Choose a weekly habit and write what you’d like to make time for.").font(.system(size: 16)).foregroundColor(.secondary)
                        if step == 0 {
                            choices(habits, selection: $answers.habits)
                            HStack { TextField("Add your own habit", text: $customHabit).onSubmit(addHabit); Button(action: addHabit) { Image(systemName: "plus.circle").frame(width: 44, height: 44) } }.wellnessField()
                            ForEach(answers.habits.filter { !habits.contains($0) }, id: \.self) { text in Button { answers.habits.removeAll { $0 == text } } label: { Label(text, systemImage: "checkmark.square.fill").frame(maxWidth: .infinity, alignment: .leading).padding(14) }.wellnessCard() }
                        } else if step == 1 {
                            VStack(alignment: .leading, spacing: 8) { Text("My goal").font(.system(size: 14, weight: .medium)); ZStack(alignment: .topLeading) { TextEditor(text: $answers.goal).frame(height: 100); if answers.goal.isEmpty { Text("Write your goal here…").foregroundColor(.secondary).padding(.horizontal, 5).padding(.top, 8).allowsHitTesting(false) } }.padding(8).background(Color.white.opacity(0.6)).cornerRadius(14) }
                            TextField("My next small step", text: $answers.nextStep).wellnessField()
                        } else {
                            choices(weekly, selection: $answers.weekly)
                            HStack { TextField("Add your own weekly habit", text: $customWeekly).onSubmit(addWeekly); Button(action: addWeekly) { Image(systemName: "plus.circle").frame(width: 44, height: 44) } }.wellnessField()
                            ForEach(answers.weekly.filter { !weekly.contains($0) }, id: \.self) { text in Button { answers.weekly.removeAll { $0 == text } } label: { Label(text, systemImage: "checkmark.square.fill").frame(maxWidth: .infinity, alignment: .leading).padding(14) }.wellnessCard() }
                            TextField("Something I’d like to make time for", text: $answers.reflection).wellnessField()
                        }
                        if let error { Text(error).font(.footnote).foregroundColor(.secondary) }
                    }.padding(24) }
                }.frame(maxWidth: 560) }.safeAreaInset(edge: .bottom, spacing: 0) { continueButton.frame(maxWidth: 560) }.foregroundColor(.black).tint(.applazAccent).navigationBarHidden(true)
            }
        }
    }
    private var continueButton: some View {
        Button(step == 2 ? "Create my notebooks" : "Continue") {
            addHabit(); addWeekly()
            if step < 2 { step += 1 }
            else if WellnessStore.shared.installOnboarding(answers) { UserDefaults.standard.set(true, forKey: "ApplazQuizComplete.v1"); finished = true }
            else { error = "Your notebooks couldn’t be saved. Please try again." }
        }.buttonStyle(ApplazBubbleButtonStyle()).disabled(!canContinue).padding(.horizontal, 24).padding(.vertical, 16)
    }
    private var canContinue: Bool {
        if step == 0 { return !answers.habits.isEmpty || !customHabit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        if step == 1 { return !answers.goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !answers.nextStep.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return (!answers.weekly.isEmpty || !customWeekly.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) && !answers.reflection.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func choices(_ values: [String], selection: Binding<[String]>) -> some View {
        VStack(spacing: 0) { ForEach(values, id: \.self) { value in Button {
            if selection.wrappedValue.contains(value) { selection.wrappedValue.removeAll { $0 == value } } else { selection.wrappedValue.append(value) }
        } label: { HStack(spacing: 14) { Image(systemName: selection.wrappedValue.contains(value) ? "checkmark.square.fill" : "square").foregroundColor(.applazAccent); Text(value).foregroundColor(.black); Spacer() }.padding(.vertical, 14).contentShape(Rectangle()) }.buttonStyle(.plain); if value != values.last { Divider().opacity(0.3) } } }.wellnessCard()
    }
    private func addHabit() { let value = customHabit.trimmingCharacters(in: .whitespacesAndNewlines); if !value.isEmpty && !answers.habits.contains(value) { answers.habits.append(value) }; customHabit = "" }
    private func addWeekly() { let value = customWeekly.trimmingCharacters(in: .whitespacesAndNewlines); if !value.isEmpty && !answers.weekly.contains(value) { answers.weekly.append(value) }; customWeekly = "" }
}
