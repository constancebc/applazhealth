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
    @State private var habitRows = [""]
    @State private var weeklyRows = [""]
    @FocusState private var focusedRow: Int?
    @State private var finished = UserDefaults.standard.bool(forKey: "ApplazQuizComplete.v1")
    @State private var error: String?
    init(answers: OnboardingAnswers = OnboardingAnswers(), step: Int = 0, @ViewBuilder paywall: @escaping () -> Paywall) {
        self.paywall = paywall
        _answers = State(initialValue: answers); _step = State(initialValue: step)
        _habitRows = State(initialValue: Self.startingRows(answers.habits))
        _weeklyRows = State(initialValue: Self.startingRows(answers.weekly))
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
                        Text(step == 0 ? "What would you like to make time for each day?" : step == 1 ? "What is a goal you want to work toward?" : "What would you like your week to look like?")
                            .font(.system(size: 26, weight: .medium)).fixedSize(horizontal: false, vertical: true).padding(.top, 22)
                        Text(step == 0 ? "Think about how you want to feel and what you’d like to make more space for. Write five habits you want to build into your day, in your own words." : step == 1 ? "Think about something that matters to you and a change you’d like to see in your life. Write what you want to achieve and why it matters to you." : "Think about what you want to make time for and what would help you feel good about your week. Write five things you’d like to do regularly, at a pace that works for you.")
                            .font(.system(size: 16)).foregroundColor(.secondary)
                        if step == 1 {
                            ZStack(alignment: .topLeading) {
                                TextEditor(text: $answers.goal).font(.system(size: 17)).frame(height: 200).padding(12)
                                if answers.goal.isEmpty { Text("Tap here to write…").font(.system(size: 17)).foregroundColor(.secondary).padding(.horizontal, 17).padding(.top, 20).allowsHitTesting(false) }
                            }.background(Color.white.opacity(0.65)).cornerRadius(16)
                                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.applazAccent.opacity(0.15)))
                                .accessibilityLabel("Your goal")
                        } else { checklistInput }
                        if let error { Text(error).font(.footnote).foregroundColor(.secondary) }
                    }.padding(24) }
                }.frame(maxWidth: 560) }
                .safeAreaInset(edge: .bottom, spacing: 0) { continueButton.frame(maxWidth: 560) }
                .foregroundColor(.black).tint(.applazAccent).navigationBarHidden(true).onChange(of: step) { _ in focusedRow = nil }
            }
        }
    }
    private var continueButton: some View {
        Button(step == 2 ? "Create my notebooks" : "Continue") {
            answers.habits = Self.completedRows(habitRows)
            answers.weekly = Self.completedRows(weeklyRows)
            answers.goal = answers.goal.trimmingCharacters(in: .whitespacesAndNewlines)
            if step < 2 { step += 1 }
            else if WellnessStore.shared.installOnboarding(answers) { UserDefaults.standard.set(true, forKey: "ApplazQuizComplete.v1"); finished = true }
            else { error = "Your notebooks couldn’t be saved. Please try again." }
        }.buttonStyle(ApplazBubbleButtonStyle()).disabled(!canContinue).padding(.horizontal, 24).padding(.vertical, 16)
    }
    private var canContinue: Bool {
        step == 1 ? !answers.goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty : Self.completedRows(step == 0 ? habitRows : weeklyRows).count == 5
    }
    private var checklistInput: some View {
        let weekly = step == 2
        let rows = weekly ? weeklyRows : habitRows
        return VStack(alignment: .leading, spacing: 12) {
            VStack(spacing: 0) {
                ForEach(rows.indices, id: \.self) { index in
                    HStack(spacing: 14) {
                        Image(systemName: "square").font(.system(size: 22, weight: .regular)).foregroundColor(.applazAccent).accessibilityHidden(true)
                        TextField(weekly ? "Write a weekly task" : "Write a daily habit", text: rowBinding(index, weekly: weekly))
                            .font(.system(size: 17)).focused($focusedRow, equals: index)
                            .submitLabel(index < 4 ? .next : .done)
                            .onSubmit { focusedRow = index + 1 < (weekly ? weeklyRows.count : habitRows.count) ? index + 1 : nil }
                            .accessibilityLabel("\(weekly ? "Weekly task" : "Daily habit") \(index + 1)")
                    }.frame(minHeight: 56).padding(.horizontal, 16)
                    if index < rows.count - 1 { Divider().opacity(0.3).padding(.leading, 52) }
                }
            }.padding(.vertical, 4).background(Color.white.opacity(0.65)).cornerRadius(16)
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.applazAccent.opacity(0.15)))
        }
    }
    private func rowBinding(_ index: Int, weekly: Bool) -> Binding<String> {
        Binding(get: { (weekly ? weeklyRows : habitRows)[index] }, set: { value in
            if weekly { weeklyRows = Self.updatedRows(weeklyRows, index: index, text: value) }
            else { habitRows = Self.updatedRows(habitRows, index: index, text: value) }
        })
    }
    static func startingRows(_ items: [String]) -> [String] {
        var rows = Array(items.prefix(5))
        if rows.isEmpty || (rows.count < 5 && !(rows.last ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) { rows.append("") }
        return rows
    }
    static func updatedRows(_ existing: [String], index: Int, text: String) -> [String] {
        var rows = existing
        guard rows.indices.contains(index) else { return rows }
        rows[index] = text
        if index == rows.count - 1 && rows.count < 5 && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { rows.append("") }
        return rows
    }
    static func completedRows(_ rows: [String]) -> [String] {
        rows.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
    static func lines(_ text: String) -> [String] {
        text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
}
