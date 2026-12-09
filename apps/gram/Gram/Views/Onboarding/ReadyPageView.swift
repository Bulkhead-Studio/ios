import BulkheadUI
import SwiftUI

struct ReadyPageView: View {
    let onStart: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 72))
                .foregroundStyle(BulkheadPalette.gaugeEmerald)
                .padding(.bottom, 24)

            Text("You're all set!")
                .font(.largeTitle.bold())
                .padding(.bottom, 8)

            Text("Tap P, C, or F to log a point.\nSwipe down to subtract, hold for wheel.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Spacer()

            Button(action: onStart) {
                Text("Start Tracking")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.glassProminent)
            .tint(BulkheadPalette.gaugeEmerald)
            .padding(.horizontal, 32)
            .padding(.bottom, 48)
        }
    }
}
