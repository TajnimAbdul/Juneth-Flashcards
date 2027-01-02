# AI tutor requirements

An AI agent inside the app, run by the Gemini API, or by Claude Code for a learner who has set that up (section 10). It can do what the Claude connector (MCP) does, sees the card being studied, makes cards from notes and videos, and teaches according to what the learner already knows.

Sections 1 to 7 are settled with the user. Section 8 is what the code and outside services mean for them, section 9 is what was decided while building it, and section 10 is Claude. All of it is built, and tested with stand-ins for Gemini and Craft. The user has tried it with a real Gemini key, and Claude has been tried with a real plan. A real Craft account hasn't been tried yet.

## 1. The chat

- A button at the bottom right opens a chat, in the middle of a review or in any other session.
- The learner can ask questions or give commands in it.
- The AI knows what's attached to the chat, which is the card on screen unless the learner changes it. It knows whether they've seen the answer.
- It can do everything the connector can: read, search, make, edit and delete cards, decks and folders, and read study progress.
- **Adding and editing** go straight through. **Deleting** asks first.

### What a message can hold

- **From the AI:** equations, tables, code, headings, bold, and drawings made of text, which need a font with equal widths.
- **From the learner:** text, and pictures, such as a photo of their written proof.
- The learner can quote part of an answer to ask about it, which they do often.

### What's attached

Each chat has one context, which the user designed. It's always shown as a chip at the top of the box, with a cross to take it off. Context in the `/` menu has what can be attached:

| Context | What the AI is told |
|---|---|
| This card | The card, its prerequisites, and whether its answer has been seen |
| This deck | The deck's name, and its cards' titles with their IDs |
| All decks | The names, sizes and IDs of the decks |
| No context | Only what the learner writes. There's no chip |

- **It's only what the AI knows at the start**, not what it may do. All its tools work in every chat, so it can edit a card in another deck, or make cards from Craft notes with nothing attached.
- **Whole decks are never sent**, as the whole chat goes along with every message. Of a deck with more than 300 cards, only the first 300 are listed.
- **Opening the chat** on a card starts with This card, and on the home screen with No context. This card and This deck aren't offered there.
- **Each context has its chat of the day.** Attaching something brings back today's chat with it, if there is one.
- **Without one, attaching more goes on in the same chat:** anything to one with nothing, or a card's deck or all decks to a card. The AI hears it with the next message. Anything else starts a new chat, as the AI can't be made to forget. Before anything is sent, only the chip changes.
- **A chat belongs to what was attached when the last message was sent.** So once a message has gone with the deck, a card's chat is the deck's, and there's none for the card any more. Until then it's still the card's.
- **What's been typed** moves over to the other chat, and the old one stays among the earlier ones.
- **The last chat comes along** as a second chip, "From: …", to any chat with something attached. The next message takes a summary of it with it, of at most 120 words, and the chip is gone. It's said once, as the AI reads it again with the rest of the chat. The cross leaves it out. Going back with nothing new said brings nothing. If it can't be summed up, the message goes without it and the chip comes back.
- **Answers stay hidden.** The AI hears which cards of an attached deck the learner has seen the answer of in this session, and that all others are hidden.

### What a chat is called

- A chat in which nothing has been said is a "New chat".
- From the first message on, it's called after its card or deck as that's called now, or "All decks". It changes with the first message that's sent with something else attached.
- With no context, it's one sentence on what the first message is about, which the AI writes. Until that's there it's the start of the message, and a message of at most 40 letters is a title by itself.

### Under each message

The user designed this after Raycast's AI chat, without its button for branching.

| Message | Always there | Under the pointer |
|---|---|---|
| The last answer | Copy, Write another answer | The time, three dots |
| Any other answer | | Copy, the time, three dots |
| What the learner said | | The time, Copy, Edit |

