import XCTest
@testable import EmbodyNotes

final class CredentialsTests: XCTestCase {
    func testAcceptsValidCredentials() {
        XCTAssertNoThrow(try Credentials.validate(email: "dev@testmu.ai", password: "secret1").get())
    }

    func testRejectsEmailWithoutDomain() {
        XCTAssertEqual(failure(email: "dev@", password: "secret1"), .invalidEmail)
    }

    func testRejectsShortPassword() {
        XCTAssertEqual(failure(email: "dev@testmu.ai", password: "123"), .shortPassword)
    }

    @MainActor
    func testAddKeepsNewestFirstAndIgnoresBlank() {
        let session = SessionModel()
        session.add("first")
        session.add("   ")
        session.add("second")
        XCTAssertEqual(Array(session.notes.prefix(2)), ["second", "first"])
    }

    private func failure(email: String, password: String) -> Credentials.Failure? {
        if case .failure(let reason) = Credentials.validate(email: email, password: password) { return reason }
        return nil
    }
}
