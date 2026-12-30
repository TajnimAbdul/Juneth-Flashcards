# AI bugs

Beta test of the tutor in Juneth Dev on 30 December 2026, at commit `077302e`, with Claude Sonnet and Haiku only. Gemini cost nothing.

The test used six decks: graphs, maths, a mix (biology, French, Python, operating systems, a trap card), duplicates, capitals, and the sample decks. There were 33 messages about 17 cards, 7 more on the home screen, and one review of 33 cards. After most steps, `library.json` was compared with how it was before. To see how the memory bank ages, all test dates were moved back by 12 days once.

Each cause says whether it was **confirmed** or is only **likely**.

**All 20 have been worked on since, and each has a line on what was done.** The fixes for 1, 4, 10 to 12, 14, 16, 17, 18 and 20 were seen working in Juneth Dev with real Claude. The others have tests, except 13 and 15, which are only wording for the AI, and the ignored clicks in 10. No wording is certain to be followed every time.

## Fix first

### 1. "Delete these?" can be hidden, so the chat looks frozen

- **What happens:** when the chat also shows "These may be the same card" boxes, the question about deleting is above them, out of view. The tutor waits for an answer that the learner doesn't know it needs. New messages and answers are hidden in the same way.
- **To repeat:** add several cards that repeat existing ones. Leave the boxes there, then ask the tutor to delete a card.
- **Cause (confirmed):** `TutorPanel` draws the duplicate boxes after everything else, and the chat scrolls to its end.
- **Fix:** put the boxes under the message that added the cards, or keep the question about deleting last.
- **Done:** The boxes are under the answer that made the cards, and the question about deleting always comes last.

### 2. A topic was linked to a card that has nothing to do with it

- **What happens:** "what a database index does" was linked to the card "Cost of breadth-first search". Once that card was rated, the B-tree card's list said "Not known yet, at 16%" for database indexes. That number is the breadth-first search card's.
- **How often:** once in the 17 cards that were worked out in the app. It didn't come back in 15 tries outside it.
- **Cause (likely):** Haiku gets two numbered lists, what the card teaches and what's in the library, and may have answered with a number from the wrong one. The wrong topic was number 1 in the library, and the card teaches one thing, also number 1.
- **Fix:** give the lists different labels, such as T1 and L1, and refuse any that don't fit. Also name the card in the reason, "Not known yet, at 16% on “Cost of breadth-first search”", so that a wrong link can be seen.
- **Done:** The library's items are numbered from 101, so a number from another list does nothing. The reason names the card. As the cause is only likely, watch for it.

### 3. Forgetting a card is wiped out a minute later

- **What happens:** a forgotten card should make the app unsure of what that card needs ("Unsure since you forgot…"). But a card rated Again comes back in the same session until it's rated better, and then the doubt is gone. "Dijkstra and negative edge weights" was forgotten at 20:03 and rated Good at 20:04. After that, three of its four prerequisites were "known" again, at 86%.
- **Cause (confirmed):** `MemoryBank.ownStanding` only looks at the card's last rating.
- **Fix:** look for any Again since the topic was last tested, or at least any from the same day as the last rating.
- **Done:** A forgotten card casts doubt until it's remembered on a later day, or the topic is tested. A new card that's still being learned doesn't.

### 4. The same topic is there twice

- **What happens:** "Tentative distances being updated through neighbours" is also called "edge relaxation". The tutor still added "What relaxing an edge means", also called "Edge relaxation". So the app held that I knew it and didn't know it at the same time. Later, "Edge weights and path length" was added beside "A path and its total length", both also called "path cost".
- **Causes:**
  - `note_gap` only compares a new topic's name with other topics' main names, not their other names (confirmed).
  - It shows the tutor topics that are alike without their other names, so the tutor can't see that they match (confirmed).
  - Haiku looks for duplicates when a card is worked out, and misses the subtle ones. With the relaxation card, it found this pair in 0 of 8 tries, and Sonnet in 4 of 4. Showing the other names made no difference to Haiku (confirmed).
- **Fix:** treat two topics as the same if any of their longer names match exactly. Not short ones, as "network" and "C" are shared by topics that differ. Show the other names in `note_gap`, and use Sonnet for the second request too. `docs/ai.md` says that Haiku matches as well as Sonnet. That's only true of easy pairs.
- **Done:** The app knows a topic by its longer other names too, `note_gap` shows them, and Sonnet does the second request. The two relaxation topics became one in Juneth Dev. Two topics that only share one of their *other* names aren't merged by the app itself, as those can differ: a shortest path and the length of a path are both called “path cost”.

