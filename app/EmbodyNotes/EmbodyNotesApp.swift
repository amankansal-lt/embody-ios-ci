import SwiftUI

@main
struct EmbodyNotesApp: App {
    @StateObject private var session = SessionModel()

    var body: some Scene {
        WindowGroup {
            if session.isSignedIn {
                NotesView(session: session)
            } else {
                SignInView(session: session)
            }
        }
    }
}
