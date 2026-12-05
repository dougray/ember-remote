import SwiftUI

/// Type on the Mac, send to whatever text field has focus on the TV.
struct TypeTextView: View {
    @Environment(AppModel.self) private var model
    @State private var text = ""
    @State private var sending = false
    @FocusState private var focused: Bool

    var body: some View {
        HStack {
            TextField("", text: $text, prompt: Text("Type to TV").foregroundStyle(Theme.ashDim))
                #if os(iOS)
                .textFieldStyle(.plain)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .foregroundStyle(Theme.ember)
                .background(Color.black, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.ember, lineWidth: 1.5))
                .tint(Theme.ember)
                #else
                .textFieldStyle(.roundedBorder)
                #endif
                .focused($focused)
                .onSubmit(send)
                #if os(iOS)
                .submitLabel(.send)
                .toolbar {
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        Button("Done") { focused = false }
                    }
                }
                #endif
            Button(action: send) {
                #if os(iOS)
                Text("Send")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.black)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Theme.ember, in: RoundedRectangle(cornerRadius: 10))
                    .opacity(text.isEmpty || sending ? 0.5 : 1)
                #else
                Text("Send")
                #endif
            }
                .buttonStyle(.plain)
                .disabled(text.isEmpty || sending)
                .keyboardShortcut(.return, modifiers: .command)
        }
        .help("Sends the text to the focused search box or field on the TV.")
    }

    private func send() {
        guard !text.isEmpty else { return }
        let toSend = text
        sending = true
        focused = false   // put the keyboard away so the tabs are reachable again
        Task {
            await model.type(toSend)
            if model.statusMessage == nil { text = "" }
            sending = false
        }
    }
}