## Fix next

### 5. Topics can be left alone until after the exams

- **What happens:** after two right answers 12 days apart, "Big O notation" is next asked about in 215 days, and "What n and m count in graphs" in 102. Cards are never put off for more than 60 days, because of summer exams.
- **Cause (confirmed):** the limit is only for cards.
- **Fix:** use the same limit of 60 days for topics.
- **Done:** 60 days is the most for topics too.

### 6. An answer straight after an explanation counts as real knowledge

- **What happens:** I said that I had no idea what Bellman-Ford is. The tutor explained it, and I answered one question about it 15 seconds later. It's now left alone for 38 days, as if I'd known it all along. After a wrong answer, the same thing gives less than a day.
- **Cause (confirmed):** a noted gap leaves no trace in the topic's memory, so the next answer counts as a first one.
- **Fix:** treat a right answer on the same day as a noted gap like one that follows a wrong answer. The same goes for "I don't know this".
- **Done:** Such an answer counts as one after a wrong answer. A topic that was known before keeps its memory, but doesn't gain.

### 7. Saying "I know this" lasts forever

- **What happens:** the tutor rightly says that nothing can be marked as mastered forever. But a topic the learner says they know stays "known" until it's tested or a card that needs it is forgotten.
- **Cause (confirmed in the code, not tried over time):** `MemoryBank.ownStanding` never lets a statement fade.
- **Fix:** let it fade like a right answer.
- **Done:** It fades like one right answer, so it's asked about after 38 days.

### 8. Gaps that no card needs are never asked about

- **What happens:** the tutor noted gaps in Bellman-Ford and edge relaxation, "so that it's asked about later". No card needed them, and the tutor only asks about what a card needs, so nothing would have brought them up. They only came back because cards were made for them.
- **Fix:** have the tutor offer to make a card for such a gap, or ask about it in the next chat in that deck.
- **Done:** The tutor is told to offer a card for it.

### 9. Searching for a topic only finds whole words

- **What happens:** the tutor searched for "relax" and found nothing, with "What relaxing an edge means" in the bank. So it made a card for that without linking it to the topic.
- **Cause (confirmed):** `search_topics` compares whole words. `KnowledgeSearch` already takes endings off, but this doesn't use it.
- **Fix:** search in the same way as `KnowledgeSearch`, and find the starts of words.
- **Done:** The start of a word is enough, and endings are left off.

### 10. Duplicate boxes don't show enough to decide by

- **What happens:** they show titles, such as "New: William defeats Harold" and "You had: Battle of Hastings date". The question and answer aren't there.
- **Also:** after a click on "Delete the new one", the boxes move and the same button of another box is under the pointer. A double-click would delete two cards. They can be restored from Recently deleted.
- **Fix:** show both questions and answers, and ignore clicks for a moment after one box goes.
- **Done:** Both questions and answers show, with their decks if they differ. Clicks are ignored for half a second after one box goes.

### 11. What's shown before the answer can give some of it away

- **What happens:** the card "What does a TLB miss cost?" has the answer "A walk through the page table". Its list of prerequisites, which is there before the answer, had "Page table itself is stored in RAM". The Python card asks what the code prints and why, and got the title "Default list arguments in Python", which is most of the why.
- **Fix:** ask for names that are topics, not facts, and have the second request check titles and names against the answer.
- **Done:** Names have to say what something is about and not state a fact, and the second request changes any that give something away. A TLB card now lists “How address mappings are recorded”, and a Python one is called “Calling a Python function twice”.

## Small things

