import SwiftUI
import SwiftData

/// Combined help sheet for point-system basics, cues, examples, and meals.
/// Presented from the ? button on the Today view.
struct HelpView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var tab: HelpTab = .reference

    enum HelpTab: String, CaseIterable {
        case reference = "Reference"
        case visualCues = "Cues"
        case examples = "Examples"
        case meals = "Meals"
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Tab", selection: $tab) {
                    ForEach(HelpTab.allCases, id: \.self) {
                        Text($0.rawValue).tag($0)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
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
                case .meals:
                    MealsReferenceView()
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: tab)
            .navigationTitle("How Points Work")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
