# Phase 16C: NPC dialogue

**Branch:** `claude/npc-dialogue-16c`, from `main` at `bf5e135` ("Merge pull request #88 …").

**Comparison switch:** `?dialogue=0` (natively `--dialogue=0`): nobody to talk to, exactly as before. Cottages open the village panel and shrines their dialog. The saved dialogue memory is kept as it is.

Nothing is merged and there's no pull request. The work stops here for review.

---

## 1. Audit

Checked in `main`, not assumed.

| Area | What exists | Status |
|---|---|---|
| **Phase 16A** (main storyline) | `story.gd`: premise, history, 5 factions, 5 characters, chapters I–VI as 12C main quests | **Merged** (PR #88). Reused. |
| **Phase 16B** (side quests) | No branch, PR or code in the repository | **Not present.** Nothing to integrate. The side quests are 12C's eight. |
| **12C quests** | Main and side quests, offers, turn-ins (deliver, report), failure, claims | Reused for every quest action |
| **12A, 12E** | Experience (one-off keys), the reward ledger | Untouched: claims stay in the Quest log |
| **NPCs** | **Settlers:** named, routines, request side quests. **Soldiers:** named, ranked, kills. **Raiders and raider chiefs** (hostile). **Shrines.** Other players' **traces** (notes, stashes). | Settlers and soldiers can now be talked to |
| **Existing interactions** | **Cottage (E):** village panel (Ask, Hand over, Report). **Shrines (E):** a dialog with "Ask for guidance". **Soldiers:** the army panel and orders. **Traces:** read. | **All unchanged.** Conversations are added beside them. |
| **Dialogue** | None: only `hud.open_dialog`, a one-off modal with buttons | New system (below) |
| **Factions** | Data only (16A); no reputation or relations | Used as topics of conversation. No reputation, morality or relationship system was invented. |
| **Multiplayer** | Per-player saves; islands shared by seed; traces only. No live shared world. | See section 6 |

---

## 2. Dialogue architecture

```
dialogue.gd           the runner (a conversation: a graph of nodes) + the memory (saved)
dialogue_content.gd   what NPCs say: tables of lines, by role, time, chapter, faction
hud_dialogue.gd       the panel: speaker, portrait, text, numbered answers
main.gd (_talk_*)     who you can talk to, each NPC's conversation built from the game's
                      state, the answers' actions carried out through 12C, the portrait camera
```

**A conversation** (`Dialogue.conversation(nodes, start, key)`) is a graph built for one NPC when you speak to them.
- **A node:** `{speaker, role, text, choices: [{text, to, do, note, enabled}], to}`.
- **Answers:** a node with no choices offers "Continue" (or "Goodbye" at the end). `choose(i)` returns the answer and moves on, and an index out of range changes nothing.
- **Actions:** an answer's `do` is an action main.gd carries out through the game's own systems:
  - `accept:<quest>` → 12C `quests.start` (as the offer dialog does);
  - `decline:<quest>`;
  - `turnin:<quest>` → 12C `turn_in`, deliver or report.
- **After an action** the conversation is rebuilt from the new state (what's left to say has changed), at the node the answer led to.

**Adding an NPC:**
1. Add a builder `_talk_<kind>(npc) -> nodes`.
2. Add its lines to `dialogue_content.gd`.
3. Allow it in `_talk_candidate`.

The runner, panel, memory and actions are shared. 16E's faction dialogue is a new set of topic tables and conditions over the same runner (see `FACTION_TALK`).

**Memory (saved, per player):**
- **`met`:** NPC → the day you first spoke (the first-meeting line is said once).
- **`heard`:** line variants already said. New ones come first, then the same one for the same NPC, so people don't repeat themselves at random. At most 400.
- **`declined`:** request → the day you turned it down. They ask again the next day.

**No reputation:** the memory is the only "choice" state. Choices with real consequences go through 12C.

---

## 2a. Voices (added after the first review)

Each line an NPC says in a conversation is **spoken** as it appears. The line and the conversation stay on screen, so the voice adds to the text rather than replacing it.

- **Spoken (default):**
  - **The voices:** the device's own text-to-speech voices, through Godot's `DisplayServer` TTS: in a browser, the Web Speech API's voices (Chrome, Edge, Safari and Firefox each have their own); on a desktop, the system's.
  - **Turned on:** `audio/general/text_to_speech` in `project.godot`.
  - **Each NPC keeps one voice:** picked from English voices by their name, with its own pitch (0.73–1.15) and pace (0.95–1.1). Soldiers are a little lower and steadier, so the same person always sounds the same.
  - **No files:** no recordings, voice files or downloads, so no licences.
  - **The text read** has its quotation marks and "…" smoothed out.
- **Murmur:** a soft made-up murmur in the speaker's own pitch, a syllable for about every three letters.
  - **Made in the game:** a voiced buzz through a vowel's two formants, with an envelope, through one `AudioStreamGenerator`.
  - **When:** where the device has **no** voices (some browsers, headless ones, Linux without speech-dispatcher), or with the setting "Voice style: Murmur".
  - **In a browser** its player streams rather than samples: the web build's default sample playback can't play a sound made as it plays.
- **When:**
  - each new line once. Redrawing the panel (hovering, resizing) doesn't say it again;
  - a new line interrupts the last;
  - it stops when the conversation ends (Goodbye, Esc, ×, the NPC gone).
- **Settings** (Esc → Settings → Sound): **Voices** (on/off) and **Voice style** (Spoken / Murmur), kept in `settings.cfg`. With **Sound effects** off, voices are off too.
- **Comparison switch:** `?voice=0` (natively `--voice=0`) means no voices at all, as before.
- **Files:** `game/scripts/voice.gd` (new); `main.gd` (says each new line, stops at the end, the settings rows); `project.godot` (TTS on).

**Tested:**
- **Dialogue test, check 13** (`lines_are_voiced_once_and_stop`):
  - a line voiced when shown, not again when the panel is shown again;
  - the next line voiced, the voice stopped at the end;
  - silent with the Voices setting off and with sound effects off.
- **Dialogue test with `--voice=0`:** silent (`voice_off_switch_silent`).
- **Results:** dialogue test 13/13 with voices, 13/13 with `--voice=0`, 1/1 with `--dialogue=0`. Smoke test 396/396 with voices and with `--voice=0`.
- **In the browser** (`perf/npc_dialogue/browser/voice/`):
  - the conversation test passed, using the murmur (headless Chromium has **0** speech voices);
  - it generated 26 murmur syllables over its three lines (`TALK_VOICE_SYLLABLES 26`);
  - no console errors beyond the 404 and the existing settler-model errors;
  - `?voice=0` loads with only the 404.
- **Fixed while testing:** I'd first put the voice setup inside the ambience's setup by mistake. On a first visit (no settings file) the ambience then never started. Caught by the browser test, and fixed.

**Not tested here:**
- **Real speech:** this container and headless Chromium have no speech voices, so the **spoken** voices couldn't be heard or checked. Only that the game falls back to the murmur when there are none.
- **The real murmur:** the browser can't play audio aloud here. The test shows the murmur's syllables are made, not how it sounds.

Please try both in a desktop browser.

## 3. NPCs supported

| NPC | Who | What they talk about |
|---|---|---|
| **Settlers** | every settler (named, 10C) | **Greeting:** a first-meeting line, then by **time of day** (morning, day, evening, night). **"How is the village?"** from the real state: hungry (food in the chests), winter, ripe fields, too few walls, crowded (beds), or all well. **Their request** (12C): offered, explained, accepted, declined; **handed over** or **reported back**. **"What do you know about…"**: the Keepers, the Red Sail, the Island Company, the wolves and the dark. |
| **The Steward** (16A: your first settler) | the first living settler | All of the above, plus **"What's on your mind?"**: the chapter under way (prologue, I–VI, done) |
| **Soldiers** | every soldier | **Greeting** by rank (recruit, veteran, elite and hero), **wounds** (under half health) and **inspiration** (a centurion near). **"How are you holding up?"** with their real kill count. The factions. |
| **The captain** (16A: your highest-ranked soldier) | the best soldier | All of the above, plus **"What's your advice, captain?"**: the chapter under way |

**Not talked to:**
- **Raiders and raider chiefs:** hostile, and the game has no parley.
- **Shrines:** they keep their dialog and "Ask for guidance".
- **Traces:** other players' notes.

**Faction knowledge follows the story:**
- **The rule:** each faction topic has entries keyed by the 16A chapter that must be **over** for it to be known.
- **For example:** before chapter IV ends, the Red Sail are "wreckers; nobody says who leads them". After it, "Hask Varrow. The ledger names him". After the finale, "The Red Sail turned away".
- **Shared knowledge:** settlers and soldiers know the same things.

**Presence:**
- **Facing:** the NPC turns to face you and keeps its idle animation while you talk. You turn to face them.
- **No AI changes:** the NPC's AI isn't touched. The game waits while the panel is open, as for any panel, and the conversation only turns and animates the one NPC.

---

## 4. Example conversation branches

**A settler with a request (12C's "Firewood for the Hearth"):**
```
Elowen (settler): "Elowen. I lived in the caves after the watchtowers burned. A roof and a hearth again... thank you."
  1. Is there anything I can do for you?          [A request]
  2. How is the village?
  3. What do you know about...
  4. Goodbye.
→ 1  Elowen: "I didn't want to ask, but...
              Elowen shivers by an empty hearth: "Wood for the winter, before the frost comes. Forty logs would do.""
  1. I'll do it.                    [Accept: Firewood for the Hearth]  → 12C start → "Thank you. Truly."
  2. What would it take?            → "Gather wood; then Bring it to Elowen. I'd give you 40 experience, 2 bread for it."
  3. Not now.                       [Ask again tomorrow]               → "Another time, then." (ends)
```

**Later, at the delivery stage:**
```
Elowen: "Oh, it's you. Good."
  1. Here's the wood you asked for (40).   [Hand over (quest)]   (greyed, "You have 10", if short)
→ 1  12C turn_in (40 wood taken) → quest done → "Just what we needed."
     (the reward is claimed in the Quest log, once)
```

**A report back (12C's "Lost Cargo"):**
`About Lost Cargo: here's what I found.` [Report back (quest)] → quest done → "Gone, then. At least I know."

**The Steward, chapter IV:**
- "What's on your mind?" → "The keeper's ledger? She wrote everything down. If it names who's behind the wreckers, we have to know."
- "What do you know about… → About the Red Sail." → "Wreckers. They light fires on the rocks…" (Varrow is named only once chapter IV is over).

**The captain, chapter VI:** "What's your advice, captain?" → "Every man on the walls tonight. If the Red Sail wants the light, they'll pay for every step."

**A soldier:**
- **Greeting:** "Seen enough to know a raider's feint." For a wounded soldier: "Bleeding a bit. Nothing a night's rest won't mend."
- **"How are you holding up?":** "%d wolves and raiders down", with their real count.

---

## 5. Quest integration

All quest actions go through 12C; there's no second quest system:
- **Offer:** `_settler_offer` (12C's choice of request).
- **Accept:** `_accept_quest`, factored out of 12C's offer dialog so both use the same code.
- **Hand over and report:** `_quest_turn_in`.
- **Claims:** they stay in the Quest log (12B/12C/12E's single place to claim), so a reward can't be claimed from two places.

**Duplicates refused:**
- **Accepting twice:** once accepted, the settler no longer offers it. A second `start` is refused by 12C ("You're already on it.").
- **Handing over:** only at the stage that asks for it, only with enough items (the answer is greyed otherwise), and the items are taken once.
- **Claiming:** once (12C/12A; "Already claimed.").

**Declined requests:** a declined request isn't offered again that day. Its quest state is untouched; it stays available.

**The village panel still works:** Ask, Hand over and Report there are unchanged.

---

## 6. Saves and multiplayer

- **Saved:** `"dialogue": {"v", "met", "heard", "declined"}` (a few KB at most: `heard` is capped at 400 keys). Quest progress made in conversation is 12C's `"quests"`, saved as always.
- **Old saves (no `"dialogue"`):** you've met nobody, and everyone says their first-meeting line once.
- **Tampered saves:** wrong types, negative days and overlong keys are dropped (`Dialogue.from_dict`).
- **Personal and shared:**
  - **Everything in a conversation is personal:** whom you've met, what you've heard, the requests you turned down, and the quests you took. All of it is in your own save under your own account.
  - **The island's places and people are the seed's.** Your settlers and soldiers are your own: there's no shared live world, so no shared story decision to synchronise. Phase 16E can add shared decisions to the same memory if a shared world comes.
- **Authoritative checks:**
  - The only consequences with weight are quest starts, turn-ins and claims. They're 12C's, checked by the server as before: quests known, stages in range, claims only for quests done, experience only with a claim.
  - The dialogue memory carries no reward, so the server needn't check it. A tampered memory can only make someone greet you as a stranger.

---

## 7. Tests

All run in this session. Logs are in `perf/npc_dialogue/logs/` (`all_tests.txt`, logs in `tests/`).

| Test | Result |
|---|---|
| **Dialogue test** (`tools/dialogue_test.gd`, new) | **12/12** (1/1 with `--dialogue=0`). Rerun after the final changes: 12/12. |
| 16A story, 14E production, 14D wall-walk and defences, 14C upgrades, 14B walk-in, 14A building | 11/11, 5/5, 12/12, 10/10, 43/43, 103/103, 21/21 (all their `=0` runs pass too) |
| 12C quests, 12B objectives, 12A progression, 12E rewards, 12D unlocks | 44/44, 38/38, 61/61, 29/29, 44/44 |
| Smoke test, 14 settings (default, `--dialogue=0`, `--story=0`, `--production=0`, `--wallWalk=0`, `--defences=0`, `--upgrades=0`, `--enterable=0`, `--buildSystem=0`, `--rewards=0`, `--unlockables=0`, `--quests=0`, `--objectives=0`, `--progression=0`) | **396/396 in every setting**; the default rerun after the final changes: 396/396 |
| Server (`npm test`) | 42/42 (no server change) |
| **Browser conversation** (`perf/run_dialogue_test.cjs`, new, `?talktest=1`) | **passed** (details below) |
| Browser: 14C upgrade, 14B walk-in, 14A build mode with `?dialogue=0` | all passed |

**The browser conversation test:**
- **Keys:** E opens it (`TALK_OPEN Wenna 5`), "2" opens "How is the village?" (`TALK_AT village`), Space goes back (`TALK_AT hub`), and Esc ends it (`TALK_CLOSED`).
- **Resizing:** mid-conversation it resizes to an 844×390 phone and a 768×1024 tablet.
- **Console errors:** besides the usual `wasm-gz.js` 404, it logs 8 `Parameter "material" is null` renderer errors, written with their source lines as 16 lines. The same errors appear in **16A's** native screenshot run of a village with settlers (48 there), so they come from the existing settler model, not from dialogue.

**What the dialogue test covers:**
- **Runner:** lines, Continue and Goodbye, an answer out of range ignored; new variants first, then the same one.
- **Talking:**
  - E in front of a settler opens a conversation, the game waits, and the first meeting is remembered;
  - Goodbye closes it and the game goes on;
  - the second time, a time-of-day greeting;
  - **a cottage nearer than the settler keeps its own E** (the village panel opens, no conversation).
- **Every branch:** every node of a settler's (11), the steward's (12), a soldier's (7) and the captain's (8) conversation reached from the start. Every answer leads to a node or ends it, with no empty lines or leftover tags.
- **Quests:**
  - a request offered, declined (not offered again today), asked again the next day, explained, accepted once (not offered again, a second accept refused);
  - wood handed over: refused short, then taken once (55 → 15) and not offered again;
  - the reward claimed once, refused again;
  - a report back completing Lost Cargo.
- **Story:** the steward speaks of the ledger in chapter IV; the Red Sail are named Varrow only once chapter IV is over.
- **Interruptions:** Esc ends it; a soldier dying mid-conversation ends it, and the game is no longer waiting.
- **Saves:** met, heard and declined saved and loaded; a save from before 16C starts fresh; tampered memory repaired.
- **`--dialogue=0`:** nobody to talk to, and E at a settler does nothing new.

**Fixed while testing:**
- **The portrait camera:** it first sat straight in front of the NPC, inside you when you stand close. It now frames them three-quarters on.
- **The browser test settler:**
  - she was added to the village twice;
  - she was spawned with 1 health instead of full;
  - her home was the spot she stood on, and a settler at home is indoors and unseen.
- **16A's story test:** it also added its test settlers to the village twice. It still passes 11/11.

---

## 8. Performance

**While not talking, the system costs nothing per frame:** E checks for someone to talk to, and the hint looks for the nearest settler or soldier in front of you, as the other hints do.

**While talking:**
- **The panel** draws in a few batches (hud_draw.gd's passes).
- **The portrait** is a 232×264 view of the same world, with no second model and no shadow atlas of its own.
- **The game is paused,** as for any panel.

**Browser benchmark:**
- Chromium, WebGL 2 through ANGLE on llvmpipe: **a software renderer, not a GPU**.
- 16C and `main` (`bf5e135`) were each run three times, interleaved. The benchmark doesn't talk.
- It ran on the first export. The later changes (portrait angle, browser test setup) don't run outside a conversation.

| Scene | 16C: mean [range] ms | `main` | Draw calls (16C / main) | Video memory MB (16C / main) |
|---|---|---|---|---|
| empty_area | 831 [779–910] | 858 [818–895] | 315 / 312 | 50.8 / 50.8 |
| forest | 1254 [1204–1339] | 1355 [1254–1538] | 345 / 344 | 50.6 / 50.6 |
| diag_forest_no_sun_shadows | 572 [550–600] | 579 [541–608] | 164 / 164 | 50.6 / 50.6 |
| diag_forest_no_props | 311 [302–317] | 305 [288–316] | 87 / 87 | 50.6 / 50.6 |
| village | 809 [757–892] | 805 [801–808] | 571 / 568 | 58.7 / 58.7 |
| village_10_soldiers | 656 [627–700] | 676 [630–719] | 585 / 584 | 64.6 / 64.6 |
| village_30_soldiers | 788 [760–820] | 772 [689–821] | 616 / 617 | 70.3 / 70.3 |
| night_village_30_soldiers | 812 [801–819] | 782 [754–828] | 695 / 694 | 70.4 / 70.4 |
| area_transitions | 973 [934–1035] | 972 [949–1013] | 312 / 313 | 60.0 / 60.0 |

**Reading:**
- **Draw calls:** within 3 of `main` in every scene.
- **Video memory:** unchanged.
- **Frame times:** overlap in every scene.
- **Download:** `index.pck` 11,597,408 bytes against 11,573,616 on `main` (**+24 KB**: the lines and the panel).

---

## 9. Screenshots

In `perf/npc_dialogue/shots/`, software renderer:
- **`talk_hint.jpg`:** "E: talk to Elowen" over a settler.
- **`settler_first.jpg`** (and `_typing`, `_1920x1080`, `_844x390`): a first meeting, with the live portrait, name and role, text and numbered answers. "A request" is noted beside the first answer.
- **`settler_offer.jpg`:** the request, with what each answer does ("Accept: Firewood for the Hearth", "Ask again tomorrow").
- **`settler_handover.jpg`:** "Here's the wood you asked for (40)" with "Hand over (quest)".
- **`steward_story.jpg`:** the steward on the chapter under way.
- **`ask_factions.jpg`:** "What do you want to know?" with the four factions.
- **`captain_advice.jpg`:** the captain (elite, your captain).
- **Browser:** `perf/npc_dialogue/browser/browser-talk-*.jpg`: the conversation in Chromium at 1280×720, a landscape phone and an upright tablet, and closed.

---

## 10. Files changed

**New:**
- `game/scripts/dialogue.gd`
- `game/scripts/dialogue_content.gd`
- `game/scripts/hud_dialogue.gd`
- `game/tools/dialogue_test.gd`
- `game/tools/dialogue_shots.gd`
- `perf/run_dialogue_test.cjs`

**Changed:**
- **`game/scripts/main.gd`:**
  - the switch and memory (saved and loaded);
  - E to talk (after the horse, before buildings, unless a building is nearer), and the "E: talk to …" hint;
  - the conversation builders (settler, steward, soldier, captain), the actions (through 12C), the portrait camera;
  - `_accept_quest` / `_offer_place`, factored out of 12C's offer dialog;
  - the browser test mode `?talktest=1`.
- **`game/scripts/hud.gd`:** `talk()`, `close_talk()`, `is_talk_open()`; the conversation counts as a panel (the game waits) and takes its keys.
- **`game/tools/story_test.gd`:** see section 7.

**Not changed:**
- NPC AI (settler routines, soldier and raider AI);
- player movement, combat, world generation;
- quests, rewards and progression rules;
- the village panel, shrine dialogs, the army panel;
- the server, networking and Turso.

---

## 11. Known limitations

- **Who you can talk to:** only settlers and soldiers. Raiders, raider chiefs, Varrow (never ashore) and shrines aren't conversations, and 16B's side-quest givers don't exist.
- **What conversations can do:** quests can be taken, handed in and reported, but **claimed only in the Quest log**, deliberately, to keep one place to claim. Nothing else changes the world, since no reputation or relationship system exists.
- **Voices:**
  - **No lip movement:** the NPC idles while it speaks.
  - **Spoken voices are the device's own:** they differ by browser and system, some sound robotic, and a device may have none (then the murmur).
  - **Real speech is untested:** spoken voices weren't heard in testing here.
- **The portrait can be blocked:** it's a live camera, so a tree or wall right next to the NPC can come between, and the frame shows the NPC's surroundings.
- **Text:** English only, and written in the code's tables (no localisation files).
- **Touch:** answers and the × are tapped like any HUD panel. The browser test used keys, not taps.
- **Not run:** a real GPU or phone, live multiplayer (none), and the native benchmarks.
