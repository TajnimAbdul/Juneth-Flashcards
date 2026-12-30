import SwiftUI

/// A submenu for the daily limit on new cards, in the File menu. The settings have it too.
struct NewCardLimitPicker: View {
    @Bindable var store: LibraryStore

    var body: some View {
        Picker(selection: $store.newCardLimit) {
            ForEach(NewCardLimit.choices, id: \.self) { Text($0.name) }
        } label: {
            Label("New cards a day", systemImage: "rectangle.stack.badge.plus")
        }
        .pickerStyle(.menu)
    }
}
