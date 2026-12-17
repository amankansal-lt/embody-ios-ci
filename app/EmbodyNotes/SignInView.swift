import SwiftUI

struct SignInView: View {
    @ObservedObject var session: SessionModel

    var body: some View {
        VStack(spacing: 16) {
            Text("Embody Notes").font(.largeTitle.bold())
            TextField("Email", text: $session.email)
                .textContentType(.emailAddress)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("email")
            SecureField("Password", text: $session.password)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("password")
            if let error = session.error {
                Text(error).foregroundStyle(.red).accessibilityIdentifier("error")
            }
            Button("Sign in") { session.signIn() }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("signIn")
        }
        .padding(24)
    }
}