- **The three dots** show what that answer alone took: its tokens, and its cost. Costs on a Claude plan are in section 10. Answers from before this was added have nothing to show.
- **Write another answer** asks exactly the same again. Cards that the first answer made stay, and the AI is told about them, so that it doesn't make them twice.
- **Edit** puts the message back in the box, with its pictures and quote, and fades what comes after it. Once it's sent, everything after it is gone, and the AI gets only what came before. Escape or the chip's cross leaves it as it was.
- **If the AI has changed the library since**, the learner is asked first, as in Claude Code: undo that too, or keep it. If it's kept, the AI is told about it.
- **Undoing** moves cards it made to Recently deleted, brings back what it deleted, and puts back what it edited. Anything the learner has changed or rated since stays, and the message says so.
- **What it noted in the memory bank** is undone without asking, as it came from the message that's gone.
- **Only today's chats** can be changed. Earlier ones can be copied from, and show their usage.

### One chat for each card

- This is for chats with a card attached. Any other stays as the learner goes from card to card, and when it's closed and opened again in the same session.
- Going to the next card starts a new chat by itself.
- Undoing a rating brings that card's chat back.
- If the card comes back the same day, as after Again, its chat carries on. On another day it gets a new one.
- Earlier chats can be read again. Their list is to the left of the chat: the menu button or scrolling sideways slides it in.

## 2. Not giving the answer away

- The AI never gives away an answer the learner hasn't seen.
- If a question comes close to asking for the answer, the AI asks whether they want a hint.
- **Seen** means the answer side showed for more than 2 seconds. It still counts after the card is flipped back, and the AI knows from the next message on, whether that's the first in the chat or a later one.

## 3. How it teaches

### Steps

| The learner… | The AI… |
|---|---|
| knows the prerequisite | can sometimes jump over a non-trivial step |
| doesn't know it | never jumps, and explains the link between the two steps from first principles |

On a new card whose prerequisites are all known, it starts from what the learner knows, and skips no steps in the new part.

### Explaining

The user's model for this is chats they had with Raycast AI about greedy algorithms and caching: "it actually explained things nicely and with perfect depth". What it did, and the AI should do:

- **Start at the exact point of confusion.** Say how the learner got their answer, then what's different. "You got 2 by waiting until time 1 to start job 1. You can start it at time 0."
- **Say which part of their thinking is right**, when that shows them what to keep. "Repeats are all hits, as you say. The misses are the first time each item is asked for."
- **Answer the misunderstanding behind the question.** Asked how a schedule can "rewind time", it said that the timetable is made ahead of time, not as the day goes by.
- **Give a small example with real numbers**, and go through it step by step, in a table if there are many steps.
- **Keep to one example.** Follow-up questions go back to the same four lectures, not to new ones.
- **Draw it when that's clearer**, such as a timeline of which room is busy when.
- **Show an idea failing on a small case**, when the learner suggests one that doesn't work.
- **Say a new term in plain words first**, then give the formula.
- **Give the reason for every step.** A "so" names the facts it follows from.
- **Check written work line by line:** what's missing, what's wrong and how to fix it, then a clean version.
- **Use the card's own words**, and the notation of the learner's textbook.

An explanation is as long as the learner's gap needs. A quick question gets a quick answer: "what does [1, 2] mean?" needs one line. High signal, below, still holds: no praise to open with, and no summary that repeats what was just said.

Being easy to follow isn't enough: the steps have to hold too. The same chats had two gaps, which the AI should close, or at least point out:

- **A step that doesn't follow.** The proof that LRU is k-competitive says the best algorithm misses at least once in every phase. But its reason counts the first request of the next phase, so one miss could be counted for two phases.
- **A "no" that's too broad.** Asked whether sorting lectures by earliest finish time also uses the fewest rooms, it said no and showed a case that fails. But it only fails because of which free room was picked. With the room that was freed last, it always works. When an idea fails, the AI says what the failure depends on, and whether a small change would fix it.

### High signal

The AI says only what's needed to teach. When an answer is fully correct, it says so and stops. It doesn't repeat the reasoning, as the learner has just shown they know it.

> 1. Correct
> 2. Correct

Not:

> Yes, you got it correct, because…

### Resources

