import SwiftUI

/// A deck or folder that was just made, and the name being typed for it.
struct Naming: Equatable {
    let id: UUID
    var name: String
}

/// Takes the place of a tile's title while it's being named, as in the Finder: the name starts out selected,
/// so typing replaces it. Return or a click elsewhere keeps the name, and Escape takes the tile away.
struct NameField: View {
    @Binding var name: String
    let style: TextStyle
    let finish: () -> Void
    let cancel: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("Name", text: $name)
            .textFieldStyle(.plain)
            .textStyle(style)
            .labelsHidden()
            .foregroundStyle(Color.ink)
            .focused($isFocused)
            .onSubmit(finish)
            .onExitCommand(perform: cancel)
            .background {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.surfaceCard)
                    .strokeBorder(Color.accentColor, lineWidth: 2)
                    // Drawn around the name, which stays where the title will be.
                    .padding(.horizontal, -6)
            }
            .onClickOutside(ignoring: [], perform: finish)
            .onAppear { isFocused = true }
    }
}
