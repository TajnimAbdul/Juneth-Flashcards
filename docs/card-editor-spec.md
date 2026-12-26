# Card editor spec

Built into the app's edit mode.

**The idea:** each side of a card is a small page you write freely, line by line. Type `/` to choose what a line is. It should look and behave like Craft, scaled to fit a card.

**Where the numbers come from:** Craft 3.7.4, measured on 23 December 2026 from a test page in its plain style, and from five screen recordings for the movement. Sizes are in points. The card values were settled by eye with sliders in edit mode, which are gone now. They are in `PageStyle`.

## Please check these first

These are my choices rather than yours. Change any of them.

1. **Three heading levels, not five.** In Craft, Title, Subtitle and Heading *are* H1, H2 and H3. Typing `/h2` or `/h3` finds the last two.
2. **The title is a little bigger than Craft's** (26, not 23). A card often holds only one question, which needs more presence than a title on a long page.
3. **Both sides start with one title, and it's always at the top.** See [The title](#the-title). The first Return goes on to Body.
4. **Code has no colours at first.** Coloured code would come later.
5. **Left out for now:** numbered lists, checkboxes and tables.

## Blocks

Every line or chunk is one block. "Space" is the empty gap between a block and its neighbour. Craft's gaps are worked out from the measured text positions, so they are close estimates.

| Block | Craft size | Card size | Line height | Weight | Craft space above / below | Card space above / below |
|---|---|---|---|---|---|---|
| Title | 23 | 26 | 34 | Bold | 42 / 16 | 42 / 23 |
| Subtitle | 20 | 21 | 29 | Bold | 34 / 16 | 38 / 16 |
| Heading | 19 | 18 | 26 | Semibold | 27 / 12 | 32 / 14 |
| Strong | 17 | 16 | 24 | Semibold | 16 / 15 | 22 / 12 |
| Body | 16 | 16 | 24 | Regular | 13 / 13 | 16 / 16 |
| Bullet | 16 | 16 | 24 | Regular | 4 / 4 | 8 / 8 |
| Code block | 14 | 14 | 22 | Regular, mono | 13 / 13 | 18 / 18 |
| Equation block | – | 20 | – | Maths font | – | 18 / 18 |

- Body is the smallest text you write in, apart from code.
- The first block on a side has no space above it.
- Where a heading meets another block, the heading's own space is used.
- The text column on a card is 598 wide. Craft's was about 760. The gaps are still larger than Craft's, as a card holds much less than a page and has no need to be compact. Bullets stay closest together, and a heading is always nearer to what's under it than to what's above.

**Bullets:** a 6-point dot, with the text 27 in from the edge. Tab adds a level, up to three. The second level has a hollow dot.

**Code block:** a box with a thin border and 16 of padding. Long lines scroll sideways instead of wrapping.

**Equation block:** centred, and made smaller if it's wider than the card. While the cursor is in it, the LaTeX sits in a small code box under the drawn equation, on the card itself, and the drawing keeps up with every key. A click on the equation opens it. Craft leaves the page for a separate full-window editor instead, which breaks the flow. If the LaTeX isn't finished or has a mistake, the last good version stays, faded, and a small warning in the box says what's wrong when you point at it. Once you leave it, LaTeX that can't be drawn is shown as it is. In Craft, a half-typed equation collapsed into a row of dots.

**Separators:** a line across the page, with no text in it. There are four, with Craft's shapes:

| Separator | Shape |
|---|---|
| Extra light | Three dots in the middle, 3 across and 13 apart |
| Light | A dotted line 1 thick, with a dot every 5 |
| Regular | A line 1 thick |
| Heavy | A line 2 thick |

They have 24 of space on both sides (Craft has 21), and that wins over a heading's own space. As in Craft, they're in the text colour.

A separator has no text for the cursor to go in, so it's selected whole, with the same darker background as the block with the cursor. That happens when it's added, when it's clicked, and when the arrows come to it. Typing on one starts a new Body line below it.

## Images and videos