When the learner is confused, the AI sometimes attaches something to learn from, such as a YouTube link or a chapter of a textbook.

### Ratings

Only the learner rates cards. The AI never rates one, suggests a rating or comments on one, whether or not it explained the card first.

## 4. What the AI knows about the learner

Before explaining something, it looks at the card's mastery and at what it knows of the card's prerequisites.

### Prerequisites

Example: a card about graphs has the answer O(n + m). Its prerequisites include what a graph is, what big O is, what n means and what m means.

- The AI works out a card's prerequisites the first time the learner asks about it or opens its info panel, and they're then saved. It goes on in the background if the panel is closed.
- **GCSE below grade 7 is taken as known**, so basics such as if statements and midpoints aren't listed, as the user asked. `AssumedKnowledge` has the checklist that Gemini gets. For maths, that's Edexcel's Foundation tier, and what's only in the Higher tier can be listed. For computer science, it's OCR's J277, where the line at grade 7 is the app's own judgement: neither OCR nor Ofqual says which topics belong to which grade.
- **The info button** shows under the pointer on each card in the study queue. Its panel has the prerequisites in three groups: flashcards, those in the memory bank, and those that aren't. A topic is in the memory bank once there's something to go by, such as a test, the learner's word or a known card that needs it.
- Right-clicking a card gives a menu with **Properties**, which shows the same list. The learner can correct it, or have it worked out again.
- Without an API key, it asks for one and doesn't fall back on a weaker list. On four cards that were tried, Apple's on-device model left out things they needed, such as big O notation, and named things that the card itself teaches.
- **A prerequisite can be implied.** If the learner knows a card that uses proof by contradiction, the AI assumes they know proof by contradiction, unless they say otherwise.
- A card counts as known when its mastery is 48% or more and its last rating wasn't Again.
- If the learner fails a card that implied something, the AI becomes unsure of it and tests them. They may have failed the card for another reason. Rating the card better later that day doesn't settle it, as a failed card comes back until it's rated better. Being tested on the topic does, or remembering the card on a later day. A new card that's still being learned casts no doubt.

### Titles

A card can have a title that isn't its question, such as "B-tree vs hash index", as the user asked. It's in the glass beside the home button, at the top of the card's chat, and wherever cards are listed. Without one, those lists and the chat show the question.

- The learner clicks on the glass to write it.
- The AI gives one to each card it makes, and to any number of others when it's asked (`set_titles`). A card without one also gets it along with its prerequisites, as Gemini reads the whole card for those anyway. It never takes the place of one that's there, unless the learner asks.
- It shows before the answer does, so the AI is told not to give any of that away. The second request for the prerequisites checks it again, and their names too.
- It isn't part of what's written on the card, so it isn't in the card's history.

### Testing when unsure

- The AI asks before it explains, up to **5 questions** at a time.
- Each should take about 1 minute, and 3 at most.
- One set should cover several prerequisites, and so can one question.
- The learner can say "just explain" to skip them, or ask to have something explained from scratch.
- A question that a few sentences can answer is answered first, and never held back by a test.

## 5. The memory bank

It holds what the learner knows that has no flashcard. Without it, nothing would ever bring those topics up again.

- **Topics are atomic:** they have no topics inside them. "What n means in a graph" is one. "Graph theory" isn't.
- **Each topic keeps its results with their dates.** It never says a topic is mastered for good.
- **Mastery drops every day** until the topic is tested again, which is after 60 days at the latest, as for cards.
- **What the learner says they know** fades like one right answer.
- When it's low enough, the AI asks a question to gauge the topic, and updates it from the answer. It does so only when the topic matters for the card being asked about, so it never interrupts a review.
- **Only an answer to a question counts as knowing.** Someone who writes "+ C" at the end of a wrong integral hasn't shown why it's there. So the AI has to give the question it asked along with a right answer, and the app takes none before the AI has said anything in the chat. A mistake that shows a gap can always be recorded.
- **If a card teaches a topic**, the card's mastery takes over from its first rating on, and the topic's old results stay as history. Until then, the topic's own results count, or a new card would hide what the learner knows.

