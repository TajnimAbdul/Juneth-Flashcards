import SwiftUI

/// What the learner should know before a card: other cards, then what's in their memory bank, then what isn't. The first
/// time it's shown for a card, the AI starts working that out.
struct PrerequisiteList: View {
    struct Look {
        var text = Color.ink
        var muted = Color.inkMuted
        var known = Color.good
        var hoverLight = Color.hoverLight
        var field = Color.ink.opacity(0.07)
    }

    let id: Card.ID
    var look = Look()

    @Environment(LibraryStore.self) private var store
    @Environment(\.tutor) private var tutor
    @Environment(\.showTutorSettings) private var showSettings

    private var finder: PrerequisiteFinder? { tutor?.prerequisites }

    var body: some View {
        let card = store.card(id), state = finder?.states[id]
        VStack(alignment: .leading, spacing: Spacing.md) {
            if let list = card?.prerequisites {
                sections(list)
                if list.isEmpty, state != .working { note("This card needs nothing before it.") }
            }
            switch state {
            case .working: working
            case .failed(let message):
                note(message)
                button("Try again") { finder?.start(id) }
            case nil:
                if let card, card.prerequisites == nil {
                    if card.isBlank {
                        note("Write the card first. Then the tutor can work out what to know before it.")
                    } else if store.cardBeingWritten == id {
                        note("Once you've finished writing, the tutor works out what to know before this card.")
                    } else if finder?.canWork != true {
                        note("The tutor works these out, and needs your Gemini API key for that.")
                        button("Add your key", action: showSettings)
                    } else {
                        // It's about to start.
                        working
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(Motion.queue, value: card?.prerequisites)
        .animation(Motion.queue, value: state)
        // Also once a key has been added.
        .task(id: finder?.isNeeded(id)) { if finder?.isNeeded(id) == true { finder?.start(id) } }
    }

    private var working: some View {
        HStack(spacing: Spacing.sm) {
            ProgressView().controlSize(.small).frame(width: 20)
            Text("Working out what to know first…").textStyle(.bodySmall).foregroundStyle(look.muted)
        }
        .accessibilityElement(children: .combine)
    }

    private func note(_ text: String) -> some View {
        Text(text).textStyle(.bodySmall).foregroundStyle(look.muted).fixedSize(horizontal: false, vertical: true)
    }

    private func button(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).textStyle(.label).foregroundStyle(look.text).padding(.horizontal, 12).frame(height: 28)
                .lightsUp(in: .capsule, look.hoverLight)
                .background(look.field, in: .capsule)
                .overlay(Capsule().strokeBorder(look.muted.opacity(0.4), lineWidth: 0.5))
        }
        .buttonStyle(.plain)
    }

    // MARK: The list

    private func sections(_ list: [Prerequisite]) -> some View {
        let bank = store.memoryBank, places = Dictionary(grouping: list) { bank.place(of: $0) }
        return ForEach(Prerequisite.Place.allCases, id: \.self) { place in
            if let items = places[place] {
                VStack(alignment: .leading, spacing: 0) {
                    Text(place.title).textStyle(.label).foregroundStyle(look.muted).accessibilityAddTraits(.isHeader).padding(.bottom, 2)
                    ForEach(items, id: \.self) { item in
                        if let standing = bank.standing(of: item), let name = name(of: item) { row(item, name, standing) }
                    }
                }
            }
        }
    }

    /// A topic that a card was made for goes by that card's title.
    private func name(of item: Prerequisite) -> String? {
        guard item.kind == .topic else { return store.card(item.id)?.title }
        guard let topic = store.topic(item.id) else { return nil }
        if let card = topic.cardID.flatMap(store.card) { return card.title }
        // "n in a graph" has to stay a small n.
        return topic.name.dropFirst().first?.isLetter == true ? topic.name.prefix(1).uppercased() + topic.name.dropFirst() : topic.name
    }

    private func row(_ item: Prerequisite, _ name: String, _ standing: Standing) -> some View {
        HStack(spacing: Spacing.sm) {
            Image(systemName: standing.isKnown ? "checkmark.circle.fill" : "circle.dashed")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(standing.isKnown ? look.known : look.muted)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(name).textStyle(.labelLarge).foregroundStyle(look.text).fixedSize(horizontal: false, vertical: true)
                Text(standing.text).textStyle(.bodySmall).foregroundStyle(look.muted).fixedSize(horizontal: false, vertical: true)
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
                Image(systemName: "ellipsis").font(.system(size: 13, weight: .semibold)).foregroundStyle(look.text).frame(width: 28, height: 28).lightsUp(in: .circle, look.hoverLight)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Change “\(name)”")
        }
        .padding(.vertical, 6)
    }

    private func remove(_ item: Prerequisite) {
        guard let card = store.card(id) else { return }
        store.setPrerequisites((card.prerequisites ?? []).filter { $0 != item }, of: id)
    }
}

private extension Prerequisite.Place {
    var title: String {
        switch self {
        case .card: "Flashcards"
        case .inBank: "In your memory bank"
        case .notInBank: "Not in your memory bank"
        }
    }
}

extension PrerequisiteList.Look {
    /// In a deck's own colours.
    init(_ palette: StudyPalette) {
        self.init(
            text: palette.text, muted: palette.muted, known: palette.sheetScheme == .dark ? RGB(0x5BD08A).color() : .good,
            hoverLight: palette.hoverLight, field: palette.fontButton(isActive: true)
        )
    }
}

/// Works the list out again, as after the card has been rewritten.
struct RedoPrerequisitesButton: View {
    let id: Card.ID
    var look = PrerequisiteList.Look()

    @Environment(LibraryStore.self) private var store
    @Environment(\.tutor) private var tutor

    var body: some View {
        if let finder = tutor?.prerequisites, finder.canWork, finder.states[id] == nil, store.card(id)?.prerequisites != nil {
            Button { finder.start(id) } label: {
                Image(systemName: "arrow.clockwise").font(.system(size: 12, weight: .semibold)).foregroundStyle(look.text)
                    .frame(width: 26, height: 26).lightsUp(in: .circle, look.hoverLight)
            }
            .buttonStyle(.plain)
            .help("Work these out again")
            .accessibilityLabel("Work these out again")
        }
    }
}