Both come from the clipboard. ⌘V takes an image that was copied, an image file copied in the Finder, or a link to a YouTube video with nothing else around it. They go where a separator would: in place of an empty line, or below one with text in it. Neither can be the title, nor have a Focus or Block. In a code block, a link stays text.

An image has one of three sizes. Craft has two switches for this, Auto or Large and Fill or Fit, but with Large the other makes no difference.

| Size | On the card |
|---|---|
| Fill | A band as wide as the card and half as tall, with the image cropped to fill it |
| Fit | The whole image, no taller than that band, in the middle. A small one isn't blown up. New images start like this |
| Large | The whole image at the card's full width, as tall as it needs |

- The corners are round (12), with a thin border so a white image has an edge on a white card. Craft's are nearly square.
- There's 18 of space above and below, or a heading's own space when one comes after.
- **Selecting:** a click selects the whole block, with an outline around it, as when the arrows come to it. An image then has a glass bar on it with the three sizes, which stays in sight as the card scrolls. A small image has it underneath. A right-click has them too, with Copy and Delete.
- **Keys:** as on a separator, but Backspace at the start of the line below, or Delete at the end of the one above, only selects it at first.
- **Studying:** a click on an image enlarges it over the screen. Another click, Escape or Space puts it back. A click on a video plays it in place, and turning the card over stops it.
- **Undo** after pasting a link turns the video back into text.
- **A video** shows its picture, with its title and channel below, and a button that opens it on YouTube. Craft shows the player itself all the time.

## Focus and block

These are decorations: they go on top of a Title, Subtitle, Heading, Strong, Body or Bullet, without changing its text style.

- **Focus:** a rounded bar 4 wide, with 12 between it and the text. The bar runs 3 past the text at the top and bottom.
- **Block:** a faint fill with 14 of padding at the sides and 12 at the top and bottom.
- Neighbouring lines with the same decoration join into one bar or one box.

## Inside a line

| Style | Shortcut | Typed form |
|---|---|---|
| Bold | ⌘B | `**text**` |
| Italic | ⌘I | `*text*` |
| Inline code | no shortcut | `` `text` `` |
| Inline equation | no shortcut | `$x^2$` |

Inline code sits in a small bordered pill in the mono font. An inline equation lines up with the text around it, and is drawn the moment you type the closing `$`, as in Craft. It counts as one letter, so the cursor steps over it and Backspace takes away all of it. A line with a tall one grows to fit it.

Clicking one opens its LaTeX in a small glass panel beside it. The equation in the line keeps up with every key, as long as it can be drawn. Return, Escape, Tab or a click elsewhere closes the panel, and so does moving past either end of the LaTeX with the arrow keys. All that was changed is one step to undo. An equation left empty goes away.

Dollar signs in prices stay as they are: "$5 and $6" has a space before the second one, and "US$5$" a letter before the first. Text pasted with `$x^2$` in it is drawn too, unless a number follows the last sign, and copied equations come out as `$x^2$`.

Strong and bold are different. Strong is a style for a whole line, and bold is for any words you select.

## The `/` menu

**Opening:** type `/` at the start of a line or after a space. In Craft it also opens straight after a letter, but on a card that would get in the way of "and/or" and "1/2".

**Contents, in this order:**

1. Subtitle, Heading, Strong, Body
2. Bullet
3. Code block, Equation block, then the four separators
4. Focus, Block
5. Bold, Italic, Inline code, Inline equation

It is one flat list. Craft uses submenus because it has far more commands.

**Look:** two layers, as in Craft. Outside is a 4-point ring of clear glass. Inside it is a sheet of frosted glass in the card's own colour, nearly solid, with a thin bright edge. The commands are on the sheet, in the card's text colours. It's about 245 wide with rows 32 high. It fits about eight rows, then scrolls. Each row has a small symbol and a name, and text styles are shown in their own weight.

**Place:** beside the cursor, above or below the line, wherever there is room. As the list gets shorter, it shrinks towards the line you're typing on. It may reach past the card's edge.

**Filtering:**