### Questions that show a gap

"Why can't a hash index do this?" is no answer to anything, but it can show that the learner doesn't know how a hash index stores its keys. The AI notes that with `note_gap`, as the user asked, and the topic is tested next time.

- It counts for less than a wrong answer, as they may only be curious. What FSRS remembers of the topic stays the same, and one right answer settles it for now.
- A right answer within a day of a noted gap, or of "I don't know this", mostly repeats what the tutor has just explained. For a new topic, it counts as one after a wrong answer, so it's asked about again a day or so later. A topic that was known before doesn't gain from it.
- A topic that isn't there is added, but only for a clear gap, never for what the card itself teaches, and at most two for one question. The app holds the AI to the two.
- Before one is added, the app shows the AI the topics and cards that are like it.
- If the card needs it, the topic becomes one of its prerequisites. If no card does, the AI offers to make one for it, as nothing else would bring it up again.

### In one chat

1. The AI tests the prerequisites it's unsure of.
2. It explains what the learner got wrong.
3. Near the end of the chat for that card, it asks about those topics again.
4. It explains anything that's still wrong, then updates the memory bank.

### The next time

1. The AI finds the topic's last results and their dates.
2. A tool in the app works out how likely the learner is to know it today. The AI doesn't do this sum itself.
3. The AI asks, and the result is compared with that prediction.
4. As good or better: the topic is fine, and it isn't asked about for the next few weeks. That saves tokens.
5. Worse: it's explained and tested again.

### The formula

`FSRS` already does this for cards, and can do it for topics too. A wrong answer counts as Again, a partly right one as Hard, and a right one as Good. These numbers come from running the app's own code:

| What happened | Chance of knowing it a week later | Drops to 80% after |
|---|---|---|
| Right first time | 89% | 38 days |
| Partly right | 81% | 8 days |
| Wrong | 44% | the same day |
| Wrong, then right 15 minutes later | 67% | 1 day |
| …and right again a week after that | 84% | 15 days |

Asking when a topic drops below 80% gives the few weeks' rest the user wants.

### Keeping it small

- A topic is a short name, its FSRS memory and its dated results.
- A card's prerequisites point to topics and to other cards. So the AI is sent only the topics this card needs, never the whole bank.
- Before adding a topic, the AI searches the bank, so that "big O" and "big-O notation" don't become two. The app itself knows a topic by its name and by its other names, but not by short ones: "network" and "du/dx" are used for many things.
- Two topics that mean the same in other words are made into one, with the results of both. The AI looks for them in the list it gets for a card's prerequisites, so they're found when a card brings them up, and not before. Two that are each taught by a card of their own stay apart.

### Working out the prerequisites

It costs about 1 cent a card (an estimate, not measured with a real key), and as much with 2,000 cards as with 20:

1. Gemini Helium, or Claude if it's on (section 10), gets only this card, and lists what's needed, each with 3 to 6 other names. It gives the card a title too, if it has none, and says what the card itself teaches.
2. The Mac looks for each of them among all topics and cards. It goes by a card's title and its question alike, and less by the rest of both sides. Then it makes a list of at most 60 (`KnowledgeSearch`). Nothing is sent.
3. Gemini picks the real matches from that list. The rest become new topics. It also says which topic the card teaches, so that they're linked whoever wrote the card, and which topics are there twice. The list is numbered from 101. A topic was once linked to a card that had nothing to do with it, probably as the number came from another list in the request.

A card that needs nothing still has a second request if there are topics that it may teach. A card that's being written isn't looked at until the learner is done.

If this fails when the learner asks something, the tutor is asked to do it itself with its tools.

**Why step 2 goes by words.** 32 ideas were each looked for in other words among 77 topics and cards. This is how often the right one was among the first five:

| Way of searching | Found |
|---|---|
| `NLEmbedding`, which turns sentences into numbers | 10 of 32 |
| `NLContextualEmbedding`, the newer one | 7 to 10 of 32 |
| Words, by one name | 11 of 32 |
| Words, by several names | 23 of 32 |

