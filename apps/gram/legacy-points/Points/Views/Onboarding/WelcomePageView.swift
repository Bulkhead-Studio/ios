import SwiftUI

struct WelcomePageView: View {
    let onGetStarted: () -> Void
    let onSkip: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            // App icon concept: three overlapping circles
            ZStack {
                Circle().fill(Color.blue.opacity(0.8)).frame(width: 80, height: 80).offset(x: -24, y: -12)
                Circle().fill(Color.orange.opacity(0.8)).frame(width: 80, height: 80).offset(x: 24, y: -12)
                Circle().fill(Color.green.opacity(0.8)).frame(width: 80, height: 80).offset(x: 0, y: 20)
            }
            .frame(width: 140, height: 120)

            Spacer().frame(height: 32)

            Text("Track")
                .font(.system(size: 48, weight: .bold, design: .rounded))

            Text("Simple nutrition tracking.\nNo food database. No calorie counting.")
                .font(.title3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 8)

            Spacer()

            VStack(spacing: 12) {
                Button(action: onGetStarted) {
                    Text("Get Started")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(Color.accentColor)
                        .foregroundStyle(.white)
                        .clipShape(.rect(cornerRadius: 12))
                }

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
