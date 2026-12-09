import BulkheadUI
import SwiftData
import SwiftUI

/// Guide tab: point-system basics, visual estimation cues, and customizable food examples.
struct GuideView: View {
    @State private var tab: GuideTab = .reference

    enum GuideTab: String, CaseIterable {
        case reference = "Reference"
        case visualCues = "Cues"
        case examples = "Examples"
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Tab", selection: $tab) {
                ForEach(GuideTab.allCases, id: \.self) {
                    Text($0.rawValue).tag($0)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 4)

            Divider()

            switch tab {
            case .reference:
                PointGuideReferenceContent()
                    .transition(.opacity)
            case .visualCues:
                PointGuideVisualCuesContent()
                    .transition(.opacity)
            case .examples:
                PointExamplesContent()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: tab)
        .navigationTitle("Guide")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct PointGuideReferenceContent: View {
    var body: some View {
        List {
            Section {
                VStack(spacing: 16) {
                    Text("Count Servings,\nNot Calories")
                        .font(.title3.bold())
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)

                    HStack(spacing: 0) {
                        PointGuideMacroCard(letter: "P", name: "Protein", kcal: 200, color: PointCategory.protein.color)
                        PointGuideMacroCard(letter: "C", name: "Carbs", kcal: 200, color: PointCategory.carb.color)
                        PointGuideMacroCard(letter: "F", name: "Fat", kcal: 120, color: PointCategory.fat.color)
                    }

                    Text("1 point = 1 standard serving of that macro. Round to the nearest 0.5.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.vertical, 12)
            }
            .listRowBackground(BulkheadPalette.gaugeEmerald.opacity(0.08))

            Section("Point Values") {
                ForEach(PointCategory.allCases) { category in
                    HStack {
                        Image(systemName: category.systemImage)
                            .foregroundStyle(category.color)
                            .frame(width: 24)
                        Text(category.displayName)
                        Spacer()
                        VStack(alignment: .trailing, spacing: 4) {
                            Text("\(Int(category.caloriesPerPoint)) kcal")
                                .font(.subheadline.bold())
                            Text(category.equivalentDescription)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }
}

struct PointGuideVisualCuesContent: View {
    @Query private var goalsArray: [UserGoals]

    private var useImperial: Bool { goalsArray.first?.useImperialUnits ?? false }

    private func w(_ grams: Int) -> String {
        guard useImperial else { return "~\(grams)g" }
        let ounces = Double(grams) * 0.035274
        return "~\(Int(ounces.rounded()))oz"
    }

    var body: some View {
        List {
            Section("Visual Cues") {
                PointGuideCueRow(
                    emoji: "🍗",
                    title: "1 Protein",
                    detail: "Palm-sized meat or fish (\(w(150)) cooked chicken)."
                )
                PointGuideCueRow(
                    emoji: "🍚",
                    title: "1 Carb",
                    detail: "A fist of cooked rice or pasta (\(w(200)) cooked)."
                )
                PointGuideCueRow(
                    emoji: "🫒",
                    title: "1 Fat",
                    detail: "1 tbsp olive oil, \(w(28)) almonds, or 1/2 avocado."
                )
                PointGuideCueRow(
                    emoji: "✌️",
                    title: "1/2 Protein",
                    detail: "2 eggs or a small tin of tuna (\(w(85)) drained)."
                )
                PointGuideCueRow(
                    emoji: "🥛",
                    title: "3/4 Protein",
                    detail: "Protein yogurt, skyr, or a whey shake."
                )
                PointGuideCueRow(
                    emoji: "🍞",
                    title: "1/2 Carb",
                    detail: "One slice of bread or half a banana."
                )
            }

            Section("Tips") {
                PointGuideTipRow(
                    systemImage: "scope",
                    color: PointCategory.protein.color,
                    title: "Round loosely",
                    detail: "Use the nearest 0.5. Precision is not the point."
                )
                PointGuideTipRow(
                    systemImage: "p.circle.fill",
                    color: PointCategory.protein.color,
                    title: "Protein can run high",
                    detail: "Aim to hit the target. Going over is fine."
                )
                PointGuideTipRow(
                    systemImage: "chart.bar.fill",
                    color: PointCategory.carb.color,
                    title: "Match carbs and fat",
                    detail: "Stay roughly on target for the best signal."
                )
                PointGuideTipRow(
                    systemImage: "wineglass.fill",
                    color: PointCategory.alcohol.color,
                    title: "Count extras too",
                    detail: "Alcohol and cheat points still use budget."
                )
                PointGuideTipRow(
                    systemImage: "fork.knife",
                    color: PointCategory.cheat.color,
                    title: "Split mixed foods",
                    detail: "Protein bar: 1P + 0.25C. Lean beef: 1.5P + 1.5F."
                )
            }
        }
    }
}

private struct PointGuideMacroCard: View {
    let letter: String
    let name: String
    let kcal: Int
    let color: Color

    var body: some View {
        VStack(spacing: 8) {
            Text(letter)
                .font(.title3.bold())
                .foregroundStyle(color)
                .frame(width: 48, height: 48)
                .background(color.opacity(0.15), in: .circle)

            Text(name)
                .font(.caption.bold())
                .foregroundStyle(color)

            Text("\(kcal) kcal")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct PointGuideCueRow: View {
    let emoji: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(emoji)
                .font(.title3)
                .frame(width: 40, height: 40)
                .background(BulkheadPalette.hullSteel.opacity(0.12), in: .rect(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline.bold())
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding(.vertical, 4)
    }
}

private struct PointGuideTipRow: View {
    let systemImage: String
    let color: Color
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: systemImage)
                .foregroundStyle(color)
                .frame(width: 40, height: 40)
                .background(color.opacity(0.12), in: .rect(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline.bold())
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding(.vertical, 4)
    }
}

#Preview {
    NavigationStack {
        GuideView()
    }
    .modelContainer(previewContainer)
}
