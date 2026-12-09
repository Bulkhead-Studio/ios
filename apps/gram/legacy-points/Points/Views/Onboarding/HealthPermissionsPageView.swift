import SwiftUI

struct HealthPermissionsPageView: View {
    let onContinue: () -> Void

    @State private var enableWeight = false
    @State private var enableNutrition = false
    @State private var healthKit = HealthKitService()

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            Image(systemName: "heart.fill")
                .font(.system(size: 56))
                .foregroundStyle(.red)
                .padding(.bottom, 16)

            Text("Apple Health")
                .font(.largeTitle.bold())
                .padding(.bottom, 4)

            Text("Optional — all data stays on your device.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.bottom, 32)

            VStack(spacing: 16) {
                permissionRow(
                    icon: "scalemass",
                    title: "Read Weight",
                    description: "Sync your weight for trend charts",
                    color: .blue,
                    enabled: $enableWeight
                ) {
                    Task { await healthKit.requestWeightPermission() }
                }

                permissionRow(
                    icon: "fork.knife",
                    title: "Write Nutrition",
                    description: "Log daily macros to Health app",
                    color: .green,
                    enabled: $enableNutrition
                ) {
                    Task { await healthKit.requestNutritionPermission() }
                }
            }
            .padding(.horizontal, 32)

            Spacer()

            Button(action: onContinue) {
                Text("Continue")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(Color.accentColor)
                    .foregroundStyle(.white)
                    .clipShape(.rect(cornerRadius: 12))
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 48)
        }
    }

    private func permissionRow(
        icon: String,
        title: String,
        description: String,
        color: Color,
        enabled: Binding<Bool>,
        onEnable: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(color)
                .frame(width: 40)

            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(description).font(.caption).foregroundStyle(.secondary)
            }

            Spacer()

            Toggle("", isOn: enabled)
                .labelsHidden()
                .onChange(of: enabled.wrappedValue) { _, newValue in
                    if newValue { onEnable() }
                }
        }
        .padding()
        .background(Color(.secondarySystemBackground))
        .clipShape(.rect(cornerRadius: 12))
    }
}
