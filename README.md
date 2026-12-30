<div align="center">

<img src="JunethFlashcard/Assets.xcassets/AppIcon.appiconset/icon-256.png" width="128" alt="">

# Juneth Flashcard

**The MOST aesthetic flashcard app for macOS 26+**

[Download](https://github.com/TajnimAbdul/Juneth-Flashcards/releases/latest) · [Install](#install) · [AI tutor](#ai-tutor) · [Use it with Claude](#use-it-with-claude) · [Build it](#build-it)

<img src="docs/screenshots/deck.png" width="860" alt="A question about binary heaps on a navy card with cream text. About half of Hokusai's Great Wave has come through behind it.">

</div>

Each deck has a painting behind it, and you uncover it by learning. A new card starts on a blank canvas, and more of the painting comes through each time you remember it.

## What it does

- **Paintings as progress.** Pick any public-domain painting from the Art Institute of Chicago for a deck. The better you know a card, the more of it you see.
- **Reviews at the right time.** Cards come back when you're about to forget them, scheduled by [FSRS](https://github.com/open-spaced-repetition). Rate them Again, Hard, Good or Easy with J, K, L and ;.
- **Cards you write like a page.** Type `/` for headings, bullets, code, boxes and separators, or type Markdown. Paste in images and YouTube links.
- **Equations.** Type `$x^2$` in a line or `$$` for one of its own, in LaTeX. They're drawn as you type.
- **An AI tutor beside the card.** It gives hints, marks your proofs, makes cards, and remembers what you know. [More about it](#ai-tutor).
- **Made for the Mac.** Liquid Glass, light and dark mode, your own colours and typefaces for each deck, a focus mode, and VoiceOver.
- **Your cards stay yours.** Everything is saved on your Mac. Every card keeps its history, there's a backup every day you study, and you can keep copies in iCloud Drive.

<div align="center">
<img src="docs/screenshots/tutor.png" width="860" alt="A calculus card in pink and plum over Monet's Water Lilies, with the tutor's chat open beside it, giving hints on integrating ln x">
<br><br>
<img src="docs/screenshots/home.png" width="860" alt="The home screen, with today's cards and three decks">
</div>

## Install

You need macOS 26 or later, on Apple silicon or Intel.

1. Download the DMG from the [latest release](https://github.com/TajnimAbdul/Juneth-Flashcards/releases/latest) and open it.
2. Drag **Juneth Flashcard** into **Applications**, and open it from there.
3. macOS says it can't check the app, as it isn't signed with a paid Apple developer account. Close the message, go to **System Settings › Privacy & Security**, scroll down and click **Open Anyway**. You only do this once for each version.

The app runs in Apple's sandbox. It only goes online for paintings, for the picture, title and playback of YouTube videos on your cards, and for the tutor, if you turn it on.

If you have an older version, drag the new one over it. Your cards stay where they are.

## AI tutor

The tutor is a chat that opens beside the card you're on. It sees the card, and doesn't give the answer away before you've turned it over.

- **It teaches from what you know.** It keeps track of what you can answer and what you've struggled with, and tests what a card builds on before it explains it.
- **It works on your cards.** Ask it to make cards from a topic, your notes or a YouTube video. It asks before it deletes anything.
- **It reads your work.** Paste in a photo of a proof, and it goes through it line by line.

It's off until you give it a Gemini API key of your own, from [Google AI Studio](https://aistudio.google.com/apikey). You have to be 18 or over for one. Paste it in under **AI tutor** in the settings (⌘,). Google has a free tier, and charges for use beyond it, so each chat shows about what it costs at the paid prices, and you can set a limit for the month. The key is kept in your Mac's Keychain. Your messages, and the cards and notes the tutor needs for them, go to Google.

## Use it with Claude

Claude can read your decks, write cards for you and tell you how your studying is going. It can't rate cards or delete anything for good, and you can go back to an older version of any card it changes.

With [Claude Code](https://claude.com/claude-code), run this once:

```bash
claude mcp add --scope user juneth-flashcard -- "/Applications/Juneth Flashcard.app/Contents/MacOS/Juneth Flashcard" --mcp
```

Then ask for something like "make ten cards on binary search trees from my notes".

## Build it

You need Xcode 26 or later.

```bash
git clone https://github.com/TajnimAbdul/Juneth-Flashcards.git
cd Juneth-Flashcards
xcodebuild -project JunethFlashcard.xcodeproj -scheme JunethFlashcard -derivedDataPath build build
open "build/Build/Products/Debug/Juneth Flashcard.app"
```

This is a debug build, called "Juneth Dev", with a library of its own, so it can't touch the cards in the app you downloaded. `scripts/make-dmg.sh` builds the DMG of the real one.

## Licence

Juneth Flashcard is free software under the [GNU Affero General Public License v3.0](LICENSE). The libraries and fonts it includes have [licences of their own](JunethFlashcard/Licenses/Third-Party-Licenses.txt).

The paintings in the screenshots are in the public domain, from the Art Institute of Chicago: *Under the Wave off Kanagawa* by Katsushika Hokusai, *Water Lilies* by Claude Monet and *The Bedroom* by Vincent van Gogh.
