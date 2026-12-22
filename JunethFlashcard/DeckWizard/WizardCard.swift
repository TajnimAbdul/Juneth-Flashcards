import SwiftUI

/// One page of the wizard: a prompt on the front, somewhere to answer it on the back.
struct WizardCard: View {
    struct Actions {
        let close: () -> Void
        let submit: () -> Void
        let chooseImport: () -> Void
        let chooseManual: () -> Void
    }

    @Bindable var page: DeckWizard.Page
    let deckTitles: [String]
    /// `nil` while the card is being thrown away.
    let actions: Actions?

    private enum Field { case question, answer, text }
    @FocusState private var focus: Field?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        FlipCard(isFlipped: page.isFlipped) {
            face(badge: badge, caption: frontCaption, count: page.step == .cardEditor ? page.savedCount : nil) { front }
        } back: {
            face(badge: badge, caption: backCaption, count: nil) { back }
        }
        .task(id: page.isFlipped) {
            guard actions != nil else { return }
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled else { return }
            focus = switch page.step {
            case .cardEditor: page.isFlipped ? .answer : .question
            case .method: nil
            case .deckTitle, .chooseDeck, .importCards: page.isFlipped ? .text : nil
            }
        }
    }

    private func face(badge: String, caption: String, count: Int?, @ViewBuilder content: () -> some View) -> some View {
        VStack(spacing: Spacing.lg) {
            HStack(spacing: Spacing.sm) {
                DeckBadge(title: badge, palette: CardPalette(CardStyle(), colorScheme), style: .labelLarge)
                Text(caption).textStyle(.monoLarge).foregroundStyle(Color.inkMuted)
                Spacer()
                if let count {
                    Text("\(counted(count, "card")) added").textStyle(.monoLarge).foregroundStyle(Color.inkMuted)
                }
                Button { actions?.close() } label: {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.inkMuted)
                }
                .buttonStyle(QuietCircleButtonStyle(diameter: 36, fill: .surfaceLow))
                .accessibilityLabel("Close")
            }
            content().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(Spacing.card)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.surfaceCard, in: .rect(cornerRadius: Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Color.hairline))
        .floatingShadow(dark: colorScheme == .dark)
    }

    // MARK: Front

    @ViewBuilder private var front: some View {
        if page.step == .cardEditor {
            TextField("Question", text: $page.question, prompt: Text("Write your question..."), axis: .vertical)
                .textFieldStyle(.plain)
                .textStyle(.display)
                .foregroundStyle(Color.ink)
                .labelsHidden()
                .focused($focus, equals: .question)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(.rect)
                .onTapGesture { focus = .question }
        } else {
            VStack(spacing: Spacing.md) {
                Text(prompt.title).textStyle(.display).foregroundStyle(Color.ink)
                Text(prompt.caption).textStyle(.body).foregroundStyle(Color.inkMuted)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 672)
            .padding(.horizontal, Spacing.lg)
        }
    }

    private var prompt: (title: String, caption: String) {
        switch page.step {
        case .deckTitle: ("What should the title of the deck be?", "Flip the card to name your new deck.")
        case .method: ("How would you want to add your cards?", "Flip the card to choose Import or Manually add.")
        case .importCards: ("Which cards would you like to import?", "Flip the card to paste them in.")
        case .chooseDeck: ("What deck would you like to add to?", "Flip the card to pick or type the deck.")
        case .cardEditor: ("", "")
        }
    }

    private var badge: String {
        switch page.step {
        case .deckTitle: "New deck"
        case .chooseDeck: "Add card"
        case .method, .importCards, .cardEditor: page.deckTitle
        }
    }

    private var frontCaption: String {
        switch page.step {
        case .deckTitle, .chooseDeck: "Step 1"
        case .method, .importCards: "Step 2"
        case .cardEditor: "Question · Card \(page.savedCount + 1)"
        }
    }

    private var backCaption: String {
        switch page.step {
        case .deckTitle: "Deck title"
        case .chooseDeck: "Choose deck"
        case .method: "Add cards"
        case .importCards: "Import cards"
        case .cardEditor: "Answer · Card \(page.savedCount + 1)"
        }
    }

    // MARK: Back

    @ViewBuilder private var back: some View {
        switch page.step {
        case .deckTitle:
            singleField("Deck title", prompt: "e.g., Operating Systems").frame(maxWidth: 576)
        case .chooseDeck:
            VStack(alignment: .leading, spacing: Spacing.md) {
                singleField("Deck name", prompt: "Type or pick a deck...")
                deckChips
            }
            .frame(maxWidth: 576)
        case .method:
            HStack(spacing: 20) {
                method("Import", "Paste notes or CSV/TSV lines to generate cards", symbol: "square.and.arrow.down", key: "1") {
                    actions?.chooseImport()
                }
                method("Manually add", "Write each question and answer flashcard by hand", symbol: "square.and.pencil", key: "2") {
                    actions?.chooseManual()
                }
            }
            .frame(maxWidth: 672)
        case .importCards:
            VStack(alignment: .leading, spacing: Spacing.sm) {
                Text("Paste cards (one per line, Question :: Answer)").textStyle(.label).foregroundStyle(Color.inkMuted)
                editor(
                    text: $page.text,
                    prompt: "What is virtual memory? :: An abstraction of physical RAM\nWhat is a page fault? :: An interrupt when a page is not in RAM",
                    style: .body,
                    field: .text
                )
                .padding(.horizontal, 15)
                .padding(.vertical, Spacing.md)
                .modifier(FieldBackground(isFocused: focus == .text))
                errorText
            }
            .padding(.horizontal, Spacing.lg)
        case .cardEditor:
            editor(text: $page.answer, prompt: "Write the answer for this flashcard...", style: .editor, field: .answer)
                .padding(.leading, -5)
        }
    }

    private func singleField(_ label: String, prompt: String) -> some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Text(label).textStyle(.label).foregroundStyle(Color.inkMuted)
            TextField(label, text: $page.text, prompt: Text(prompt))
                .textFieldStyle(.plain)
                .textStyle(.deckTitle)
                .foregroundStyle(Color.ink)
                .labelsHidden()
                .focused($focus, equals: .text)
                .onSubmit { actions?.submit() }
                .padding(.horizontal, 20)
                .padding(.vertical, Spacing.md)
                .modifier(FieldBackground(isFocused: focus == .text))
            errorText
        }
    }

    @ViewBuilder private var errorText: some View {
        if let error = page.error {
            Text(error).textStyle(.bodySmall).foregroundStyle(Color.inkMuted)
        }
    }

    private var deckChips: some View {
        FlowLayout(spacing: Spacing.sm) {
            ForEach(Array(deckTitles.enumerated()), id: \.offset) { index, title in
                let chip = Button { page.text = title } label: {
                    HStack(spacing: Spacing.sm) {
                        Text(title).textStyle(.labelSmall).foregroundStyle(Color.ink)
                        if index < 9 { Text("⌃\(index + 1)").textStyle(.mono.face(.system)).foregroundStyle(Color.inkMuted) }
                    }
                    .lineLimit(1)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Color.surfaceLow, in: .capsule)
                    .overlay(Capsule().strokeBorder(Color.hairline.opacity(0.7)))
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                if index < 9, page.isFlipped {
                    chip.keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .control)
                } else {
                    chip
                }
            }
        }
    }

    private func method(_ title: String, _ caption: String, symbol: String, key: Character, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HoverReader { isHovered in
                VStack(alignment: .leading, spacing: Spacing.sm) {
                    HStack {
                        Image(systemName: symbol)
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(Color.ink)
                            .frame(width: 40, height: 40)
                            .background(Color.ink.opacity(0.1), in: .circle)
                        Spacer()
                        Text("⌃\(String(key))").textStyle(.mono.face(.system)).foregroundStyle(Color.inkMuted)
                    }
                    Spacer(minLength: 0)
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        Text(title).textStyle(.deckTitle).foregroundStyle(Color.ink)
                        Text(caption).textStyle(.bodySmall).foregroundStyle(Color.inkMuted)
                    }
                    .multilineTextAlignment(.leading)
                }
                .padding(Spacing.lg)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 176)
                .background(isHovered ? Color.surfaceMid : .surfaceLow, in: .rect(cornerRadius: Radius.card))
                .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(isHovered ? Color.outline : .hairline.opacity(0.7)))
                .contentShape(.rect(cornerRadius: Radius.card))
            }
        }
        .buttonStyle(.plain)
        .keyboardShortcut(KeyEquivalent(key), modifiers: .control)
        .disabled(!page.isFlipped)
    }

    private func editor(text: Binding<String>, prompt: String, style: TextStyle, field: Field) -> some View {
        TextEditor(text: text)
            .textStyle(style)
            .foregroundStyle(Color.ink)
            .scrollContentBackground(.hidden)
            .scrollIndicators(.never)
            .focused($focus, equals: field)
            .overlay(alignment: .topLeading) {
                if text.wrappedValue.isEmpty {
                    Text(prompt)
                        .textStyle(style)
                        .foregroundStyle(Color.inkMuted.opacity(0.55))
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
    }
}

private struct FieldBackground: ViewModifier {
    let isFocused: Bool

    func body(content: Content) -> some View {
        content
            .background(Color.surfaceLow, in: .rect(cornerRadius: Radius.tile))
            .overlay(RoundedRectangle(cornerRadius: Radius.tile).strokeBorder(isFocused ? Color.ink : .hairline.opacity(0.8)))
    }
}

/// Lays views out in rows, wrapping when a row is full.
private struct FlowLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, origin) in zip(subviews, arrange(subviews, width: bounds.width).origins) {
            subview.place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), proposal: .unspecified)
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (origins: [CGPoint], size: CGSize) {
        var origins: [CGPoint] = []
        var cursor = CGPoint.zero
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if cursor.x > 0, cursor.x + size.width > width {
                cursor = CGPoint(x: 0, y: cursor.y + rowHeight + spacing)
                rowHeight = 0
            }
            origins.append(cursor)
            cursor.x += size.width + spacing
            widest = max(widest, cursor.x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return (origins, CGSize(width: widest, height: cursor.y + rowHeight))
    }
}
