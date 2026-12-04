# Phase 8F: gameplay feedback and polish

- **Branch:** `claude/ui-8f-gameplay-feedback`
- **Base commit:** `c997855` ("Merge pull request #67 from Albsoldier/claude/ui-8e-menus-settings"), the head of `main` when this phase started.
- **Earlier phases:** checked in that base, not assumed. 8A (#62), 8B (#63), 8C with the restyled panels (#64), 8D (#65) and 8E (#67) are merged, and the web audio fix (#66) too. Their files are present: `hud_status`, `hud_inventory`, `hud_character`, `hud_panel`, `hud_storage`, `hud_build`, `hud_building`, `hud_army`, `hud_soldiers`, `hud_menus`. The working tree was clean.
- **Comparison switch:** `?feedbackUI=0` (natively `--feedbackUI=0`) brings back the feedback as it was. That means toasts as plain lines, the hint as a line of text, and no hit markers, numbers or direction marks.
- **Status:** nothing merged, no pull request. The work stops here for review.

---

## What the game had, and what is supported

I inspected the game before building anything:

| Feedback | Before | Supported events |
|---|---|---|
| **The player is hurt** | A red glow at the screen's edges for blows of 5 or more (8A), and the hurt sound. The player model flashes. | `_hurt(amount, cause)`. Wolves' and raiders' bites call it after armour (`wolf.bite × (1 − armour_reduction())`). |
| **An enemy is hurt** | The wolf model flashes (`wolf.hurt`), it is knocked back, and the hit sound plays. | `_attack()`: the blow lands on each wolf in reach. |
| **Blocking** | **No block action exists.** Armour takes a share of every bite. | Armour's share is a real number (`armour_reduction()`), so it is now shown. There is no block to show. |
| **Low health** | A slow red breathing at the edges below 25% (8A). | The health value, below 25%. |
| **Interaction prompts** | One line of text at the bottom ("E: chop tree"). | `_update_hint()` picks the nearest thing and its action. Its branches cover horses, the dock, boats, notes, graves and stashes, fires, places, buildings, trees, rocks, bushes and ore. |
| **Gathering** | A toast per swing ("+1 Wood", "+1 Wood", …). | `_interact()` → `world.harvest()` → `player.add_item()`. |
| **Inventory and capacity** | The pack has **no capacity**. The saddlebags have one ("The saddlebags are full (n / m)."), and so does barracks room. | Those messages, as notifications. |
| **Notifications** | `hud.toast()`: white text lines, up to six, each for 4 s, then a fade. 134 places in `main.gd` call it. | Every one of them. |
| **Audio** | Hit, hurt, swing, chop, pick, mine, eat, craft, build and a soft UI click (`audio.gd`), on the SFX bus. The Phase 6C ambience runs on its own buses. | Reused. Nothing new is recorded or synthesized, and nothing doubles. |

---

## What was implemented

Everything is on **one layer**, `hud_feedback.gd`, built on the 8D drawing base:

- It never takes the mouse.
- It draws in passes (rectangles, icons, text by font and size).
- **It only works while something is showing or moving.** With nothing to show it stops processing, with 0 redraws when idle.

`main.gd` and `hud.gd` call the layer from the game's own events, and **no number in the game changes**. The values check below shows this.

### Part 1: combat feedback

![A blow lands](perf/feedback/compare_hit.jpg)

**Hit confirmation**
- When your blow lands (`_attack`, per wolf in reach), its **damage rises off the enemy** in gold (the exact `attack_damage()`).
- A **hit marker** shows on it: four gold ticks with a dark edge so they read on snow and sand, lasting 0.22 s.
- When the enemy falls, the marker is **red and larger** (0.36 s).

![The blow that kills](perf/feedback/compare_kill.jpg)

**When you're hurt**
- The **number rises off you** in red: the damage after armour, the same value `_hurt` takes.
- A red mark at the **screen's edge points to what bit you**. `_hurt` was given an optional source position for this, and the bite passes the wolf's position; nothing is calculated from it.
- The 8A edge glow is unchanged.

**Armour** (where supported)
- With armour on, a small "armour N" and cuirass icon rises beside the damage. N is the share the armour took (`bite × armour_reduction()`), the same calculation the bite already makes.

![Bitten, with armour](perf/feedback/compare_bitten.jpg)

**Low health**
- As health first drops below 25%, a **danger notification** says what helps, using the game's own rules: "Badly hurt: eat, warm up by a fire, or use a healing salve (Q)."
- Healing needs hunger > 50, warmth > 30 and sanity > 20; a salve heals 30.
- It shows once, then not again for 30 s.
- The 8A breathing edge glow stays.

![Low health](perf/feedback/compare_low_health.jpg)

### Part 2: interaction prompts

![The prompt above the tree](perf/feedback/compare_prompt_tree.jpg)

**What it shows**
- The hint becomes a **prompt above the thing itself**: its **key** in a gold-framed badge, and its action in the title font.
- Trees, rocks, bushes and ore are marked "hold", because holding E keeps working them, as the help says.

**Where the text comes from**
- The action comes from `_update_hint()`'s own text ("E: relight fire (2 wood)" → **[E] Relight fire (2 wood)**). No action is new, and the wording is the game's.
- Messages without a key, such as "Iron ore: you need a pickaxe" or "A bare bush. Nothing grows in winter.", show as a dim prompt with no key at the same place.
- Prompts with no place in the world stay on the hint line, as before: riding, sailing, "It's dark and cold…".

**Behaviour**
- It **fades in and rises slightly** over 0.15 s when it changes.
- It has a notch pointing at the thing.
- It's clamped to the screen.
- It **disappears when nothing is in reach**: the hint is empty, a screen is open, or build mode is on.
- Buildings keep their 8D card.

![The fire](perf/feedback/compare_prompt_fire.jpg)

### Part 3: resources and items

![Gathering](perf/feedback/compare_gather.jpg)

- **Each swing:** the gain **rises off what was gathered**, with the item's icon ("+20" and the wood icon off the tree).
- **The notification adds gains up.** Three swings give **one** card, "+3 wood" (or "+60 wood" with an axe), instead of three lines.
- **The values come from the game:** the amount, the item and its name are exactly what `world.harvest()`, `_tool_bonus()` and `ITEM_NAMES` give.
- **Capacity:** the existing errors (saddlebags full, no room in the barracks, "Needs …", "A torch needs 2 wood.") become **warning cards** with a warning icon and an amber edge.
- **Loot** ("You bring down the grey wolf. +2 raw meat, 1 wolf hide") becomes a success card.

### Part 4: notifications

![Messages](perf/feedback/compare_messages.jpg)

**One card per message**, in the HUD's leather:
- a coloured edge and icon by **kind**: gain (the item's own icon), success (check), warning (amber triangle), danger (red, crossed blades), news (scroll, or the icon of the item it names);
- the game's own text.

**Repeats** within the card's life are **counted** ("A torch needs 2 wood. ×3") instead of stacking.

**Timing**
- At most **five** cards.
- Each slides in over 0.18 s, stays 4.5 s and fades over 0.8 s. The old toasts showed for 4 s, then faded.

**Where**
- The cards sit where the toasts were, and follow the 8D rule that moves them above the build palette and building card.

**Classifying the message**
- The kind is worked out from the message's words: "needs", "can't", "full" → warning; "has fallen", "raid", "purge" → danger; "you build", "joined", "saved" → success.
- That's presentation only. No message's text or timing in `main.gd` changed.

**Screens**
- While the inventory or storage screen is open, the footer message works as before (8B/8C).

### Part 5: motion

- **Notifications** slide and fade in.
- **The prompt** fades in, rising a few pixels.
- **Numbers** rise 38 px over 1.1 s, popping slightly larger for the first 0.12 s, then fading.
- **Markers** grow and fade within a fifth of a second.
- **No particles,** and nothing drawn in 3D.
- **The player isn't hidden:**
  - the numbers start above heads;
  - the markers are thin ticks and gone in a fraction of a second (the kill marker in its screenshot sits over the player's head only because the wolf was right in front of the camera, and only for 0.36 s);
  - the cards stay at the bottom left, clear of the status strip, minimap, hotbar and help panel (32 of 32 moments checked, no overlaps).
- **Slow frames:** a slow frame counts as at most 0.1 s, so on a slow device a marker still shows (more slowly) instead of vanishing before it's drawn. The native tests found this: at a few frames per second, a 0.22 s marker could expire before its first frame.

### Part 6: audio

- **Inspected:** `audio.gd` (the sound effects and the SFX and Music buses) and the Phase 6C ambience, whose buses Ambient, Weather, Water and Village feed into SFX. The bus layout from #66 makes them play in the browser.
- **Already present, so not doubled:** combat and gathering sounds play on every blow, bite and swing.
- **One addition:** **warning** notifications play the existing soft UI click (`audio.play("ui", -12 dB)`), at most twice a second. It goes through the existing audio manager on the SFX bus, so the **Sound setting mutes it**. In the browser it starts after the first key or click, like every sound in the game.
- **Nothing else:** no new audio assets, no new audio managers, no animal sounds.

---

## What isn't supported

- **Blocking:** the game has no block, parry or dodge. Armour's share of each bite is shown instead.
- **Enemy health bars:** wolves have hit points but no bar was asked for. Hit numbers and markers are shown.
- **Pack capacity errors:** the pack has no limit. The limits that exist (saddlebags, barracks room) are shown.
- **Prompts for buildings:** they keep the 8D building card, which already shows E and X with their actions.
- **Feedback for soldiers' and towers' blows:** only the player's own blows get numbers and markers, to keep the screen readable. Soldiers' and towers' blows still flash and sound as before.

---

## Files changed

| File | Change |
|---|---|
| `game/scripts/hud_feedback.gd` | **New.** Rising numbers and gains, hit markers, the edge mark, the prompt and notification cards. |
| `game/scripts/hud.gd` | The `feedbackUI` switch; the layer; `toast()` → notification cards (the old path untouched with `feedbackUI=0`); `note_kind`, `notify`, `feedback_gain`, `feedback_float`, `feedback_hit`, `feedback_hurt_from`, `feedback_prompt`; the low-health notification; the warning click. |
| `game/scripts/hud_icons.gd` | Three notification icons (check, warning, danger). |
| `game/scripts/main.gd` | Calls from existing events only: `_attack` (marker, number), `_hurt` (number, direction; new optional `from` argument, not used in any calculation), the bite (armour's share), `_interact` (gain; the old toast with `feedbackUI=0`), `_update_hint` (where the hinted thing is), the camera and audio handed to the HUD. |
| `game/tools/feedback_shots.gd` | **New.** Moments at four sizes, layout, draw calls, the values check in both modes, real keys. |
| `game/tools/smoke_test.gd` | 8F check. |
| `perf/run_feedback_test.cjs` | **New.** Browser test. |
| `perf/feedback/` | Screenshots, comparisons, measurements, smoke and browser results. |

**Untouched:**
- combat calculations, attack timing, reach and hit detection;
- movement, AI, inventory rules and item values;
- saves, networking, the backend and world generation.

---

## Test results

### Gameplay values are unchanged (`FEEDBACK_VALUES`, both modes)

The same actions were run with the new feedback and with `--feedbackUI=0`: one blow on a timber wolf, a 7-point bite, one swing at a tree.

| Value | New feedback | `--feedbackUI=0` |
|---|---|---|
| Wolf HP | 10 → 9 | 10 → 9 |
| Attack cooldown | 0.45 | 0.45 |
| Player health | 93 | 93 |
| Stamina | 94 | 94 |
| Inventory | wood 1 | wood 1 |
| Last damage | wolves | wolves |

**Identical.**

### Smoke test

| Mode | Passed | Notes |
|---|---|---|
| Default (`perf/feedback/smoke-default.txt`) | 370 | Includes the 8F check: a blow takes exactly the player's damage and shows one hit marker; a bite takes exactly its amount and shows its direction; three repeats make one warning card ×3. |
| `--feedbackUI=0` (`perf/feedback/smoke-feedbackUI0.txt`) | 370 | Includes "messages are the old toasts". |

In both modes the same **3 grass checks fail as on unchanged `main`** (shown on `3d1f8c2` in the 8D report), so they predate this phase.

The first `--feedbackUI=0` run failed the new check because of a fault in the test: the old toast list keeps at most six lines, so counting lines doesn't work. The check now looks at the newest line instead, and passes.

### Real keys (`perf/feedback/after.txt`, `FEEDBACK_INPUT`)

**8 of 8 pass:**
- the prompt shows above a tree with the key **E**, and the hint line is empty;
- E presses gather, the gain rises and the notification sums the exact amount gathered;
- walking away hides the prompt;
- Space on a wolf lowers its HP and shows **one** hit marker;
- repeats are counted;
- at most five cards;
- kinds by their words;
- low health warns **once**, not again on a quick dip and recovery.

### Layout

At 1920×1080, 1280×720, 1024×768 and 1440×900, all 8 moments are on screen with the cards overlapping nothing (32 of 32).

### Browser: Chromium, WebGL 2, software renderer (llvmpipe), not a GPU

`perf/run_feedback_test.cjs` on the web export (`?perf=1`):
- **Ran:** started the game; walked; pressed E; tried a torch without wood three times; swung; resized through 1920×1080, 1600×900, 1366×768, 1280×720, 1024×768, 1440×900 and 1680×1050.
- **New:** **0 errors**. "A torch needs 2 wood." shows as one warning card ×3, against three separate lines before (`perf/feedback/browser-new-warning.jpg`, `browser-old-warning.jpg`).
- **Old:** **0 errors**.
- **Not reached:** in the browser run the short walk from the spawn reached nothing to use, so the browser shots have no prompt or gain. Those were tested natively, with the same scripts and renderer.

### Audio

- The warning click goes through the existing `audio.play` on the SFX bus, which the Sound setting mutes. The muting itself was measured in Phase 8E.
- Browser autoplay: like every sound in the game, nothing plays until the player's first key or click.
- The click's level itself was not measured in the browser.

### What couldn't be tested

- Feedback from raiders' blows and the purge in the browser. They use the same code paths as wolves.
- Feedback on a real GPU.

---

## Performance and memory

All figures are from the **software renderer**, not a GPU.

### The layer's own draw calls

Measured by showing it and hiding it at 1280×720, using the median of three:

| Moment | Draw calls |
|---|---|
| Hit | 2 |
| Bitten | 4 |
| Gather | 3 |
| Messages | 4 |
| Prompt | 5 |

**Whole frame:** before 382–392, after 378–393, within run-to-run noise.

**Browser:**

| Measure | Before | After |
|---|---|---|
| Draw calls | 377 | 346 (different moments of rain and time of day) |
| Video memory | 61.0 MB | 61.0 MB |

The three new icons still fit in the atlas's existing rows, which is why video memory doesn't change.

### Per-frame work

- **When idle** (nothing showing): the layer **doesn't process and doesn't redraw**: `idle_processing: false`, 0 redraws in 30 frames.
- **While the prompt shows:** it redraws each frame to follow the camera. That's one small control.
- **The hint:** its target position is found by `_update_hint()`, which already ran each frame.

### Memory and download

- **Browser JS heap:** about 102 MB with the new feedback against 122 MB without. That's noise between runs, not an effect.
- **Download:** `index.pck` gzipped is **9,201,975 B**, about **+13 KB** against the 8E build (scripts and three SVG icons).

---

## Known issues and limitations

- **Grass smoke checks:** the 3 grass checks fail on unchanged `main` too, and predate 8F.
- **Message kinds come from words.** A message that doesn't use the expected words shows as plain news (the scroll icon). Nothing breaks, only its colour is neutral.
- **Kill markers right in front of the camera** briefly overlap the player's head (0.36 s).
- **Combat screenshots:** the tool holds the layer's timers for the picture, because a 0.22 s marker lasts only a few frames on the software renderer.
- **Browser prompt and gathering** were not reached by the browser run (see above); they were tested natively.

---

## How to compare

- **Browser:** add `?feedbackUI=0` to the URL.
- **Native:** pass `--feedbackUI=0` after `--`.
- **Screenshot tool:**

```bash
xvfb-run -a -s "-screen 0 1920x1200x24" godot --path last-light/game --rendering-driver opengl3 --script res://tools/feedback_shots.gd -- [--feedbackUI=0]
```
