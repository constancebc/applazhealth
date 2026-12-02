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
        let weeklyNotes = reflection.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? [reset] : [reset, WellnessTextNote(id: "onboarding-reflection", title: "A little space for me", body: reflection)]
        return [
            WellnessNotebook(id: "onboarding-" + id + "-habits", name: "My daily habits", kind: "checklist", items: [], notes: [daily], isPrivate: true),
            WellnessNotebook(id: "onboarding-" + id + "-goals", name: "My goals", kind: "text", items: [], notes: steps.isEmpty ? [goalNote] : [goalNote, goalSteps], isPrivate: true),
            WellnessNotebook(id: "onboarding-" + id + "-weekly", name: "My weekly reset", kind: "checklist", items: [], notes: weeklyNotes, isPrivate: true)
        ]
    }
}
struct OnboardingQuizView<Paywall: View>: View {
    var paywall: () -> Paywall
    @State private var step = 0
    @State private var answers = OnboardingAnswers()
    @State private var habitsText = ""
    @State private var weeklyText = ""
    @State private var finished = UserDefaults.standard.bool(forKey: "ApplazQuizComplete.v1")
    @State private var error: String?
    init(answers: OnboardingAnswers = OnboardingAnswers(), step: Int = 0, @ViewBuilder paywall: @escaping () -> Paywall) {
        self.paywall = paywall
        _answers = State(initialValue: answers); _step = State(initialValue: step)
        _habitsText = State(initialValue: answers.habits.joined(separator: "\n"))
        _weeklyText = State(initialValue: answers.weekly.joined(separator: "\n"))
    }
    private var input: Binding<String> {
        if step == 0 { return $habitsText }
        if step == 1 { return $answers.goal }
        return $weeklyText
    }
    var body: some View {
        Group {
            if finished { paywall() }
            else {
                ZStack { WellnessBackground(); VStack(spacing: 0) {
                    HStack {
                        Button { if step > 0 { step -= 1 } } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }.opacity(step > 0 ? 1 : 0).disabled(step == 0)
                        Spacer(); Text("Applaz").font(.system(size: 20, weight: .medium)); Spacer()
                        Text("\(step + 1) of 3").font(.caption).foregroundColor(.secondary).frame(width: 44)
                    }.padding(.horizontal, 20)
                    ScrollView { VStack(alignment: .leading, spacing: 20) {
                        HStack(spacing: 8) { ForEach(0..<3) { index in Capsule().fill(index <= step ? Color.applazAccent.opacity(0.65) : Color.white.opacity(0.65)).frame(height: 4) } }
                        Text(step == 0 ? "Write your daily habits" : step == 1 ? "Write one goal" : "Write your weekly tasks")
                            .font(.system(size: 26, weight: .medium)).fixedSize(horizontal: false, vertical: true).padding(.top, 22)
                        Text(step == 0 ? "Write one habit per line. We’ll turn your words into a daily checklist." : step == 1 ? "What do you want to achieve? We’ll save your answer as a note." : "Write one task per line. We’ll turn your words into a weekly checklist.")
                            .font(.system(size: 16)).foregroundColor(.secondary)
                        ZStack(alignment: .topLeading) {
                            TextEditor(text: input).font(.system(size: 17)).frame(height: 200).padding(12)
                            if input.wrappedValue.isEmpty { Text("Tap here to write…").font(.system(size: 17)).foregroundColor(.secondary).padding(.horizontal, 17).padding(.top, 20).allowsHitTesting(false) }
                        }.background(Color.white.opacity(0.65)).cornerRadius(16)
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.applazAccent.opacity(0.15)))
                            .accessibilityLabel(step == 0 ? "Your daily habits" : step == 1 ? "Your goal" : "Your weekly tasks")
                        if let error { Text(error).font(.footnote).foregroundColor(.secondary) }
                    }.padding(24) }
                }.frame(maxWidth: 560) }
                .safeAreaInset(edge: .bottom, spacing: 0) { continueButton.frame(maxWidth: 560) }
                .foregroundColor(.black).tint(.applazAccent).navigationBarHidden(true)
            }
        }
    }
    private var continueButton: some View {
        Button(step == 2 ? "Create my notebooks" : "Continue") {
            answers.habits = Self.lines(habitsText)
            answers.weekly = Self.lines(weeklyText)
            answers.goal = answers.goal.trimmingCharacters(in: .whitespacesAndNewlines)
            if step < 2 { step += 1 }
            else if WellnessStore.shared.installOnboarding(answers) { UserDefaults.standard.set(true, forKey: "ApplazQuizComplete.v1"); finished = true }
            else { error = "Your notebooks couldn’t be saved. Please try again." }
        }.buttonStyle(ApplazBubbleButtonStyle()).disabled(input.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).padding(.horizontal, 24).padding(.vertical, 16)
    }
    static func lines(_ text: String) -> [String] {
        text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
}
