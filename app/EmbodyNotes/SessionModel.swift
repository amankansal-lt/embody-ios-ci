import Foundation

@MainActor
final class SessionModel: ObservableObject {
    @Published var email = ""
    @Published var password = ""
    @Published private(set) var isSignedIn = false
    @Published private(set) var error: String?
    @Published private(set) var notes: [String] = ["Try Embody on a real iPhone"]

    func signIn() {
        switch Credentials.validate(email: email, password: password) {
        case .success:
            error = nil
            isSignedIn = true
        case .failure(let reason):
            error = reason.message
        }
    }

    func signOut() {
        isSignedIn = false
        password = ""
    }

    func add(_ note: String) {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        notes.insert(trimmed, at: 0)
    }
}

enum Credentials {
    enum Failure: Error, Equatable {
        case invalidEmail, shortPassword

        var message: String {
            switch self {
            case .invalidEmail: "Enter a valid email address"
            case .shortPassword: "Password must be at least 6 characters"
            }
        }
    }

    static func validate(email: String, password: String) -> Result<Void, Failure> {
        let parts = email.split(separator: "@")
        guard parts.count == 2, parts[1].contains(".") else { return .failure(.invalidEmail) }
        guard password.count >= 6 else { return .failure(.shortPassword) }
        return .success(())
    }
}
