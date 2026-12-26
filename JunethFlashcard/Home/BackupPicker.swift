import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// A sheet for going back to how the library was on an earlier day, or on another Mac, and for choosing a folder to copy
/// backups to.
struct BackupPicker: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    /// `nil` until they've been read.
    @State private var backups: [BackupSummary]?
    /// From other Macs, out of the learner's folder. `nil` while they're being looked for.
    @State private var others: [BackupSummary]?
    @State private var unreadable = 0
    @State private var selection: BackupSummary?
    @State private var isRestoring = false
    @State private var didFail = false
    @State private var isChoosingFolder = false
    @State private var didFailToChoose = false
    /// Goes up when another folder is chosen, so it's looked through.
    @State private var folderCount = 0

    private static let size = CGSize(width: 480, height: 600)

    private var folder: BackupFolder { store.backupFolder }

    private var all: [BackupSummary] { ((backups ?? []) + (others ?? [])).sorted { $0.backup.date > $1.backup.date } }

    var body: some View {
        VStack(spacing: 0) {
            header
            list
            folderRow
            footer
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Color.surfaceCard)
        .presentationBackground(Color.surfaceCard)
        .disabled(isRestoring)
        .task { backups = await store.backupSummaries() }
        .task(id: folderCount) {
            others = nil
            let found = await store.backupsFromOtherMacs()
            guard !Task.isCancelled else { return }
            (others, unreadable) = (found.backups, found.unreadable)
        }
        .fileImporter(isPresented: $isChoosingFolder, allowedContentTypes: [.folder]) { result in
            guard case .success(let url) = result else { return }
            do {
                try store.chooseBackupFolder(url)
                folderCount += 1
            } catch {
                didFailToChoose = true
            }
        }
        .fileDialogMessage("Choose a folder in iCloud Drive to copy your backups to, or the one another Mac copies to.")
        .fileDialogConfirmationLabel("Choose")
        .alert("This backup couldn't be restored", isPresented: $didFail) {
            Button("OK") {}
        } message: {
            Text("Your library is still as it was. If the backup is in iCloud, check your internet connection and try again.")
        }
        .alert("This folder can't be used", isPresented: $didFailToChoose) {
            Button("OK") {}
        } message: {
            Text("Choose another one, such as a folder in iCloud Drive.")
        }
    }

    private var header: some View {
        HStack(spacing: Spacing.md) {
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.ink)
            }
            .buttonStyle(QuietCircleButtonStyle(diameter: 32, fill: .ink.opacity(0.10)))
            .keyboardShortcut(.cancelAction)
            .help("Close")
            .accessibilityLabel("Close")

            Text("Restore from backup")
                .textStyle(.titleLarge)
                .foregroundStyle(Color.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer()
        }
        .padding(Spacing.md)
    }

    private var list: some View {
        ScrollView {
            VStack(spacing: Spacing.xs) {
                ForEach(all) { summary in
                    let isSelected = selection == summary
                    Button { selection = summary } label: {
                        BackupRow(summary: summary, isSelected: isSelected)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
                if folder.isChosen, others == nil {
                    ProgressView().controlSize(.small).padding(Spacing.sm)
                } else if unreadable > 0 {
                    Text("\(counted(unreadable, "backup")) from another Mac couldn't be read. If they're in iCloud, check your internet connection and open this again.")
                        .textStyle(.bodySmall)
                        .foregroundStyle(Color.inkMuted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(Spacing.md)
                }
            }
            .padding(.horizontal, Spacing.md)
            .padding(.bottom, Spacing.sm)
        }
        .frame(maxHeight: .infinity)
        .overlay {
            if backups != nil, all.isEmpty, unreadable == 0, others != nil {
                VStack(spacing: Spacing.xs) {
                    Text("No backups yet").textStyle(.titleLarge).foregroundStyle(Color.ink)
                    Text("One is made each day you open the app. On a new Mac, choose the folder that your old one copied them to.")
                        .textStyle(.body)
                        .foregroundStyle(Color.inkMuted)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, Spacing.xl)
                }
            }
        }
    }

    /// Where backups are copied to, and whether that's working.
    private var folderRow: some View {
        HStack(spacing: Spacing.md) {
            Image(systemName: folder.hasProblem ? "exclamationmark.triangle.fill" : folder.isChosen ? "folder" : "icloud")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(folder.hasProblem ? Color.hard : .ink)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(folder.name.map { "\(folder.hasProblem ? "Can't copy" : "Copied") to “\($0)”" } ?? "Keep a copy in iCloud Drive")
                    .textStyle(.labelLarge)
                    .foregroundStyle(Color.ink)
                    .lineLimit(1)
                Text(folderStatus)
                    .textStyle(.bodySmall)
                    .foregroundStyle(Color.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button { isChoosingFolder = true } label: { smallLabel(folder.isChosen ? "Change…" : "Choose folder…") }
                .buttonStyle(.plain)
                .help("Choose a folder to copy backups to")
            if folder.isChosen {
                Button {
                    folder.forget()
                    folderCount += 1
                    if selection?.mac != nil { selection = nil }
                } label: { smallLabel("Stop") }
                .buttonStyle(.plain)
                .help("Stop copying backups there. The ones already in the folder stay.")
                .accessibilityLabel("Stop copying backups")
            }
        }
        .padding(Spacing.md)
        .overlay(alignment: .top) { Rectangle().fill(Color.hairline).frame(height: 1) }
    }

    private var folderStatus: String {
        guard folder.isChosen else { return "So your cards are safe if this Mac is lost, and can move to a new one." }
        if folder.hasProblem { return "The last copy didn't work. Check that the folder is still there, or choose it again." }
        guard let date = folder.copiedOn else { return "Once a day, and when you quit the app." }
        return "Last copied \(BackupRow.relative(date)). Also when you quit."
    }

    private func smallLabel(_ text: String) -> some View {
        Text(text)
            .textStyle(.label)
            .foregroundStyle(Color.ink)
            .fixedSize()
            .padding(.horizontal, 12)
            .frame(height: 28)
            .lightsUp(in: .capsule)
            .background(Color.ink.opacity(0.08), in: .capsule)
    }

    private var footer: some View {
        HStack(spacing: Spacing.md) {
            Text("Every deck, rating and due date goes back to how it was. How things are now is backed up first.")
                .textStyle(.bodySmall)
                .foregroundStyle(Color.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(action: restore) {
                Text(isRestoring ? "Restoring…" : "Restore")
                    .textStyle(.label)
                    .foregroundStyle(Color.onInk)
                    .padding(.horizontal, Spacing.lg)
                    .frame(height: 36)
                    .lightsUp(in: .capsule, .onInk.opacity(0.16))
                    .background(Color.ink, in: .capsule)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.defaultAction)
            // The plain style dims it by itself.
            .disabled(selection == nil)
        }
        .padding(Spacing.md)
        .overlay(alignment: .top) { Rectangle().fill(Color.hairline).frame(height: 1) }
    }

    private func restore() {
        guard let selection else { return }
        isRestoring = true
        Task {
            do {
                try await store.restore(selection)
                dismiss()
            } catch {
                didFail = true
            }
            isRestoring = false
        }
    }
}

private struct BackupRow: View {
    let summary: BackupSummary
    let isSelected: Bool

    /// "Today at 08:15".
    private static let nearby = {
        let format = DateFormatter()
        format.dateStyle = .long
        format.timeStyle = .short
        format.doesRelativeDateFormatting = true
        return format
    }()

    /// The year is only there when it isn't this one.
    static func text(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) || calendar.isDateInYesterday(date) || !calendar.isDate(date, equalTo: .now, toGranularity: .year) {
            return nearby.string(from: date)
        }
        return date.formatted(.dateTime.day().month(.wide).hour().minute())
    }

    /// For the middle of a sentence.
    static func relative(_ date: Date) -> String {
        let text = text(date)
        return text.prefix(1).lowercased() + text.dropFirst()
    }

    /// The Mac it's from, or for one made before restoring, the date of the backup that was restored.
    private var note: String? {
        if let mac = summary.mac { return mac }
        guard summary.backup.isBeforeRestoring else { return nil }
        return summary.backup.restored.map(Self.text) ?? "Before restoring"
    }

    private var help: String {
        guard summary.mac == nil, summary.backup.isBeforeRestoring else { return "" }
        guard let restored = summary.backup.restored else { return "How things were just before you restored a backup" }
        return "How things were just before you restored the backup from \(Self.relative(restored))"
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.field)
        HStack(spacing: Spacing.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Self.text(summary.backup.date)).textStyle(.labelLarge).foregroundStyle(Color.ink)
                Text("\(counted(summary.deckCount, "deck")), \(counted(summary.cardCount, "card"))")
                    .textStyle(.bodySmall)
                    .foregroundStyle(Color.inkMuted)
            }
            Spacer(minLength: 0)
            if let note {
                Text(note).textStyle(.labelSmall).foregroundStyle(Color.inkMuted).lineLimit(1)
            }
        }
        .padding(.horizontal, Spacing.md)
        .padding(.vertical, 10)
        .lightsUp(in: shape)
        .background(Color.ink.opacity(isSelected ? 0.10 : 0), in: shape)
        .overlay(shape.strokeBorder(Color.ink.opacity(isSelected ? 0.30 : 0)))
        .help(help)
        .accessibilityElement(children: .combine)
        .accessibilityHint(help)
    }
}
