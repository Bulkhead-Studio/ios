import SwiftUI

/// Asymmetric bento-grid: Alcohol + Cheat stacked left, Cheat Meal tall right, Custom full-width below.
struct SubCategoryButtonsView: View {
    let alcoholPoints: Double
    let cheatPoints: Double
    let increment: Double
    let onAdd: (PointCategory, Double) -> Void
    let onSubtract: (PointCategory, Double) -> Void
    let onCheatMeal: () -> Void
    let onCustomDial: () -> Void

    @State private var tapTrigger = 0
    @State private var subtractTrigger = 0

    var body: some View {
        VStack(spacing: 10) {
            // Top row: Alcohol + Cheat + Cheat Meal
            HStack(alignment: .top, spacing: 10) {
                trackerCell(
                    emoji: "🍷",
                    label: "Alcohol",
                    color: PointCategory.alcohol.color,
                    current: alcoholPoints,
                    onTap: { tapTrigger += 1; onAdd(.alcohol, increment) },
                    onSubtract: { subtractTrigger += 1; onSubtract(.alcohol, increment) }
                )
                trackerCell(
                    emoji: "🔥",
                    label: "Cheat",
                    color: PointCategory.cheat.color,
                    current: cheatPoints,
                    onTap: { tapTrigger += 1; onAdd(.cheat, increment) },
                    onSubtract: { subtractTrigger += 1; onSubtract(.cheat, increment) }
                )
                cheatMealCell
            }

            // Bottom: Custom full width
            customCell
        }
        .padding(.horizontal)
        .sensoryFeedback(.impact(weight: .medium), trigger: tapTrigger)
        .sensoryFeedback(.impact(weight: .light), trigger: subtractTrigger)
    }

    // MARK: - Tracker cell (Alcohol / Cheat)

    private func trackerCell(
        emoji: String,
        label: String,
        color: Color,
        current: Double,
        onTap: @escaping () -> Void,
        onSubtract: @escaping () -> Void
    ) -> some View {
        let active = current > 0
        return Button(action: onTap) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top) {
                    Text(emoji).font(.title2)
                    Spacer()
                    if active {
                        Button(action: onSubtract) {
                            Image(systemName: "minus")
                                .font(.caption2.bold())
                                .foregroundStyle(color)
                                .frame(width: 26, height: 26)
                                .background(color.opacity(0.15))
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                    }
                }

                Spacer(minLength: 0)

                if active {
                    Text(current.pointString)
                        .font(.title3.bold())
                        .foregroundStyle(color)
                        .contentTransition(.numericText())
                        .animation(.spring(response: 0.3), value: current)
                }

                Text(label)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(active ? color : .secondary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 80, alignment: .topLeading)
            .background(active ? color.opacity(0.1) : Color(.secondarySystemBackground))
            .clipShape(.rect(cornerRadius: 16))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(active ? color.opacity(0.3) : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Cheat Meal (tall right card)

    private var cheatMealCell: some View {
        Button(action: onCheatMeal) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top) {
                    Text("🍕").font(.title2)
                    Spacer()
                    Image(systemName: "plus.circle.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.red.opacity(0.5))
                }

                Spacer(minLength: 0)

                Text("Cheat\nMeal")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.red)
                    .lineSpacing(1)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 80, alignment: .topLeading)
            .background(Color.red.opacity(0.07))
            .clipShape(.rect(cornerRadius: 16))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color.red.opacity(0.18), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Custom Dial

    private var customCell: some View {
        Button(action: onCustomDial) {
            HStack(spacing: 12) {
                Image(systemName: "slider.horizontal.3")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Custom")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text("Fine-tune P · C · F · A · X amounts")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(14)
            .frame(maxWidth: .infinity)
            .background(Color(.secondarySystemBackground))
            .clipShape(.rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }
}