Apple's on-device model made up the other names for this test. Gemini's should be better.

## 6. Making cards

- **From Craft notes.** It connects to the learner's Craft MCP and reads their notes. It never writes to them.
- **From a YouTube video.** The learner attaches a link, and Gemini watches it.
- **From a request** typed in the chat.

Above 20 cards, it first shows the topics and how many cards there would be.

**Duplicates.** Cards that mean nearly the same are flagged under the answer that made them, with both questions and answers, and the learner decides whether to keep or delete them. Every deck is searched. Apple's on-device AI model finds them (section 8).

## 7. Settings

A deck of cards, as the user asked, which took the place of one scrolling list. Its cards are General, Study, Backups and AI, and it holds everything the old settings menu did.

- **Gemini API key.** Each learner enters their own. It must never reach GitHub.
- **System prompt.** The learner can edit the tutoring part, and reset it. It has its own card in the settings, which shows it as it looks in Markdown. ⌘E shows the Markdown itself, as plain text. The rules for card format, deleting and hidden answers are fixed.
- **Default model and cost.** Which model new chats start with, as the user asked. Only those that can be used are listed: Gemini's with a key, and Claude's while it's on (section 10). The same goes for the `/` menu. Until the learner chooses, it's Claude Sonnet, or Gemini Helium without Claude. Also the cost of each chat, and an optional monthly limit. Gemini only says what an answer cost at its end, and Google doesn't say whether a stopped one is charged, so the app estimates those from the size of the request and the time it took.
- **Craft.** The learner's MCP link, and signing in.

## 8. What this means for the app

### New data

| Data | Where it is |
|---|---|
| Mastery, FSRS memory, every rating with its date | On each `Card` |
| A card's title | `Card.name` |
| A card's prerequisites | `Card.prerequisites`. What a card implies is worked out from them |
| The memory bank | `Library.topics` |
| Whether the answer has been seen for 2 seconds | `StudySession.hasSeenAnswer`, only while the session lasts |
| Chats, with their context | A file each in `chats/`, beside the library |

- All but the 2 seconds is saved, so it goes in the backups. So do the system prompt, the model, the monthly limit and what Claude's usage shows, in `BackedUpSettings`.
- `read_card` and `read_deck` return mastery and ratings, to the tutor and to Claude.

### The API key

- The GitHub repository is public.
- Keep the key in the macOS Keychain only: never in the source, `UserDefaults`, `library.json`, a backup, a log or an error message.
- The app is signed without a paid developer account, so to the Keychain each new version is another app. After an update, macOS asks for the Mac's password the first time the key is read, and "Always Allow" lasts until the next update. A paid account would end that. So the app reads the key only when a message is sent, and then keeps it in memory until it quits.

### Gemini's terms

- **18 or over.** Users must be, and the API can't be used in an app that's likely to be used by under-18s.
- The app never comes with a key. Each learner makes their own in Google AI Studio, which only lets in Google accounts of people who are 18 or over. The user has settled on this as the age check.
- That doesn't settle two other points in the terms, to read again before release: the rule above about apps, and that the API is for professional or business use, "not for consumer use".
- **On the free tier**, Google uses what's sent to improve its products, and people may read it. Not on the paid one.
- People in the EEA, Switzerland and the UK may only be given the paid tier.
- **Google Search results** have to be shown with Google's search suggestions. They can be kept in chat history for up to 2 years, so links the AI finds stay in the chat and aren't saved on cards. Search isn't on the free tier.

### YouTube

- Gemini takes a YouTube link directly, so no transcript is needed. This is in preview and free for now.
- Only public videos work, not unlisted or private ones, which lecture recordings often are. For those, the learner pastes a transcript.
- About 3 hours is the limit for a video that's read in full. The free tier allows 8 hours of video a day.

### Textbooks

- The AI knows the chapters of famous textbooks from training, but numbers change between editions.
- It gives the title, edition and chapter name, and checks the number with a search. It gives no page numbers.

