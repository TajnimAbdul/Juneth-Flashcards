import SwiftUI

/// One section of the settings, as a card in the look of the deck. It scrolls if it's too tall for the stage.
struct SettingsCard: View {
    let section: SettingsSection
    let deck: Deck
    let key: TutorKey
    let isStudying: Bool
    /// Whether the learner is writing on it.
    let isEditing: Bool
    /// The most height it can take up.
    var room = CGFloat.infinity
    /// How far down it was, for the copy that's thrown.
    var start: CGFloat = 0
    var scrolled: (CGFloat) -> Void = { _ in }
    /// Goes back to the screen the settings are over, to see what a setting did there.
    var close: () -> Void = {}

    @Environment(\.colorScheme) private var colorScheme
    @State private var scroll: ScrollPosition

    init(
        section: SettingsSection, deck: Deck, key: TutorKey, isStudying: Bool, isEditing: Bool = false, room: CGFloat = .infinity, start: CGFloat = 0,
        scrolled: @escaping (CGFloat) -> Void = { _ in }, close: @escaping () -> Void = {}
    ) {
        (self.section, self.deck, self.key, self.isStudying) = (section, deck, key, isStudying)
        self.isEditing = isEditing
        (self.room, self.start, self.scrolled, self.close) = (room, start, scrolled, close)
        _scroll = State(initialValue: ScrollPosition(y: start))
    }

    var body: some View {
        let palette = CardPalette(deck.style, colorScheme), face = deck.style.typeface ?? .cardDefault
        VStack(alignment: .leading, spacing: Spacing.lg) {
            HStack(spacing: Spacing.sm) {
                DeckBadge(title: deck.title, palette: palette, face: face)
                Text("\(section.rawValue + 1) of \(SettingsSection.allCases.count)").textStyle(.mono.face(face)).foregroundStyle(palette.muted)
            }
            CappedHeight(most: room - Self.header) {
                ScrollView {
                    VStack(alignment: .leading, spacing: Spacing.sm) {
                        Text(section.title)
                            .textStyle(PageStyle.style(.title, face))
                            .foregroundStyle(palette.ink)
                            .accessibilityAddTraits(.isHeader)
                        VStack(spacing: 0) { rows }
                            .environment(\.settingsLook, SettingsLook(palette, face, appScheme: colorScheme))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // It scrolls out at the card's own edge.
                    .padding(.bottom, Spacing.card)
                }
                .scrollPosition($scroll)
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.automatic)
                .onScrollGeometryChange(for: CGFloat.self, of: \.contentOffset.y) { scrolled($1) }
                .fadesWhereItGoesOn()
            }
            .id(section)
            .transition(.opacity)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding([.horizontal, .top], Spacing.card)
        // Its controls go by the card, which can be dark while the app is light.
        .environment(\.colorScheme, palette.isLightOnDark ? .dark : .light)
        .clipShape(.rect(cornerRadius: Radius.card))
        .background(palette.background, in: .rect(cornerRadius: Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(palette.border))
        .floatingShadow(dark: colorScheme == .dark)
        .contentShape(.rect(cornerRadius: Radius.card))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(section.title) settings")
    }

    /// What's above the part that scrolls.
    private static let header: CGFloat = Spacing.card + Spacing.lg + 22

    @ViewBuilder private var rows: some View {
        switch section {
        case .general: GeneralSettings()
        case .study: StudySettings(isStudying: isStudying, close: close)
        case .backups: BackupSettings(isStudying: isStudying)
        case .tutor: TutorSettings(key: key)
        case .prompt: PromptSettings(isEditing: isEditing)
        }
    }
}

/// As tall as what's in it would like to be, up to a point.
private struct CappedHeight: Layout {
    let most: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideal = subviews.first?.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) ?? .zero
        return CGSize(width: proposal.width ?? ideal.width, height: min(ideal.height, max(0, most)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}
