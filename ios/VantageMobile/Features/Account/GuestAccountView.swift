import SwiftUI

/// Local accounts are optional. Guests can also turn off configured usage reporting.
struct GuestAccountView: View {
    let create: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var shareUsage = UsageReporter.shared.isEnabled

    var body: some View {
        NavigationStack {
            List {
                Section("On this iPhone") {
                    Text("You can record, analyze and share games without an account.")
                    Button("Create optional local account", action: create)
                }
                if UsageReporter.shared.isConfigured {
                    Toggle("Share anonymous usage", isOn: $shareUsage)
                        // The app's ink tint is near white in dark, where an on switch would vanish.
                        .tint(Theme.Colors.accent)
                        .onChange(of: shareUsage) { _, enabled in UsageReporter.shared.isEnabled = enabled }
                }
            }
            .navigationTitle("Account")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