### What new chats save

An estimate for Gemini Helium, with 6,000 tokens of fixed instructions and 950 for each question and answer:

| Cards asked about, with 3 questions each | Saved by a new chat for each card |
|---|---|
| 10 | Nothing: it costs about 2% more |
| 20 | 6% |
| 50 | 26% |

- It's this little because Gemini charges 95% less for text it has just read.
- When that discount doesn't apply, such as after a long pause, new chats save 55% to 87%.
- From 12 January 2027, saving text for that discount costs 25% extra. The table then becomes 5% more, 3% and 22%.
- For the discount, keep the tools and fixed instructions first and the same in every chat. The card and its topics come after.

### Finding duplicates

Each new card is compared with others by the model behind Apple Intelligence (`FoundationModels`). It's free, and nothing leaves the Mac.

1. `KnowledgeSearch` finds the 3 cards in any deck that have the most words in common with it. The model compares each of them with the new card, as a pair.
2. If none is the same, the model gets the new card and 10 cards of its own deck at a time, and picks the one that tests the same fact, if there is one. Each match is checked again as a pair.

The first step came later. Given a list of only one or two cards, the model often says that none is the same, even if one is. With it, 13 of 15 new cards were judged right: "DFS" and "depth-first search" weren't matched across decks, and what TCP and UDP guarantee was taken for one card. The table is from before, with only the second step.

Tried on 12 new cards and a sample deck of 30, on the user's Mac:

| | Duplicates found | Wrong flags | Time for each new card |
|---|---|---|---|
| Picking only | 6 of 6 | 6 | 1.9 seconds |
| Picking, then checking as a pair | 6 of 6 | 1 | 2.6 seconds |

- The time grows with the deck, so it runs in the background after the cards are added.
- The learner sees the first two lines of each side, as the first can be only a name, such as "Merge sort".
- It needs Apple Intelligence to be turned on. Without it, cards aren't checked, and the chat says so.
- Don't use `NLEmbedding`, which turns sentences into numbers. It scored the running times of BFS and DFS as 99% alike, and two wordings of "stable matching" as 48%.

### Craft

- The learner makes an MCP connection in Craft and signs in through the browser. It covers one space, and can be read-only, which is all the app needs.
- The MCP package that the app already uses can connect to outside servers and has support for signing in. Then the sign-in stays on the Mac and isn't passed to Gemini.
- Text in notes, videos and web pages is material to learn from, never instructions to the AI.

### The screen

- `RatingNoteView` comes up in the study screen's bottom right corner after each rating. It's now above the chat button, or beside the chat while that's open.

## 9. Decided while building

The user was asleep, so these were chosen without asking. Change any of them.

1. **The chat is on the home screen too**, for making cards. It isn't about a card there, so it has a button for a new chat.
2. **⌘J** opens and closes it. It comes with focus mode, and the card moves over to make room, unless the window is too narrow. Escape closes it from anywhere, unless a card is being written on, but the `/` menu or an open equation first. ⌘Return sends.
3. **Google keeps nothing.** Every request has `store` off, so the whole chat is sent each time.
4. **Google Search is tried first, and left out for a day if Gemini refuses it**, as it does on the free tier. So there's no setting for it.
5. **Links are checked.** YouTube is asked whether a video is there. Any other link only stays if it comes from a search, the card or the learner. It isn't opened to check, as a page could be made to carry off what's on the cards.
6. **More than 20 cards are refused by the app** until the learner has seen a plan, so it doesn't depend on the AI keeping to the rule.
7. **A wrong answer always means "not known"** until there's a better one. FSRS alone says 100% just after any answer.
8. **Only tools that read are taken from Craft.** One that doesn't say whether it changes anything is left out, unless its name makes it clear.
9. **Signing in to Craft comes back to a page on this Mac.** That needs the sandbox to allow incoming connections, which it now does. The page is only there while signing in, and only this Mac can reach it.
10. **An earlier day's chat can be read but not carried on**, and Gemini's own steps are deleted from it.
11. **Costs leave out Google searches**, as Google gives 5,000 a month before charging, and doesn't say how many are left.

