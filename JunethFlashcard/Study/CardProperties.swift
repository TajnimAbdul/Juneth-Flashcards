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
                        prerequisites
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

    private var prerequisites: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack {
                Text("Prerequisites").textStyle(.title).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                RedoPrerequisitesButton(id: id)
            }
            .frame(height: 26)
            PrerequisiteList(id: id)
        }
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
}
