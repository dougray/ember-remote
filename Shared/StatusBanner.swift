import SwiftUI

struct StatusBanner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let message = model.pairingMessage ?? model.statusMessage {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.core)
                Text(message).foregroundStyle(Theme.ash)
                Spacer()
                if case .unreachable = model.pairing {
                    Button("Reconnect") { Task { await model.reconnect() } }
                        .buttonStyle(.borderless)
                        .foregroundStyle(Theme.ash)
                } else if model.pairing == .needsAllowOnTV || model.pairing == .connecting {
                    ProgressView().controlSize(.small)
                }
                if model.pairingMessage == nil {
                    Button("Dismiss") { model.statusMessage = nil }
                        .buttonStyle(.borderless)
                        .foregroundStyle(Theme.ashDim)
                }
            }
            .padding(10)
            .background(Theme.coal, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.ember.opacity(0.6)))
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isStaticText)
        }
    }
}
