import SwiftUI

struct DeckWizardView: View {
    let wizard: DeckWizard
    let close: () -> Void

    @Environment(LibraryStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { window in
            let size = CGSize(
                width: min(857, window.size.width * 0.595),
                height: min(493, max(340, window.size.height * 0.544))
            )
            ZStack {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .overlay(Color.black.opacity(colorScheme == .dark ? 0.35 : 0.18))
                    .contentShape(.rect)
                    .onTapGesture(perform: close)
                    .accessibilityHidden(true)

                WizardCard(page: wizard.page, deckTitles: store.decks.map(\.title), actions: actions)
                    .revealOnAppear(wizard.thrownPage != nil)
                    .id(wizard.page.id)
                    .transition(.identity)
                    .frame(width: size.width, height: size.height)

                if let thrown = wizard.thrownPage {
                    ThrownCard(direction: .right, distance: window.size.width) {
                        wizard.clearThrownPage(thrown)
                    } content: {
                        WizardCard(page: thrown, deckTitles: [], actions: nil)
                    }
                    .id(thrown.id)
                    .transition(.identity)
                    .frame(width: size.width, height: size.height)
                }

                WizardDock(wizard: wizard, flip: flip, advance: advance, finish: finish)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, Spacing.lg)
            }
        }
        .accessibilityAddTraits(.isModal)
        .onExitCommand(perform: close)
    }

    private var actions: WizardCard.Actions {
        .init(close: close, submit: advance, chooseImport: wizard.chooseImport, chooseManual: wizard.chooseManual)
    }

    private func flip() {
        withAnimation(Motion.flip(reduced: reduceMotion)) { wizard.flip() }
    }

    private func advance() {
        if wizard.advance(savingTo: store) { close() }
    }

    private func finish() {
        wizard.finish(savingTo: store)
        close()
    }
}

/// The glass controls under the card. ⌘↩ always does the main action.
private struct WizardDock: View {
    let wizard: DeckWizard
    let flip: () -> Void
    let advance: () -> Void
    let finish: () -> Void

    var body: some View {
        let page = wizard.page
        HStack(spacing: 2) {
            if !page.isFlipped {
                flipButton("Flip card", style: .labelLarge)
            } else {
                switch page.step {
                case .deckTitle, .chooseDeck, .importCards:
                    flipButton("Front", hasShortcut: false)
                    DockDivider()
                    Button(action: advance) { DockLabel(title: "Continue", shortcut: "⌘↩", style: .labelLarge) }
                        .keyboardShortcut(.return, modifiers: .command)
                case .method:
                    flipButton("Front")
                case .cardEditor:
                    flipButton("Front")
                    DockDivider()
                    Button(action: wizard.addAnotherCard) { DockLabel(title: "Add new card", symbol: "plus", shortcut: "⌃1") }
                        .keyboardShortcut("1", modifiers: .control)
                        .disabled(page.draft == nil)
                    DockDivider()
                    Button(action: finish) { DockLabel(title: "Finish deck", symbol: "checkmark", shortcut: "⌃2") }
                        .keyboardShortcut("2", modifiers: .control)
                        .disabled(!wizard.canFinish)
                }
            }
        }
        .foregroundStyle(Color.ink)
        .buttonStyle(DockButtonStyle())
        .padding(6)
        .glassEffect(.regular, in: .capsule)
        .animation(Motion.settle(0.32), value: page.isFlipped)
        .animation(Motion.settle(0.32), value: page.id)
    }

    @ViewBuilder private func flipButton(_ title: String, hasShortcut: Bool = true, style: TextStyle = .label) -> some View {
        let button = Button(action: flip) {
            DockLabel(title: title, symbol: "arrow.trianglehead.left.and.right.righttriangle.left.righttriangle.right", shortcut: hasShortcut ? "⌘↩" : nil, style: style)
        }
        if hasShortcut { button.keyboardShortcut(.return, modifiers: .command) } else { button }
    }
}

private struct DockLabel: View {
    let title: String
    var symbol: String?
    var shortcut: String?
    var style: TextStyle = .label

    var body: some View {
        HStack(spacing: Spacing.sm) {
            if let symbol { Image(systemName: symbol).font(.system(size: 12, weight: .medium)) }
            Text(title).textStyle(style)
            if let shortcut { Text(shortcut).textStyle(.mono.face(.system)).foregroundStyle(Color.inkMuted) }
        }
        .foregroundStyle(Color.ink)
    }
}
