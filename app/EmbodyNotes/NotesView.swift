import SwiftUI

struct NotesView: View {
    @ObservedObject var session: SessionModel
    @State private var draft = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        TextField("New note", text: $draft).accessibilityIdentifier("newNote")
                        Button("Add") {
                            session.add(draft)
                            draft = ""
                        }
                        .accessibilityIdentifier("addNote")
                    }
                }
                Section("Notes") {
                    ForEach(session.notes, id: \.self) { Text($0) }
                }
            }
            .navigationTitle("Notes")
            .toolbar {
                Button("Sign out") { session.signOut() }.accessibilityIdentifier("signOut")
            }
        }
    }
}
