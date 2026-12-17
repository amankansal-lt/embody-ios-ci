import XCTest

final class SignInFlowTests: XCTestCase {
    func testSignInAndAddNote() {
        let app = XCUIApplication()
        app.launch()
        let email = app.textFields["email"]
        XCTAssertTrue(email.waitForExistence(timeout: 10))
        email.tap()
        email.typeText("dev@testmu.ai")
        let password = app.secureTextFields["password"]
        password.tap()
        password.typeText("secret1")
        app.buttons["signIn"].tap()

        let newNote = app.textFields["newNote"]
        XCTAssertTrue(newNote.waitForExistence(timeout: 10))
        newNote.tap()
        newNote.typeText("Built and tested on Embody")
        app.buttons["addNote"].tap()
        XCTAssertTrue(app.staticTexts["Built and tested on Embody"].waitForExistence(timeout: 5))
    }
}
