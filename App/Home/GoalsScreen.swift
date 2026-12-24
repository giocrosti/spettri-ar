import SwiftUI
import VectorARCore

/// Obiettivi del giorno, coi premi da ritirare, e i record.
struct GoalsScreen: View {
    @ObservedObject private var store = ProfileStore.shared

    var body: some View {
        let profile = store.profile
        MenuScreen {
            VStack(spacing: 14) {
                ScreenHeader(title: tr("Obiettivi di oggi", "Today’s goals"))
                HStack(alignment: .top, spacing: 16) {
                    VStack(spacing: 10) { ForEach(profile.goals) { goal in row(goal, profile) } }
                    records(profile).frame(width: 250)
                }.frame(maxHeight: .infinity, alignment: .top)
            }
        }.onAppear { store.change { _ in } }
    }

    private func row(_ goal: DailyGoal, _ profile: PlayerProfile) -> some View {
        let done = goal.progress(profile.day), taken = profile.claimed.contains(goal.id)
        return HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Text(goal.title).font(.headline)
                    Spacer()
                    Text("\(done)/\(goal.target)").font(.headline.monospacedDigit()).foregroundStyle(.white.opacity(0.7))
                }
                GeometryReader { box in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.14))
                        Capsule().fill(Theme.soul).frame(width: box.size.width * CGFloat(done) / CGFloat(goal.target))
                    }
                }.frame(height: 8)
            }
            Button { store.change { _ = $0.claim(goal) } } label: {
                Group {
                    if taken { Label(tr("Preso", "Done"), systemImage: "checkmark").font(.headline) }
                    else { HStack(spacing: 4) { Text("+").font(.headline); SoulTag(amount: goal.reward, size: 18) } }
                }
                .frame(width: 104, height: 48)
                .background(profile.reached(goal) && !taken ? Theme.red : Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
                .opacity(taken ? 0.6 : 1)
            }
            .buttonStyle(SteadyButtonStyle()).disabled(!profile.reached(goal) || taken)
            .accessibilityLabel(tr("Ritira \(goal.reward) anime", "Claim \(goal.reward) souls")).accessibilityIdentifier("goal.\(goal.id)")
        }
        .padding(14).background(Theme.panel, in: RoundedRectangle(cornerRadius: 16))
    }

    private func records(_ profile: PlayerProfile) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            Text(tr("Record", "Records")).font(Theme.title(22)).foregroundStyle(Theme.bone)
            ForEach(GhostLevel.allCases, id: \.self) { level in
                line(level.title, profile.records[level.rawValue].map { tr("ondata \($0)", "wave \($0)") } ?? "—")
            }
            Divider()
            line(tr("Partite", "Games"), profile.matches.grouped)
            line(tr("Fantasmi", "Ghosts"), profile.totalKills.grouped)
        }
        .padding(16).background(Theme.panel, in: RoundedRectangle(cornerRadius: 16))
    }

    private func line(_ name: String, _ value: String) -> some View {
        HStack { Text(name).foregroundStyle(.white.opacity(0.75)); Spacer(); Text(value).fontWeight(.bold).monospacedDigit() }.font(.subheadline)
    }
}
