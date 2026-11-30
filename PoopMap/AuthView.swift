import SwiftUI
import Supabase

/// Email + password sign in / sign up.
struct AuthView: View {
    @State private var email = ""
    @State private var password = ""
    @State private var isSignUp = false
    @State private var isWorking = false
    @State private var message: String?

    var body: some View {
        VStack(spacing: 20) {
            Spacer()

            Text("💩")
                .font(.system(size: 80))
            Text("Poop Map")
                .font(.largeTitle.bold())

            VStack(spacing: 12) {
                TextField("Email", text: $email)
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding()
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))

                SecureField("Password (6+ characters)", text: $password)
                    .textContentType(isSignUp ? .newPassword : .password)
                    .padding()
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
            }

            Button {
                Task { await submit() }
            } label: {
                Group {
                    if isWorking {
                        ProgressView()
                    } else {
                        Text(isSignUp ? "Create account" : "Log in")
                    }
                }
                .frame(maxWidth: .infinity)
                .padding()
            }
            .buttonStyle(.borderedProminent)
            .tint(.brown)
            .disabled(isWorking || email.isEmpty || password.count < 6)

            Button(isSignUp ? "Have an account? Log in" : "New here? Create an account") {
                isSignUp.toggle()
                message = nil
            }
            .font(.footnote)

            if let message {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            Spacer()
        }
        .padding(24)
    }

    private func submit() async {
        isWorking = true
        message = nil
        defer { isWorking = false }

        let email = email.trimmingCharacters(in: .whitespaces)
        do {
            if isSignUp {
                let response = try await supabase.auth.signUp(email: email, password: password)
                // If email confirmation is on in Supabase, there's no session until they click the link.
                if response.session == nil {
                    message = "Check your email to confirm your account, then log in."
                    isSignUp = false
                }
            } else {
                try await supabase.auth.signIn(email: email, password: password)
            }
            // On success, RootView switches to HomeView via authStateChanges.
        } catch {
            message = error.localizedDescription
        }
    }
}

#Preview {
    AuthView()
}
