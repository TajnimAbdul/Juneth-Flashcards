import SwiftUI

/// A sheet about one card: how well it's known, and what the learner should know before it. They can correct that.
struct CardProperties: View {
    let id: Card.ID

    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var newName = ""

    private static let size = CGSize(width: 480, height: 580)

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                if let card = store.card(id), let deck = store.deck(containing: id) {
                    VStack(alignment: .leading, spacing: Spacing.lg) {
                        CardTitle(card: card, style: .titleLarge).foregroundStyle(Color.ink).lineLimit(3)
                        facts(card, deck)
                        prerequisites(card)
                    }
                    .padding(.horizontal, Spacing.lg)
                    .padding(.vertical, Spacing.sm)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .topBar { header }
            addField
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Color.surfaceCard)
        .presentationBackground(Color.surfaceCard)
        // The tutor can delete it in the meantime.
        .onChange(of: store.card(id) == nil) { _, isGone in if isGone { dismiss() } }
    }

    private var header: some View {
        HStack {
            Text("Properties").textStyle(.titleLarge).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
            Spacer()
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.ink)
            }
            .buttonStyle(QuietCircleButtonStyle(diameter: 32, fill: .ink.opacity(0.10)))
            .keyboardShortcut(.cancelAction)
            .help("Close")
            .accessibilityLabel("Close")
        }
        .padding(.leading, Spacing.lg)
        .padding(.trailing, Spacing.md)
    }

    // MARK: Facts

    private func facts(_ card: Card, _ deck: Deck) -> some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: Spacing.lg, verticalSpacing: 6) {
            fact("Deck", deck.title)
            fact("Mastery", card.isNew ? "New" : card.mastery.progress.percentText)
            if let last = card.reviews.last { fact("Last rating", "\(last.rating.label), \(last.date.formatted(.dateTime.day().month().year()))") }
            fact("Times rated", "\(card.reviews.count)")
            fact("Due", due(card))
            if let made = card.createdOn { fact("Added", made.formatted(.dateTime.day().month().year())) }
        }
    }

    private func fact(_ name: String, _ value: String) -> some View {
        GridRow {
            Text(name).textStyle(.bodySmall).foregroundStyle(Color.inkMuted)
            Text(value).textStyle(.labelLarge).foregroundStyle(Color.ink)
        }
        .accessibilityElement(children: .combine)
    }

    private func due(_ card: Card) -> String {
        guard let days = store.daysUntilDue(card.id) else { return "" }
        return days <= 0 ? "Today" : days == 1 ? "Tomorrow" : "In \(counted(days, "day"))"
    }

    // MARK: Prerequisites

    private func prerequisites(_ card: Card) -> some View {
        let list = card.prerequisites ?? [], bank = store.memoryBank
        return VStack(alignment: .leading, spacing: Spacing.xs) {
            Text("Prerequisites").textStyle(.title).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
            if list.isEmpty {
                Text(card.prerequisites == nil
                    ? "The tutor works these out the first time you ask about this card. You can add them too."
                    : "This card needs nothing before it.")
                    .textStyle(.bodySmall)
                    .foregroundStyle(Color.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(list, id: \.self) { item in
                if let standing = bank.standing(of: item), let name = name(of: item) { row(item, name, standing) }
            }
        }
    }

    private func name(of item: Prerequisite) -> String? {
        guard item.kind == .topic else { return store.card(item.id)?.title }
        guard let name = store.topic(item.id)?.name else { return nil }
        // "n in a graph" has to stay a small n.
        return name.dropFirst().first?.isLetter == true ? name.prefix(1).uppercased() + name.dropFirst() : name
    }

    private func row(_ item: Prerequisite, _ name: String, _ standing: Standing) -> some View {
        HStack(spacing: Spacing.sm) {
            Image(systemName: standing.isKnown ? "checkmark.circle.fill" : "circle.dashed")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(standing.isKnown ? Color.good : .inkMuted)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(name).textStyle(.labelLarge).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true)
                Text(standing.text).textStyle(.bodySmall).foregroundStyle(Color.inkMuted).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            Menu {
                // How well a card is known goes by its ratings.
                if item.kind == .topic, store.topic(item.id)?.cardID.flatMap({ store.card($0) }) == nil {
                    Button("I know this", systemImage: "checkmark") { store.setKnown(true, topic: item.id) }
                    Button("I don't know this", systemImage: "questionmark") { store.setKnown(false, topic: item.id) }
                    Divider()
                }
                Button("Remove", systemImage: "minus.circle") { remove(item) }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.ink).frame(width: 28, height: 28).lightsUp(in: .circle)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Change “\(name)”")
        }
        .padding(.vertical, 6)
    }

    private var addField: some View {
        HStack(spacing: Spacing.sm) {
            TextField("Add a prerequisite", text: $newName, prompt: Text("Add something to know first, like “what big O means”").foregroundStyle(Color.inkMuted))
                .textFieldStyle(.plain)
                .labelsHidden()
                .font(Font(TextStyle.body.nsFont))
                .foregroundStyle(Color.ink)
                .accessibilityLabel("Add a prerequisite")
                .onSubmit(add)
            Button(action: add) { Text("Add").quietCapsule() }
                .buttonStyle(.plain)
                .disabled(TutorPrompt.isBlank(newName))
        }
        .padding(.horizontal, Spacing.lg)
        .padding(.vertical, Spacing.md)
        .overlay(alignment: .top) { Rectangle().fill(Color.hairline).frame(height: 1) }
    }

    private func add() {
        guard !TutorPrompt.isBlank(newName), let card = store.card(id) else { return }
        store.setPrerequisites((card.prerequisites ?? []) + [.topic(store.topic(named: newName).id)], of: id)
        newName = ""
    }

    private func remove(_ item: Prerequisite) {
        guard let card = store.card(id) else { return }
        store.setPrerequisites((card.prerequisites ?? []).filter { $0 != item }, of: id)
    }
}
