# Commands

Every command, what it does and what you type after it.

Press **Option+Space**, type the trigger, add the input if there is one, and press
**Return**. **Shift+Return** runs it and keeps the bar open for the next command.

Triggers below are the defaults. Rename any of them in Settings, or give one more
names in the blank cap beside it (`full` beside `f`, say; separate several with spaces), and pick other
direction keys in Settings › Windows (the window triggers follow). `h` `j` `k` `l`
below stand for your left, down, up and right keys. The arrow keys always work as
well.

After a command that takes an input, a direction key adds the space for you: `d`
then `h` gives `d h`.

## Apps

| Trigger | Command | Input | What it does |
| --- | --- | --- | --- |
| `o` | Open App | an app name | Opens the app. The list shows installed apps as you type: `o saf` |
| `t` | Switch to App | an app name or window title, or a direction | Shows every window on every desktop as a picture, under its desktop. Type to narrow it by app name, window title or both: `t saf`, `t github`, `t saf docs`. Arrows, or `h` `j` `k` `l` before you type a name, move the highlight; Return goes to that window, switching desktops if needed. `t` then a direction key (no space typed) still switches to the nearest window that way: `t l` |

## Desktops and tabs

| Trigger | Command | Input | What it does |
| --- | --- | --- | --- |
| `d` | Go to Desktop | `1`–`9`, or `h` `l` as you press them | Goes to that desktop: `d 2`. Then `l` / → goes one desktop right and `h` / ← one left, as you press them, with the bar staying up. Return or Esc closes the bar. Set Settings › Commands › Desktops & Tabs to *Pick, then Return* and `h` `l` move the highlight in the desktop strip instead; Return goes there |
| `mwd` | Move Window to Desktop | `1`–`9`, `h` or `l` | Takes the front window to that desktop: `mwd 3`, `mwd h`. If it leaves part of that desktop empty, offers that space to the windows there, as after `h` |
| `mt` | Move Tab to New Window | optional: a window position | Moves the current tab out into its own window. Add a position to place it: `mt h` (left half), `mt ll`, `mt hk`, `mt f`. If the window leaves part of the screen empty, offers that space to the other windows, the one the tab came from among them |
| `nt` | New Tab | none | Opens a new tab in the front app (presses Cmd+T) |
| `ct` | Close Tab | none | Closes the current tab in the front app (presses Cmd+W) |
| `tn` | Next Tab | none | Shows the next tab in the front app (presses Cmd+Shift+]) |
| `tp` | Previous Tab | none | Shows the previous tab in the front app (presses Cmd+Shift+[) |
| `ts` | Switch Tabs | `h` `l` | Then `l` / → shows the next tab and `h` / ← the previous one, as you press them. Return or Esc closes the bar |
| `bk` | Back | none | Goes back, like a two-finger swipe right (presses Cmd+[) |
| `fw` | Forward | none | Goes forward, like a two-finger swipe left (presses Cmd+]) |

## Edit

After `cp`, `cu` or `pa`, a note at the bottom of the screen says **Copied**, **Cut** or **Pasted**. Copied and Cut show only if the clipboard changed, so with nothing selected there's no note.

| Trigger | Command | Input | What it does |
| --- | --- | --- | --- |
| `cp` | Copy | optional: `h`, `l`, `j` / `k`, or `a` | Copies the selection in the front app (presses Cmd+C). `cp h` copies from the cursor back to the start of the word, `cp l` on to its end (so from the middle of "complicated", only part of it), `cp j` or `cp k` the whole line it's in, `cp a` everything. The text isn't left highlighted: the cursor ends up where it was, or at the end of the line |
| `cu` | Cut | optional: `h`, `l`, `j` / `k`, or `a` | Cuts the selection in the front app (presses Cmd+X). `cu h`, `cu l`, `cu j` and `cu a` cut the word before, the word after, the line, or everything, like `cp` |
| `cpw` | Copy Whole Word | `h` or `l` | Copies the whole word the cursor is in, even from its middle. Just after a word, `cpw h` takes it; just before one, `cpw l` |
| `cuw` | Cut Whole Word | `h` or `l` | Cuts the whole word, like `cpw` |
| `ds` | Deselect | optional: `h` or `l` | Drops the highlight, leaving the cursor at the end of what was selected (presses →). `ds h` leaves it at the start (presses ←) |
| `ls` | Start of Line | none | Puts the cursor at the start of its line (presses Cmd+←) |
| `le` | End of Line | none | Puts the cursor at the end of its line (presses Cmd+→) |
| `pa` | Paste | none | Pastes in the front app (presses Cmd+V) |
| `u` | Undo | none | Undoes in the front app (presses Cmd+Z) |
| `rd` | Redo | none | Redoes in the front app (presses Shift+Cmd+Z) |
| `sa` | Select All | none | Selects everything in the front app (presses Cmd+A) |
| `se` | Select | `h`, `l`, `j` / `k`, as you press them | Selects as each key is pressed, no Return needed: `h` the word before the cursor, `l` the word after, and each more `h` or `l` adds a word that way: `se lll` selects three words. `j` or `k` selects the whole line the cursor is in. **Return** or **Esc** closes the bar |

## Sound

While you type `vol`, the bar shows the current volume of the output device, or of the app once you type its name. After a change, a note at the bottom of the screen shows the new volume, mute or output.

| Trigger | Command | Input | What it does |
| --- | --- | --- | --- |
| `vol` | Volume | `set 0-100`, `j` `k`, `m`, or `out` | `vol set 50` sets the volume to 50%. After `vol `, `j` lowers it 5% and `k` raises it 5% as you press them (keys can be changed in Settings › Sound), no Return needed; Return or Esc closes the bar. `vol m` mutes or unmutes. `vol out` lists the output devices, with the one in use marked **Current**; pick one with Return, or type it: `vol out airpods` |
| `vol <app>` | Volume for one app | an app name, then any of the above | The same, for one running app only. As you type its name, the running apps that start with it are listed; Return fills in the highlighted one; after `vol safari `, `j` `k` change Safari's volume as you press them. To name an app starting with j or k, type its first letter in capitals: `vol Kindle`. `vol safari set 30`, `vol spotify j`, `vol music m`, `vol chrome out airpods`. Names with spaces work: `vol google chrome set 30`. Needs macOS 14.2 and, the first time, System Audio Recording permission. The app must be playing sound; a browser tab that starts playing afterwards isn't included until you run it again. The app's own sound is replaced by Normalcy's until Normalcy quits |
| `pp` | Play / Pause | none | Plays or pauses whatever is playing (Music, Spotify, a video in a browser), like the ⏯ key |
| `nx` `pv` | Next / Previous Track | none | Next or previous track, like the ⏭ / ⏮ keys |
| `ff` `rw` | Forward / Back 10s | none | Skips 10 seconds forward or back in whatever is playing |

## Window position

These take no input.

When a command leaves part of the screen empty, the bar opens in that space, headed by its name, such as **Fill Right Half**, and lists the other windows on this desktop, each window of an app on its own. The highlighted one shows faintly where it would go. Type to narrow the list by app name, window title or both (`saf docs`), pick one with Return, or press **Esc** to skip (with a name typed, Esc clears it first). With only one window listed, `h` `j` `k` `l` are typed as its name.

| Trigger | Command | What it does |
| --- | --- | --- |
| `h` `l` `k` `j` | Left, Right, Top, Bottom Half | Fills that half of the screen, then, unless a window is already there, lists the other windows on this desktop: pick one to fill the other half, or **Esc** to skip |
| `hh` `jk` `ll` | Left, Center, Right Third | Fills that third, then offers each empty third in turn, the far side first: pick a window for it, or **Esc** to stop |
| `hl` `lh` | Left, Right Two Thirds | Fills two thirds of the screen, then offers the third left over |
| `hk` `lk` `hj` `lj` | Top Left, Top Right, Bottom Left, Bottom Right Quarter | Fills that quarter, then offers each empty quarter in turn: pick a window for it, or **Esc** to stop. Either order works: `kh` = `hk` |
| `f` | Fill Screen | Fills the screen |
| `c` | Center | Puts the window in the middle, 70% wide and 80% tall |

## Window size

| Trigger | Command | Input | What it does |
| --- | --- | --- | --- |
| `+` | Make Bigger | none | Grows the window around its center, 10% by default |
| `-` | Make Smaller | none | Shrinks it the same way |
| `re` | Resize by Direction | one or more directions | Moves the window's free edge that way, one step per key: `re ll`. The free edge is the right or bottom edge, or the left or top edge of a window against the right or bottom of the screen. A full-screen window gives up the edge on the side you type away from. The window beside it makes room. With none there and a quarter of the screen or more left, offers that space to the other windows |

Step sizes for `+` `-` and `re` are in Settings › Windows.

## Scroll

| Trigger | Command | Input | What it does |
| --- | --- | --- | --- |
| `s` | Scroll | directions, as you press them | Scrolls the front window as each key is pressed, no Return needed. Hold a key to keep going. **Esc** stops |
| `ar` | Arrow Keys | directions, as you press them | Presses the left, down, up or right arrow key in the front app as each key is pressed, no Return needed: `ar jjj` moves down three. **Return** or **Esc** closes the bar |

## Pointer

Both modes move the pointer as you press keys, with no Return needed. Uppercase
`H` `J` `K` `L` nudge it 10 points. Then:

- **Return** clicks where the pointer is.
- `r` then **Return** right-clicks.
- `2` then **Return** double-clicks.
- **Shift+Return** clicks and keeps the mode ready for the next move.

| Trigger | Command | Input | What it does |
| --- | --- | --- | --- |
| `mo` | Pointer by Halves | directions | Each key keeps that half of what's left of the screen and puts the pointer in its middle, so a few keys reach any spot. A box shows the area left. **Space** starts over with the pointer centered |
| `ms` | Pointer by Steps | directions | Each key moves the pointer one step, 50 points by default |
| `cl` | Click by Label | a label | Puts a letter label on every button, link, field and row in the front window. Type a label and it clicks there, no Return needed: `cl a`, `cl sd`. `r` first right-clicks, `2` first double-clicks: `cl ra` |

The step size, whether `mo` shows its box, and the pointer's own direction keys (say I J K L, while windows keep H J K L) are in Settings › Commands › Pointer.

## App shortcuts

Your own commands, made in Settings › App Shortcuts. Each one presses a shortcut in one
app, and is in the bar only while that app is in front. For example, in Ghostty, `cp`
presses Ctrl+C to stop the running process. If one matches a built-in trigger, it wins
in that app.

## Other

| Trigger | Command | What it does |
| --- | --- | --- |
| `set` | Settings | Opens Settings |

## Keys in the bar

| Key | What it does |
| --- | --- |
| **Return** | Runs the command, or fills in the highlighted one's trigger when it needs input |
| **Shift+Return** | Runs it and keeps the bar open. In `s`, `re` or `cl` with nothing left to run, it ends that command instead, leaving the bar empty: no need to reach for Esc. After a slip it can't run, like `ar i` or `d 0`, it beeps and empties the bar too |
| **Tab** / **Shift+Tab**, **Ctrl+N** / **Ctrl+P** | Move the highlight in the list |
| **Esc** | Clears what's typed, then closes the bar |
| **Ctrl+W** | Deletes the last word |
| **Ctrl+U** | Deletes everything typed |
