import BulkheadUI
import SwiftUI

struct WelcomePageView: View {
    let onGetStarted: () -> Void
    let onSkip: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            ZStack {
                Circle().fill(PointCategory.protein.color.opacity(0.85)).frame(width: 80, height: 80).offset(x: -24, y: -12)
                Circle().fill(PointCategory.carb.color.opacity(0.85)).frame(width: 80, height: 80).offset(x: 24, y: -12)
                Circle().fill(PointCategory.fat.color.opacity(0.85)).frame(width: 80, height: 80).offset(x: 0, y: 20)
            }
            .frame(width: 140, height: 120)

            Spacer().frame(height: 32)

            Text(GramConfig.displayName)
                .font(.system(size: 48, weight: .bold, design: .rounded))

            Text("Zero-friction macro points.\nNo food database. Apple Health native.")
                .font(.title3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 8)
                .padding(.horizontal, 24)

            Spacer()

            VStack(spacing: 12) {
                Button(action: onGetStarted) {
                    Text("Get Started")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.glassProminent)
                .tint(BulkheadPalette.gaugeEmerald)

                Button(action: onSkip) {
                    Text("Skip — set up later")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 48)
        }
    }
}
