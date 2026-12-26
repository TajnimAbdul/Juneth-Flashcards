# Claude connector, version history and New tag spec

Three features, built together because they meet in one place: when Claude changes a card, the version history is what lets the change be taken back.

1. [Claude connector](#1-claude-connector): Claude can read and change the library through an MCP server.
2. [Version history](#2-version-history): every card keeps its past versions, which can be seen and restored.
3. [New tag](#3-new-tag): cards that have never been rated say so.

**Already there:** the connector, its private link to the app, and one tool, `list_decks` (`JunethFlashcard/Connector/`).

## Settled with the user

| Question | Answer |
|---|---|
| Where Claude is used from | Claude Code and Claude desktop chats, both on this Mac |
| If the app is closed | It opens in the background, without coming to the front |
| Cards Claude adds | Go straight into the deck |
| Clicking an old version | Previews it with the changes marked. Nothing changes until Restore |
| What history covers | The card's text and formatting, on both sides |
| How much is kept | The last 50 versions of each card |
| When the New tag goes | After the card's first rating |

## Please check these first

These are choices the user hasn't been asked about. Change any of them.

1. **Typing is saved after a 2-second pause**, as in Google Docs, and not only when editing finishes. A crash then loses a couple of seconds at most.
2. **Edits less than 10 minutes apart become one version.** Otherwise a few small fixes would use up the 50.
3. **A card with writing on it that's then cleared goes to Recently deleted.** Today it's deleted for good when the learner moves on, and its history would go with it.
4. **Delete card is shortened to "Delete"**, so that History fits beside it.
5. **Claude can't see or restore old versions.** Only the learner can, in the app.

## 1. Claude connector

### What Claude can do

| Tool | What it does |
|---|---|
| `list_decks` | Every deck and folder, with IDs, card counts and which folder a deck is in |
| `read_deck` | A deck's cards, both sides in full, in pages if there are many |
| `read_card` | One card in full, with its revision (see below) |
| `search_cards` | Cards containing some text, in every deck or in one |
| `study_progress` | Mastery, what's due, new cards held back, streak, study time, and the cards most often rated Again. For the library or one deck |
| `create_deck` | A named deck, in a folder if one is given |
| `create_folder` | A named folder |
| `add_cards` | One or more cards at the end of a deck |
| `edit_card` | Replaces the front, the back or both |
| `delete_card`, `delete_deck`, `delete_folder` | Moves it to Recently deleted. A folder takes its decks along, as in the app |

**What it can't do:** rate a card, change when one is due, delete anything for good, empty or restore from Recently deleted, or change the daily limit, a painting or a deck's style.

### How cards are written

- A side is a list of blocks, with the kinds and decorations in `Block`, and bold, italic and code inside a line. Reading a card gives the same format that writing one takes, so nothing is lost by reading and writing back.
- The usual rules hold: one title, always first, and never code or a separator.
- An unknown kind or style is refused with a message saying what's allowed.

### Edge cases

- **The card is being written on.** Claude's edit or delete is refused, with a message asking it to try again later. This includes a deck or folder that holds the card.
- **The card changed since Claude read it.** `edit_card` must send the revision it read. If that's out of date, the edit is refused and Claude is told to read the card again.
- **The card is on the stage, but not being written on.** An edit shows at once, on whichever side is up. If the card is deleted, the next one comes up, as with Delete in the app.
- **The deck being studied is deleted.** The app goes back to the home screen.
- **Cards are added to the deck being studied.** They join the end of the queue. A review under way doesn't change.
- **An old version is being previewed.** An edit is saved, and the preview stays up. The list shows the new version.
- **Many cards at once.** If one card in `add_cards` is wrong, none are added, and Claude is told which one and why. Up to 100 cards a call.
- **Empty cards.** A card with nothing on its front is refused. An empty back is allowed.
- **A name that's taken.** Two decks may share a name, so Claude is told that one exists. Tools always go by ID, never by name.
- **An ID that's gone.** An error says so, and whether it's in Recently deleted.
- **The daily limit.** It holds for cards Claude adds, so 100 of them don't all come up in one review.
- **Several Claude chats at once.** Calls are run one at a time.

### Safety

- The connector reaches the app over a socket in the app's own container, with a key made each time the app opens. It needs no network access, so don't add the incoming connections setting.
- `LibraryStore` stays the only thing that changes the library.
- Tests use a library in memory or in a temporary folder, never the real one.

## 2. Version history

### How it's stored

This works as Google Docs does: the history is a log of changes, and any version is rebuilt by replaying them.

- **Changes, not copies.** Each edit is worked out as small changes to blocks, matched by block ID: add, remove, move, change the kind or decoration, or replace a stretch of text.
- **The log is only ever added to.** Restoring an old version doesn't rewind it. It adds a new version with the old text, so a restore can be undone too.
- **Checkpoints.** A full copy of the card is kept at the oldest version and every 10 versions after it, so rebuilding is always quick.
- **Versions** are groups of changes. Each has an ID, start and end times, who made it (`you` or `claude`), and the version it was restored from, if any.
- **Revision.** A number that goes up with each change to a card. `edit_card` uses it.
- **Its own files.** One file per card, in a `history` folder beside `library.json`. The library file is written whole on every save, so history must not be in it.

### What makes a version

| What happens | Result |
|---|---|
| The learner writes, within 10 minutes of their last change | Joins the current version |
| The learner writes after a longer gap | A new version |
| Claude edits a card | Always a new version, even if it changes both sides |
| The learner writes after Claude | Always a new version |
| Restore | Always a new version, and the next edit starts another |
| Editing ends with nothing changed | Nothing |
| Rating, moving a card, or changing the deck's style | Nothing |

### Edge cases

- **Cards from before this feature.** Their text now becomes the first version when they're next changed. Earlier edits were never saved, so they can't be shown.
- **A new card.** Its history starts with the first thing written on it. Blank versions are never listed.
- **Over 50 versions.** The oldest is dropped, and the next one becomes a checkpoint. The current version always counts as one of the 50.
- **Deleting and restoring a card, deck or folder.** History stays while it's in Recently deleted and comes back with it. It goes when the item is deleted for good or its 30 days are up.
- **Studying.** Restoring changes only the text. Mastery, due date and the New tag stay as they are.
- **History that's missing, damaged or out of step with the card.** The card always wins. A checkpoint is made of its text now, and the history goes on from there. A damaged file is kept under another name, as with the library.
- **A crash between saving the card and its history.** The same: the next change notices the difference and records it.
- **Undo while writing** works as it does now, and is separate from history.
- **Saving during writing** must not move the cursor, trim the blank line being written, or end the editor's undo steps.

### The list

- **The button.** History sits to the left of Delete at the bottom of the Style panel. They share the row equally. It's disabled when Delete is.
- **Opening it.** The panel's content slides over to the list, inside the same sheet of glass, which keeps its size. The top has a back arrow and "History". The list scrolls.
- **If the card is being written on,** clicking History finishes the edit first, so the list is up to date.
- **Each row** has the time, "You" or "Claude", and which side changed: Question, Answer or Both sides. The newest says "Current". A restored one says "Restored from" and that version's time.
- **Grouped by day:** Today, Yesterday, then the date. Days start at 4 am, from `Calendar.studyDay(for:)`.
- **With only one version,** it's shown with "Changes to this card will show up here."

### The preview

- The version shows on the big card, in the deck's style. It opens on the side that changed, or stays on the current side if both did. The card can still be turned over.
- **Marks show what that version changed from the one before it.** Added text is underlined with a light wash, and removed text is struck through and faded. The oldest version has no marks.
- A block that only changed its kind or decoration gets the wash without the underline. A moved block isn't marked.
- **Restore** and **Cancel** take the place of the dock below the card, with Show answer beside them, as the panel can cover the card's corner in a small window. Restore is disabled for the current version. It puts back exactly that version, without the text shown struck through.
- Clicking another row switches to it.
- **While previewing,** the card can't be rated, written on, dragged or deleted.
- **It ends without changing anything** on Cancel, Escape, the back arrow, closing the panel, choosing another card, entering focus mode or leaving the study screen.
- Clicks on the card, Restore and Cancel count as inside the panel, so they don't close it.
- After Restore, the list stays open with the new version at the top.

## 3. New tag

- **What counts:** `Card.isNew`, which means never rated. Cards already in the library that were never rated have the tag too, and so do ones Claude adds.
- **On the big card:** in the top right corner of the question side, level with the deck's name. It never shows on the answer side, where "Back to question" is.
- **In the study queue:** in the top right corner of the card's row. A long title is cut short before it reaches the tag.
- **How it looks:** a small capsule saying "New", in colours from `StudyPalette` and `CardPalette`, so it can be read on any deck style.

### Edge cases

- **The first rating** removes it, whichever one it is. After Again the card comes back in the same session without the tag.
- **Undoing the first rating** brings it back.
- **While writing** it stays, but clicks go through it to the card.
- **While an old version is previewed** it's hidden.
- **The copies** of a row that's dragged, or that rises from the + button, have it too.
- **The Undo rating button** in a row doesn't meet it, as it's in the bottom corner.
- **VoiceOver** reads "New" with the card's title.

## Building it

In this order, with a commit after each:

1. The history's storage, and recording what the learner writes.
2. The connector's reading tools, then the ones that change things, with history recorded for Claude's edits.
3. The list and preview in the Style panel.
4. The New tag.
5. `CLAUDE.md`, brought up to date.

### Done when

- [x] Tests cover every connector tool, and each refusal listed above.
- [x] Tests cover replaying the log, 10-minute grouping, the 50-version limit, restoring, Recently deleted, damaged history and old cards.
- [x] Tests cover when the New tag shows, including after undoing a first rating.
- [x] The full test suite passes.
- [x] The list, preview and tag have been looked at in the running app, with a temporary library, in light and dark decks.
- [x] The real library hasn't been touched by any test.
- [x] Everything is committed to `MCP+history`. Nothing is pushed or merged.
