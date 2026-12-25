import SwiftUI

#if UI_TEST_HOST
struct UITestMenuBarDiagnostics: View {
    let isFixtureReady: Bool
    let searchStatus: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if isFixtureReady {
                Text("Fixture ready")
                    .font(.caption2)
                    .accessibilityLabel("Fixture ready")
                    .accessibilityIdentifier("menu.fixtureReady")
            }
            Text(searchStatus)
                .font(.caption2)
                .accessibilityLabel(searchStatus)
                .accessibilityIdentifier("menu.searchStatus")
        }
        .foregroundStyle(.secondary)
    }
}
#endif