- Typing narrows the list at once. The best match is always selected.
- Names that start with what you typed come first, then other words people use: `eq`, `math` and `latex` find equations, `list` finds Bullet, and `quote` finds Focus. In Craft, neither `/math` nor `/equation` finds equations, because the command is called "Insert TeX Formula".
- When nothing matches, the menu closes and your text stays as typed. Deleting back to something that matches opens it again: from `/blick` to `/bl`, or from `/wrong` to `/`. After Escape, or once the cursor has gone somewhere else, it stays closed.

**Keys:** up and down move, Return or Tab chooses, Escape closes the menu and keeps the text. Choosing removes the `/` and anything typed after it.

**What choosing does:**

- A text style, bullet or decoration changes the current line. Choosing a decoration the line already has removes it.
- A code or equation block replaces an empty line, or goes below a line with text in it.
- A separator replaces an empty line, or goes below a line with text in it. At the very start of that line, it goes above. It's then selected, and no line is added under it.
- Bold and italic apply to what you type next, until you choose them again or choose Body. Body keeps the words that are already there as they are. In the title it's only offered for this, and the line stays a title. Inline code and equations open an empty one with the cursor inside.

## Keys

| Key | Where | What happens |
|---|---|---|
| Return | End of a heading | New Body line |
| Return | Middle of a line | Splits it. The second half keeps its style |
| Return | Bullet with text | New bullet |
| Return | Empty bullet | Ends the list |
| Return | Empty line with a decoration | Ends the decoration |
| Return | Code block | New line of code |
| Return | Equation block | New Body line below. An empty one turns into Body |
| ⌘Return | Code or equation block | Leaves it for a new Body line below |
| Shift-Return | Any text | New line inside the same block |
| Backspace | Start of a heading or bullet | Turns it into Body |
| Backspace | Start of a Body line | Joins it to the line above |
| Return | Separator | New Body line below |
| Backspace, Delete | Separator | Removes it. Backspace goes to the end of the line above, and Delete to the start of the one below |
| Backspace | Empty Body line under a separator | Removes the line and selects the separator |
| Backspace | Start of a Body line with text, under a separator | Removes the separator |
| Backspace | Empty code or equation block | Removes it |
| Tab, Shift-Tab | Bullet | Indents or outdents |
| Tab | Code block | Inserts four spaces |
| Up, Down | Edge of any block | Moves to the next block, keeping its place across the line |
| Escape | Menu open | Closes the menu |
| Escape | Otherwise | Finishes editing, as now |

⌘Z undoes one step at a time, and a style change is its own step. Command + shift + Z redos.

## Clicks outside the text

| Where | What happens |
|---|---|
| Top of the card, above the title | The cursor goes in the title |
| Bottom of the card, below the last line | New Body line at the bottom |
| Beside the text, level with the gap between two lines | New Body line in the gap. Between two bullets it's a bullet, and inside a Focus or Block it's part of it |
| Beside a line | The cursor goes in that line, at the end nearest the click |
| On a separator, or within 10 above or below it | Selects the separator |
| In the gap itself, between two lines | The cursor goes in the nearest one |

A line made by a click goes away again if the cursor leaves it with nothing on it, or editing ends. Pressing Return on it keeps it, and so does writing on it. Blank lines made with Return stay.

If there's already a blank line there, the cursor goes in that instead of adding another. The clickable area beside a gap reaches 6 points over the lines on either side, as gaps can be as small as 8.

## Selecting several blocks

Inside a block, any text can be selected. Once a selection leaves the block it started in, it takes whole blocks, as in Craft. They have one shade behind them, and there's no cursor.

| How | What happens |
|---|---|
| Drag from text into another block | Selects both blocks and all between them. Dragging back gives the text selection again |
| Drag beside the text | Selects every block it passes |
| Shift-click another block | Selects up to it, from the cursor or from where the selection started |
| Shift with an arrow key | Selects to the end of the block first, then block by block |
| ⌘A | All of the block, then all of the page |

Held near the top or bottom of a card that doesn't fit, a drag scrolls it. With blocks selected:

