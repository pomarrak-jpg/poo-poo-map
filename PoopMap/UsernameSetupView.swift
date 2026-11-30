import SwiftUI

/// First-time screen: pick the username your friends will add you by.
struct UsernameSetupView: View {
    @EnvironmentObject private var model: AppModel
    @State private var username = ""
    @State private var isSaving = false
    @State private var message: String?

    private var cleaned: String {
        username.trimmingCharacters(in: .whitespaces).lowercased()
    }

    private var isValid: Bool {
        cleaned.range(of: "^[a-z0-9_]{3,20}$", options: .regularExpression) != nil
    }

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Text("👋").font(.system(size: 70))
            Text("Pick a username")
                .font(.title.bold())
            Text("Friends add you with this. 3–20 letters, numbers, or _")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            TextField("e.g. poopking", text: $username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding()
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))

            Button {
                Task { await save() }
            } label: {
                Group {
                    if isSaving { ProgressView() } else { Text("Let's go 💩") }
                }
                .frame(maxWidth: .infinity)
                .padding()
            }
            .buttonStyle(.borderedProminent)
            .tint(.brown)
            .disabled(!isValid || isSaving)

            if let message {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }
            Spacer()
        }
        .padding(24)
    }

    private func save() async {
        isSaving = true
        message = nil
        defer { isSaving = false }
        do {
            try await model.createProfile(username: cleaned)
        } catch {
            message = error.localizedDescription.contains("duplicate")
                ? "That username is taken. Try another one."
                : error.localizedDescription
        }
    }
}
