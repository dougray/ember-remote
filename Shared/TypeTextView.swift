import SwiftUI

/// Type on the Mac, send to whatever text field has focus on the TV.
struct TypeTextView: View {
    @Environment(AppModel.self) private var model
    @State private var text = ""
    @State private var sending = false

    var body: some View {
        HStack {
            TextField("Type to TV", text: $text)
                .textFieldStyle(.roundedBorder)
                .onSubmit(send)
            Button("Send", action: send)
                .disabled(text.isEmpty || sending)
                .keyboardShortcut(.return, modifiers: .command)
        }
        .help("Sends the text to the focused search box or field on the TV.")
    }

    private func send() {
        guard !text.isEmpty else { return }
        let toSend = text
        sending = true
        Task {
            await model.type(toSend)
            if model.statusMessage == nil { text = "" }
            sending = false
        }
    }
}