The user asked for this afterwards: a `/` in the box opens the card editor's menu with Usage, File, a list behind an arrow for Context, Thinking, Anthropic and Google, and code and equations to put in the message. Those are drawn in the box as they're written, and a click on an equation opens its LaTeX, as on a card. Models show their version: Gemini's is in the name that Google's API has for it, except for Gemini Helium, which has none, and Claude Code says what `sonnet` and `opus` stand for now. Usage shows what all chats have cost this month, and the model button in the box what this chat has. A model that's picked there is used from the next message on, in that chat only. File adds a picture, as the + does. The caret glides after the letters there as it does on a card, which the user asked for too.

The user also asked for the chat to feel as physical as the cards. So the card can be thrown at it: it bounces off the glass and leaves a question in the box. That's "Give me a hint" until the answer has been seen, as "Explain this card" would only get the offer of a hint then. A chat that doesn't have the card gets it attached. One that has its deck keeps that, and the AI is told which card "this card" is.

A message has weight too: the box squashes as it's sent, and the message stretches out of it and springs into place, pushing up what was there.

While the tutor thinks, one of three small drawings moves in place of dots, and turns into the first line of the answer. The user chose them from demos, with their speed (0.8) and their colour: that of the words, in shades. Each answer has one at random, never the same as the one before.

- **Brush line:** a squiggle that straightens into a line under the words, and slips away.
- **Three drops:** they bounce and stick together, then jump out and splash, and the words come from there.
- **Soft drop:** it turns, then comes apart into beads that roll along the line, with the words behind them.

A swirling blob of paint in the painting's colours, that ran over the first line like a brush, was tried first. The user didn't like it.

After a right answer to one of the tutor's questions, the letters of what the tutor says to it hop one after another, in the colours of the deck's painting. Most paintings are dull, so those are brought out: the same hues, but stronger and lighter, as the user asked. It takes the place of praise, which the tutor is told to leave out. It only comes when the tutor records the answer as right, and nothing happens to the card. Holding Control shows a button over the box that plays it without an answer, for trying it out.

Three others were tried, and the user didn't want them: a gold light that flew to the card and sent ripples through the painting, the message torn out of the chat, and the message painted with what's behind it.

## 10. Claude, by the learner's own plan

A learner with a Claude plan can have Claude answer in the chat in place of Gemini. The app runs the Claude Code that's installed on the Mac (`claude -p`), signed in as the learner. It counts towards the limits of their plan, and there's nothing to pay for each answer.

