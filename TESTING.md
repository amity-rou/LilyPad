# LilyPad 1.0.0-beta.1 test checklist

Feature freeze is on: from here we only fix bugs. The code passes 399 automated checks in a simulated WoW
environment (protocol, multi-part notes, editing, permissions, saved-data repair, every window and button, the tour),
but **none of it has run in the real client yet**. Mouse hit-testing, fonts and textures in particular can only be
checked in game.

For anything that fails note: what you did, what you expected, what happened, the text of any Lua error
(BugSack/BugGrabber helps), and the output of `/lp status`.

## 0. Quick sanity pass (do these first)
- [ ] Fully restart the game once. The `Bindings.xml` warnings should be gone (it is no longer in the TOC).
- [ ] **+ New note** and **Settings** in the notes window header now respond to clicks.
- [ ] Open Settings and the notes window, drag them over each other: the one you click comes to the front and nothing bleeds through.
- [ ] New installs have alerts **off**. `/lp toast` (and the Preview button) still shows a sample card.
- [ ] No frog art anywhere: logo, minimap button, map button, alert card, empty list, tooltip header are all lily pads / lotus.

## 1. First-run tour
- [ ] On a brand-new profile (delete `WTF/.../SavedVariables/LilyPad.lua`) a welcome card appears ~10 s after login.
- [ ] Skip works at any step; Esc also skips. The windows the tour opened are closed again.
- [ ] Walk all 15 steps: the pulsing pink highlight sits on what each step describes, the card never covers it, and only one window is open at a time.
- [ ] The toggles inside the tour (minimap button, pins, tooltips, badges, alerts, chat, sounds, login greeting) really change the setting.
- [ ] "Preview an alert" shows a card. Back/Next/Finish behave.
- [ ] Settings has a Replay the tour button; `/lp tour` replays too. After finishing or skipping it does not start again on the next login.

## 2. Does it load? (one account)
- [ ] Add-on appears and loads without an "out of date" warning (the TOC targets WoW Forever, interface 16001).
- [ ] `/lp` opens the window; lily logo, Poppins title and pond-green colours look right (no green squares or missing textures).
- [ ] Minimap button shows the lily logo; left-click opens, right-click opens settings, dragging moves it.
- [ ] Settings: every checkbox, slider and modifier button responds; Reset to defaults works.
- [ ] `/reload` keeps your settings and notes.

## 3. Writing notes (one account)
- [ ] Quick bar: type, press Enter, note appears in the list. With a target it says "About: <target>".
- [ ] + New note: each of the four types saves (Place with "My location", Place with "Pick on the map", NPC / Player, Item with a shift-clicked link, General).
- [ ] Enter saves, Esc closes. The counter and "sent in N parts" hint look sensible.
- [ ] A 400-character note saves. Paste text with accents / non-English letters.
- [ ] Edit your own note: text changes, "(edited)" appears. Delete asks for confirmation.
- [ ] Right-click a player/NPC portrait or unit frame: "Add LilyPad note" appears and works.

## 4. Map and world
- [ ] Pins show on the right spot; zooming and changing maps keeps them in place; pin size slider works. Your own pins are lotus flowers, others' are plain lily pads.
- [ ] Ctrl+click the world map: dialog opens; a drag-pan does NOT open it.
- [ ] Ctrl+click the minimap drops a pin close to where you clicked (try outdoors, indoors, minimap rotation on/off).
- [ ] "Pick on the map" banner appears; left-click places, right-click cancels, closing the map cancels.
- [ ] With alerts on: walking near a pin shows a card; clicking the card opens the note.
- [ ] Notes show in unit and item tooltips; badges appear on nameplates, target frame and bags.

## 5. Two accounts in the same guild (the important part)
- [ ] A writes a note: B sees it within a few seconds, labelled with A as author (no "via").
- [ ] A writes a 300-400 character note: B receives the full text.
- [ ] A edits it: B's copy updates and shows "(edited)".
- [ ] B tries to edit A's note: no Edit button. B deletes own note: A sees it vanish.
- [ ] An officer deletes a member's note: it disappears for everyone.
- [ ] A logs off, B writes/edits/deletes, A logs back in: A catches up within ~10 s (deletions need two online members or an officer to relay them).
- [ ] B `/lp ignore A`: A's notes disappear for B only. `/lp unignore A` brings them back.
- [ ] Both in combat or during an encounter: nothing errors; messages arrive afterwards.
- [ ] On a trial account: LilyPad tells you once that sending isn't possible and doesn't error.

## 6. Things I could not check outside the game
- [ ] Poppins loads (if titles look like a normal game font, the font path or interface number is the issue).
- [ ] Multi-line text box: Enter saves instead of adding a line.
- [ ] Key bindings: capture, clear, the "already bound" confirmation, and the LilyPad section in the game's key bindings screen.
- [ ] Esc closes every open LilyPad window at once. Tell me if that's annoying.
- [ ] No Lua errors on login, zone change, mouseover, looting, opening bags, opening the map.
- [ ] `/lp status` numbers look right.

## Known limits (not bugs)
- Author names can't be proven; a note posted by someone other than its claimed author is labelled "(via name)".
- Two members must relay a deletion/edit made while you were offline, unless an officer relays it.
- LilyPad can't read GuildNotes' data unless both add-ons are enabled for the migration login.