| Key | What happens |
|---|---|
| Backspace, Delete | Removes them. The title is only emptied |
| Typing or pasting | Goes in their place |
| ⌘C, ⌘X, ⌘V | Whole blocks, with their styles, also between cards. Other apps get the text |
| `/` | The menu, for all of them, with the text styles, Bullet, Focus, Block, Bold, Italic and Inline code. Code, equations, separators, images and videos stay as they are |
| ⌘B, ⌘I, Tab, Shift-Tab | For all of them |
| Up or Left, Down or Right | Puts the cursor before or after them. Return does as Down |
| Escape, or a click | Lets go of them |

Dragging the dots of one moves all of them. None of them becomes the title then.

## The title

The first line of each side is its title: the question on the front, and the answer on the back. It's always in the Title style, and no other line can be. It can have a Focus or Block, and bold, italic and inline code.

- Nothing goes above it. A click at the top of the card goes in the title.
- An empty one shows a faint "Question" or "Answer", also while studying if there's something under it.
- **Dragging:** it has no dots, so it can't be dragged. A block dropped on it becomes the title, and the old one goes under it as Body. Both keep their Focus or Block. While the block is held there, both already look that way. A bullet loses its dot. An empty title is simply replaced. Code and separators can't be a title, so they go right under it.
- **Return** at its very start empties it and leaves the old title below as Body. In the middle, what's after the cursor becomes Body.
- **Backspace** on an empty one brings the line below up to be the title, and so does Delete. Code and separators stay where they are. At the start of one with text in it, Backspace only takes off a Focus or Block.
- **Commands:** on the title, the `/` menu leaves out the text styles and Bullet, and `## ` or `- ` stay as typed. A code block or separator goes below it. On other lines, the menu leaves out Title, and `# ` stays as typed.
- **Older cards:** the first line of each side becomes its title, unless it's code or a separator, which get an empty title above them. Any other Title becomes a Subtitle.

## The block with the cursor

It, or a selected separator, has a darker shade of the card behind it, which goes with the cursor to another block at once. On a card too dark for that, it's lighter.

## Dragging blocks

- Six dots show in the margin beside the block under the pointer, or else beside the one with the cursor. Dragging them moves the block up or down the page. Dragging the text itself still selects it.
- The block stays under the pointer, with a shadow, and the others slide out of its way on the usual spring.
- Its place is the one nearest to where it's held. Letting go settles it there, as one step to undo. The cursor stays in the block it was in.
- A bar or box of its own goes along with the block. Next to others with the same one, it joins them.
- Held near the top or bottom of a card that doesn't fit, it scrolls the card.
- Clicking the dots is the same as clicking beside the line.

## Shortcuts without the menu

