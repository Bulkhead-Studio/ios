import SwiftUI

/// Quick reference: what each point means in calories and macro grams.
struct ReferenceCardView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("How Points Work") {
                    Text("Instead of counting calories, you count **points** — one per standardised macro serving. Protein and Carb points = ~200 kcal. Fat points = ~120 kcal.")
                        .font(.subheadline)
                        .padding(.vertical, 4)
                }

                Section("Point Values") {
                    ForEach(PointCategory.allCases) { category in
                        HStack {
                            Image(systemName: category.systemImage)
                                .foregroundStyle(category.color)
                                .frame(width: 24)
                            Text(category.displayName)
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text("\(Int(category.caloriesPerPoint)) kcal")
                                    .font(.subheadline.bold())
                                Text(category.equivalentDescription)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section("Visual Cues") {
                    cueRow("1 Protein", description: "Palm-sized piece of meat or fish (~150g chicken)")
                    cueRow("1 Carb", description: "Fist-sized portion of rice or pasta (cooked)")
                    cueRow("1 Fat", description: "Thumb-sized amount of oil or nut butter")
                    cueRow("½ Protein", description: "2 eggs or a small tin of tuna")
                    cueRow("½ Carb", description: "One slice of bread or half a banana")
                }

                Section("Tips") {
                    Text("• Round to the nearest 0.5 point — precision isn't the goal.\n• Protein: aim to hit target; going over is fine.\n• Carbs & fat: roughly match targets for best results.\n• Alcohol and cheat points count toward your calorie budget.")
                        .font(.subheadline)
                        .padding(.vertical, 4)
                }
            }
            .navigationTitle("How Points Work")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func cueRow(_ title: String, description: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.subheadline.weight(.medium))
            Text(description).font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}