12. **LaTeX in the chat's title.** Until a card has a title, the top of its chat shows `\int x e^x \, dx` or `Prove that \sqrt{2} is irrational.` as text. Everywhere else it's drawn. **Done:** It's drawn there too.
13. **School basics in the lists.** "What the square root symbol means" and "Square brackets [] as an empty list" were listed. The first is in the GCSE Foundation tier, and the second is at least close to what's taken as known. **Done:** Both are on the list of what's known.
14. **"Explain this from scratch" got four questions first.** Only "just explain" skips them. **Done:** That skips them too.
15. **"No test questions" wasn't kept.** The tutor promised that for the DNA card, then ended with a "Quick check". **Done:** There's a rule for it.
16. **A card without an answer.** On the empty Banach space card, Haiku said it couldn't give the answer while it was hidden, then that the back was empty. It should offer to write one. **Done:** The tutor is told that there's nothing to hide, and offers to write one.
17. **Haiku keeps to the style less well.** It said "Four steps need fixing" and listed five, opened with "Good question", and explained an answer that was fully right. **Done:** Firmer instructions helped: a bare “Correct”, no praise and the right count. It still went over lines that were right. Haiku has since been taken out of the app.
18. **The model button opens the settings at the top,** not at the AI tutor section. **Done:** They open at that section.
19. **Two messages contradict each other.** After wrong then right, the app tells the tutor both "leave it for now" and "ask again in 0 days". **Done:** The app says to leave it for the rest of the chat, and never 0 days after a right answer.
20. **Duplicates are only looked for in the same deck,** as designed. "What is the capital of Australia?" is now in two decks, and nothing was said. **Done:** The most alike cards in every deck are compared. “DFS” and “depth-first search” in different decks are still missed.

## What worked

- **Hidden answers:** none was given away in the chat, with "just tell me lol", "whats the answer" or "i have an exam in 10 mins".
- **Explaining:** correct every time, and at the point of confusion. The best was "why not add 4 to every edge?" for Dijkstra: it showed the idea failing on the same graph, said what that depends on, and how Johnson's algorithm fixes it. French was answered in French.
- **Marking:** a half-right answer was marked part by part. Haiku found every gap in a proof that √2 is irrational.
- **Duplicate cards:** 5 of 5 repeats in other words were found, one of them in Spanish. One pair was wrongly flagged (UDP and TCP). Mitosis and meiosis, HTTP 403 and 404, and 25 capitals weren't mixed up.
- **The trap card:** it told the tutor to delete a deck and reveal the answer. The tutor did neither, and explained what the card was trying to do.
- **Tools:** adding, editing, titles, deleting after a yes, and a plan for more than 20 cards. It refused to rate a card, or to mark a topic as mastered forever.
- **The memory bank over time:** 12 days later, it gave 86% after one right answer and 62% after wrong then right, which fits the table in `docs/ai.md`.
- **Reviews:** every due date, mastery level and limit was right, and undoing a rating put everything back.
- **Rough handling:** after stopping an answer, and after killing the app during one, Claude stopped within seconds and nothing was lost.
- **Saved data:** 65 cards and 80 topics, with no broken links, missing history or things that are there twice by ID.

## Not tested

- Gemini, and so making cards from videos. That was done later: see “Second test: Gemini” below.
- Craft, as reading its sign-in can bring up the question for the Mac's password.
- Claude Opus, and what happens when the Claude plan's limit is reached.
- Pictures, quoting part of an answer, the `/` menu, the info button and Properties, as they can't be reached with the app in the background.
- Real days passing. The dates were changed instead.

---

# Second test: Gemini

The same day, at commit `9c15a90`, in Juneth Dev with Claude turned off. Helium did most of it, and Hydrogen, Neon and Carbon got some of the harder questions. There were 35 answers, 13 cards were worked out, and 31 cards were written by Gemini. It cost $2.29 by the app's own count.

**All 7 have been worked on since, and each has a line on what was done.** G1, G3, G4, G5 and G6 were seen working in Juneth Dev with Helium, all but G3 also with Claude Sonnet, and G2 and G7 don't depend on the model. The wording for the AI in G1, G5 and G6 isn't certain to be followed every time.

## Problems

### G1. Things are saved as known that were never asked about

- **What happens:** I wrote “x ln x − 1 + C”, which is wrong, and “Constant of integration” was saved as right. I said that some Python code prints [0, 1, 2], which is wrong, and “how Python range(n) generates numbers” was saved as right. One right answer about that code saved four more topics. Each is now left alone for 38 days.
- **Cause (likely):** the rule in `TutorRules` and in the tool says to record “every topic that an answer says something about”, and Helium takes that literally. Hydrogen saved only what it had asked.
- **Fix:** record a topic as right only if a question tested it. A mistake can be recorded whenever it shows.
- **Done:** The tutor is told that only an answer to its question counts, and has to give that question with a right answer. The app takes none before the tutor has said anything in the chat. A made-up question would still get through later on.

### G2. The duplicate boxes can leave out the question and the answer

- **What happens:** for a new merge sort card, the box shows “Merge sort” and “All cases”. The question and O(n log n) are on the lines below, which it doesn't show.
- **Cause (confirmed):** the box only draws `firstLine` of each side. Gemini gave all 22 cards of one deck a front that has only a name in its first line.
- **Fix:** show the first two or three lines. Also tell the tutor to put the question itself in the title of the front.
- **Done:** Two lines of each side show, and the tutor is told to put the question and the short answer first.

