import RelayKit
import SwiftUI

/// Which TV the watch drives.
struct TVPicker: View {
    @EnvironmentObject private var model: WatchModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List(model.tvs) { tv in
            Button {
                model.select(tv)
                dismiss()
            } label: {
                HStack {
                    Text(tv.name)
                    Spacer()
                    if tv.id == model.currentTV?.id { Image(systemName: "checkmark").foregroundStyle(WatchTheme.ember) }
                }
            }
        }
        .navigationTitle("TV")
    }
}