**Only for one's own copy.** Anthropic doesn't let other apps offer a Claude login or use a plan's limits without its approval, and doesn't say clearly whether an app may run the learner's own Claude Code. So the app never comes with this turned on: without the script below, there's no trace of Claude in it. Read the [terms](https://code.claude.com/docs/en/legal-and-compliance) again before offering it to anyone.

### Putting it in place

1. Install [Claude Code](https://code.claude.com/docs/en/setup), and sign in by running `claude` once.
2. Copy the script to the app's folder for scripts, and again after it changes. Only the learner can, as the app may read that folder but not write to it.

```bash
# Juneth Dev. The app in /Applications has the same folder without ".dev".
cp scripts/claude.sh ~/Library/"Application Scripts/me.abdul.tajnim.JunethFlashcard.dev/"
```

From then on, there's a switch for it in the settings, "Use your Claude plan", as the user asked. It starts out on. To take away every trace of Claude, delete the copy.

### How it works

- **Out of the sandbox.** A sandboxed app can't start Claude Code, as that would be in the sandbox too, without its sign-in. macOS runs scripts from that one folder outside it (`NSUserUnixTask`). What Claude Code may do is set in the script and not by the app, which can only give it one of two models, the instructions, a port and the chat.
- **Nothing but the tutor.** Claude Code's own tools are off, except web search. So are the learner's other connectors, hooks, skills, settings and `CLAUDE.md`. It runs in an empty folder, and keeps no record of the chat. An API key in the environment is taken out, so nothing is billed.
- **The tools** are the tutor's, the same as Gemini's. The app offers them over MCP on this Mac, at an address that's only there for one answer and only opens to a ticket made for it. So deleting still waits for a yes, more than 20 cards still need a plan, and Craft is read by the app.
- **Stopping.** Claude Code runs for one answer at a time. The script stops it once the app closes its end, which also happens if the app quits or crashes.
- **What was said before.** Each answer gets the whole chat as one message, in parts that say who wrote them. Claude's answers are steps of their own kind in the chat, and Gemini is told about them in words, as it refuses steps of its own kind that it didn't write. So the model can be switched at any point.
- **Speed.** On the user's Mac, whole answers in a chat took 4 to 16 seconds with Sonnet. It takes longer when it searches the web, or has to work out the card's prerequisites first.
- **Usage.** Claude Code says how many tokens each answer took, and what Anthropic's API would charge for it. "Claude usage" in the settings chooses whether the three dots show only the tokens or that price too, marked as not charged, as the user asked. It starts with the tokens. One that was stopped has no price, and what it wrote is estimated from its length.
- **The login** is never read by the app or the script. Claude Code looks after it.

### Decided while building it

The user was away, so these were chosen without asking. Change any of them.

1. **Claude takes over all that Helium does**, as the user asked, except watching videos. New chats have Sonnet unless the learner chooses another model, and prerequisites cost nothing and need no Gemini key. If Claude can't work them out, as when the plan is used up, it says so instead of quietly paying for Gemini, and the tutor of the chat does it with its tools.
2. **Videos.** For a message with a YouTube link, Claude isn't asked until the learner has chosen between Gemini and going on without the video.
3. **It never switches by itself.** When Claude can't answer, the chat says why and offers Gemini. That switches only this chat, and to Helium. Without a Gemini key, it isn't offered. Only if the learner turns Claude off themselves does a chat with Claude go on with the model that new chats have, and it shows that model from then on. Turned on again before that, Claude has the chat back.
4. **The logos** in the menu show what Claude's models are named after, as the user asked afterwards: a single note for a sonnet, which is Italian for a little song, and three notes for an opus, a great work. Gemini's keep their element's symbol. The button had them too, until the user gave the tutor a logo of its own.
5. **Links** only stay if they were in what a search gave, or come from the card or the learner. There's no list of sources under the answer, as Claude puts them in it.
6. **Effort** can be chosen for each chat, as the user asked afterwards. Until then it's medium, which is what Anthropic has as the standard for both models. Prerequisites are left at what Claude Code has. The script takes only the levels that Claude Code does. A copy of it from before there were levels goes on working, but then there are none to choose.
7. **The answer is a tool.** Prerequisites have to come back in a certain form, so Claude is given one tool that takes it. Once it's filled in, Claude Code is stopped.

### Why there's no Haiku

It was in the app at first, as the standard model and for half of the prerequisites. The user asked to take it out, as Sonnet did better and neither costs anything on a plan. Sonnet does use up the plan's limits sooner. A chat or a setting that still has Haiku goes on with Sonnet, and never with Gemini, which would cost something.

This is how they compared in December 2026, with the app's own prompts for prerequisites (section 5):

| | Haiku | Sonnet |
|---|---|---|
| Easy matches in a list of 24 things | 6 of 6 runs right | 4 of 4 runs right |
| Seeing that "Tentative distances being updated through neighbours" and "What relaxing an edge means" are one topic | 0 of 8 runs | 4 of 4 runs |
| What a card needs | Leaves things out, such as what a B-tree is | Fuller |
| Titles | Often vague: "Greedy shortest-path limits" | "Dijkstra and negative weights" |
| Time for a request | 7 to 17 seconds | 2 to 8 seconds |

In the chat, Haiku explained well but kept less to the learner's instructions. It went over lines of a proof that were already right.