Typed at the start of a line: `## ` and `### ` for Subtitle and Heading, `#### ` for Strong, `- ` for a bullet, `> ` for Focus, ` ``` ` for a code block, `---` for a regular separator, and `$$` for an equation block. Pressing Backspace straight afterwards gives back the characters you typed.

## How it should feel

Fixed rules:

- A letter appears the moment its key is pressed. Nothing ever delays or animates typed text.
- The caret glides after the letter, along its line, instead of jumping. It goes straight to a new line, or to where you click.
- Starting or finishing editing doesn't move a single line. The app already keeps to this today.
- The cursor is as tall as the line it's on, and takes the deck's text colour.
- The line you're working on changes at once. Only the things around it move.
- With Reduce Motion on, changes happen at once.

### One spring for everything but the menu opening

All the other movement measured in Craft follows the same curve: a spring with no bounce and a response of 0.2 seconds. It covers most of the distance in the first 0.1 seconds, then settles gently. In SwiftUI that is `.spring(duration: 0.2, bounce: 0)`.

The `/` menu opens with a spring of its own, which bounces: a response of 0.25 seconds and a damping of 0.5, or `.spring(duration: 0.25, bounce: 0.5)`. Three openings measured frame by frame agree on this to within a hundredth of a percent of the menu's size.

| Measured in Craft | Response |
|---|---|
| Lines below sliding down after Return | 0.20 s |
| Lines below sliding down after Return in a list | 0.21 s |
| Cursor gliding to the edge when a list ends | 0.21 s |
| Page moving when a line becomes a heading | 0.21 s |
| `/` menu shrinking while filtering | 0.19 s |

The app's own animations are slower (0.34 s for the study queue). Those suit cards moving about, but typing needs this quicker one.

### What happens at each moment

| Moment | What you see |
|---|---|
| Typing, deleting, or moving with the arrow keys | The letter changes at once, and the caret glides to its new place in 0.15 s. Quick letters run together into one movement |
| `/` menu opens | Starts to appear within 0.05 s of the `/`. Fades in over 0.1 s while it springs from 95% to just under 101%, back to just under full size, and settles. The middle of the edge nearest the line stays still |
| Filtering | The names change at once. The menu's height follows on the spring, with the edge nearest the line staying still |
| Typing again before it settles | The spring carries on from where it is, without restarting |
| `/` menu closes | Fades out over 0.1 s while shrinking to about 95%, towards the middle of the edge nearest the line. No bounce |
| Line becomes a heading | The text changes size and weight in a single frame. The lines around it slide, and the menu is still fading as they do |
| Return | The new line, its bullet and the cursor are there at once. Everything below slides down to make room |
| Backspace on an empty bullet | The dot goes at once, and the cursor glides to the left edge |
| Equation, while typing | Redrawn in the same frame as the letter |
| Cursor blinking | Fades in and out, about 0.12 s each way, instead of switching |

### Different on a card

A card is centred and grows with its text, unlike a page. When a new line makes it taller, the card's edges and its text move together on the same spring, so it reads as one movement. Judge this one by eye, as Craft has nothing to copy here.

## Colours and fonts

- Every colour comes from the deck's own style, so the editor suits any deck. Focus bars use the text colour. Block fills, borders and pills use the shades the card already has for its boxes.
- The deck's typeface applies to everything except code and equations. Cards are also listed with the equations in their title drawn. The sizes above were measured in the system font, so the serif, sans and mono faces each need a check by eye.

## Cards you already have

Old cards are converted once, the first time the new version opens. A copy of the library is saved first.

| Now | Becomes |
|---|---|
| Question | Title |
| Code | Code block |
| Hint | Body |
| Answer | Title |
| Detail | Body |
| Note | Body with the Block decoration, close to how it looks today |

Mastery, due dates and the order of cards don't change. In the study queue and on deck tiles, a card goes by its short name if it has one, or else by the first line of text on its front. A card counts as blank, and is thrown away, when neither side has anything on it.

## VoiceOver

**Reading:** bullets, code, and lines in a Focus or Block say so first, with a bullet's level from the second on. The four headings are levels 1 to 4. Equations are read in words, such as "x squared" and "a over b".

**Writing:** each line says what it is. These are announced, as nothing on screen with the keyboard in it would tell:

- What the `/` menu has selected, and how many commands there are
- A line turning into something else, and bold, italic or inline code going on or off
- How many blocks are selected, copied or deleted, and which one was reached
- An equation that can't be drawn, as its panel closes

Each block has actions for what otherwise takes the pointer: Move up, Move down, Delete, an image's sizes, and editing an equation inside the line. The title can't be moved or deleted.

## Equations

They're drawn by [SwiftMath](https://github.com/mgriebling/SwiftMath), which is written in Swift and has an MIT licence, which suits this project's AGPL. Its fonts are under the SIL Open Font License and the GUST Font License, and come with both. Equations are set in Latin Modern, the usual LaTeX font.

## Order of work

1. **Cards and editor:** done. Cards are stored as blocks, and edit mode has the text styles, bullets, decorations, code, separators, inline styles and the `/` menu.
2. **Tuning:** done. The values are fixed in `PageStyle`, and the panel of sliders is gone.
3. **Equations:** done, as blocks and inside a line.
4. **Finish:** done. Several blocks can be selected, the bundled fonts have true italics, every kind of block has been checked in every typeface, and VoiceOver reads the page and can do what the pointer does.