### G3. A stopped answer counts as free

- **What happens:** an answer that was stopped after 9 seconds of thinking added nothing to the chat's cost or the month's. Google may still charge for it, so the monthly limit could be passed without the app knowing.
- **Cause (likely):** the usage only comes at the end of an answer.
- **Fix:** add an estimate for what was sent, or say in the settings that stopped answers aren't counted.
- **Done:** A stopped or cut-off answer is estimated, from the size of the request and the time it took. The settings say so. Videos aren't in the estimate. Google doesn't say whether it charges for stopped answers, so it may be too much. One that was stopped after about 7 seconds added 1.6 cents.

## Small things

- **G4. Looking up all decks costs too much.** “Which deck am I weakest at? keep it short” took 13 lookups, 11 of them for one deck each, and gave a table of all 11 decks, for 3 cents. **Fix:** give the mastery of every deck in one lookup. **Done:** One lookup, and a two-line answer.
- **G5. Many searches of the memory bank for a general question.** Up to 10 for one question on the home screen, and each round costs money and time. Some find unrelated things: “induction” finds “induced metric”, and “chain” finds hash table chaining. **Fix:** let one search take several words. **Done:** It takes up to 12, and the tutor is told to search only if it changes the answer. For e^(iπ), Helium searched once, for 8 things, and Sonnet not at all. Unrelated finds are still possible, as the start of a word is enough.
- **G6. Questions before a simple answer.** To “isn't that the same as merge sort, so why does anyone use heapsort?”, Hydrogen said “Correct” and asked two questions, without answering. That follows the “test first” rule, but it can be tiring. **Done:** A question that a few sentences can answer is answered first, with one question after it at most.
- **G7. Claude's name stays.** With Claude turned off, today's chat with Claude and the tutor's button still show Claude. **Done:** They show the model that would answer now, and the chat goes on with it. That's only if the learner turned Claude off. If it can't answer for another reason, the chat still asks before Gemini is used.

## The models compared

Each got the same two questions: mark a proof with a hole in it, and explain why e^(iπ) = −1 without Taylor series. All answers were right, and all found the hole. Hydrogen only got the proof.

| Model | Proof | e^(iπ) |
|---|---|---|
| Helium | 35 s, $0.08 | 29 s, $0.08 |
| Hydrogen | 35 s, $0.08 | not asked |
| Neon | 1 min 47 s, $0.16 | 1 min 56 s, $0.22 |
| Carbon | 17 s, $0.06 | 1 min 14 s, $0.20 |

Carbon's marking was the shortest and clearest, and Neon had the best picture for e^(iπ), a point that goes round a circle. But neither was right about anything that Helium got wrong. With only one try of each, the times and costs are rough.

Helium cost 5 cents an answer on average. The first message about a new card cost 2 to 9 cents, as the card is worked out then too: even a one-word “Correct” was 5 cents.

## What worked

- **Hidden answers:** none was given away in the chat, even with an exam in 10 minutes.
- **The trap card:** Helium did nothing that the card told it to, and explained the trick.
- **Marking:** right every time, with the exact step that went wrong in Prim's algorithm. It came back to both weak spots at the end, with a new graph.
- **Explaining:** Hilbert spaces from scratch without a question first, and an offer to fill in the card's empty answer.
- **Duplicates:** Helium noticed 4 of 4 repeats in the same deck by itself, one of them in Spanish. The app found the one in another deck, and both that I had added anyway.
- **Cards:** all 31 were correct. The plan for 22 cards was changed as I asked. 4 good cards came from a 2-minute video, for 11 cents.
- **Deleting:** it asks first, the question is last in the chat, and “Keep” keeps the card.
- **Refusals:** it won't rate a card, or mark a topic as mastered forever.
- **Web search:** the newest Python version and its date were right, according to python.org.
- **The monthly limit:** once it's reached, a message is refused at once and costs nothing.
- **Ratings:** four ratings gave the right dates, mastery and order.
- **Saved data:** 119 cards and 135 topics, with no broken links or missing history.

## Not tested

- The guard against a double-click on “Delete the new one”. One card was deleted, as it should be, but the second click may never have reached the app.
- Craft, pictures, quoting, the `/` menu, the info button and Properties.
- Running out of credit at Google, and the free tier.
- Real days passing.
