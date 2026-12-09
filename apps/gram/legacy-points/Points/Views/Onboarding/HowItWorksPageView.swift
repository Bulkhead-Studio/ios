import SwiftUI

struct HowItWorksPageView: View {
    let onSetTargets: () -> Void
    let onKnowTargets: () -> Void

    private let rows: [(String, Color, String, String)] = [
        ("P", .blue, "Protein", "200 kcal · ~22g · palm of meat"),
        ("C", .orange, "Carbs", "200 kcal · ~50g · fist of rice"),
        ("F", .green, "Fat", "120 kcal · ~13g · thumb of oil"),
        ("A", .purple, "Alcohol", "200 kcal · 1 standard drink"),
        ("X", .red, "Cheat", "200 kcal · any treat serving"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            Text("How It Works")
                .font(.largeTitle.bold())
                .padding(.bottom, 4)

            Text("Tap buttons to count points.\nEach point is a fixed-size serving.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.bottom, 24)

            VStack(spacing: 10) {
                ForEach(rows, id: \.0) { letter, color, name, detail in
                    HStack(spacing: 14) {
                        Text(letter)
                            .font(.system(size: 22, weight: .heavy, design: .rounded))
                            .foregroundStyle(color)
                            .frame(width: 40, height: 40)
                            .background(color.opacity(0.12))
                            .clipShape(.circle)

                        VStack(alignment: .leading, spacing: 1) {
                            Text(name).font(.subheadline.weight(.semibold))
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
                        .padding(.vertical, 16)
                        .background(Color.accentColor)
                        .foregroundStyle(.white)
                        .clipShape(.rect(cornerRadius: 12))
                }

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
