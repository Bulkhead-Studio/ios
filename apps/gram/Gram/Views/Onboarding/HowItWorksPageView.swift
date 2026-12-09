import BulkheadUI
import SwiftUI

struct HowItWorksPageView: View {
    let onSetTargets: () -> Void
    let onKnowTargets: () -> Void

    private let rows: [(PointCategory, String)] = [
        (.protein, "200 kcal · ~22.5g · palm of meat"),
        (.carb, "200 kcal · ~50g · fist of rice"),
        (.fat, "120 kcal · ~13g · thumb of oil"),
        (.alcohol, "200 kcal · 1 standard drink"),
        (.cheat, "200 kcal · any treat serving"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            Text("How It Works")
                .font(.largeTitle.bold())
                .padding(.bottom, 4)

            Text("Tap buttons to count points.\nEach point is a standard macro serving.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.bottom, 24)

            VStack(spacing: 10) {
                ForEach(rows, id: \.0.id) { category, detail in
                    HStack(spacing: 14) {
                        Text(category.letter)
                            .font(.system(size: 22, weight: .heavy, design: .rounded))
                            .foregroundStyle(category.color)
                            .frame(width: 40, height: 40)
                            .background(category.color.opacity(0.14))
                            .clipShape(.circle)

                        VStack(alignment: .leading, spacing: 1) {
                            Text(category.displayName).font(.subheadline.weight(.semibold))
                            Text(detail).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 32)
                }
            }

            Spacer()

            VStack(spacing: 12) {
                Button(action: onSetTargets) {
                    Text("Set my targets")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.glassProminent)
                .tint(BulkheadPalette.gaugeEmerald)

                Button(action: onKnowTargets) {
                    Text("I already know my targets")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 48)
        }
    }
}
