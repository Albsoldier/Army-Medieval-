# PE1 Step 2: Character customization

Branch: `claude/player-experience-pe1`. Not merged, not deployed, no production data touched.

Players can now choose how their survivor looks: armour style, headgear, clothing colour, armour accent, heraldry, hair, hair colour, beard, skin and pack. The look is chosen in a new **Your survivor** screen (from the title screen and the pause menu), shown at once on a turning 3D preview, saved with the game and in the browser, and sent to the other players in a room, whose games draw it.

It is **cosmetic only**: no armour value, damage, health, speed, pack contents or equipment rule depends on it (tested, section 9).

All results below are **local**: the game natively and in Chromium (WebGL 2, **software renderer, not a GPU**), and the room server under `wrangler dev --local`. Nothing ran against the deployed Worker.

## 1. What I found (Phase A)

| Area | Finding |
|---|---|
| Player model | `models/player/ranger.scn`: one skinned mesh (31,184 triangles), one shader (`character_atlas.gdshader`), one texture atlas. Built by `tools/build_player_model.gd` from three CC0 Quaternius kits. Each part of the mesh is tagged in a second UV channel, so the shader can hide parts. |
| Parts before | body, hood up, hood down (with hair and beard), outfit, armour shell (chest, back, shoulders), backpack. Hair and beard were fused into the "hood down" part. |
| Existing options | hood up/down, 5 skin tones, 2 outfit colourways, backpack (developer URL options only, never saved). |
| Armour | One shell, worn when the game's armour gear is worn, recoloured per gear tier. There are no separate chainmail or plate models, no helmets, and no other armour pieces rigged to this skeleton. |
| Heads | One head mesh. No face or head-shape variants exist. |
| Animations | Universal Animation Library clips on the kit's skeleton; everything is skinned to it. |
| Multiplayer | MP2's `lk` message (`a`: hood, skin, outfit, backpack; `g`: gear tiers; `h`: horse coat), checked by the room, kept per player, sent to newcomers in the welcome. |
| Saves | The game save (local file, localStorage copy on the web, cloud save per account); a per-browser `user://profile.cfg`. |
| Menus | Custom-drawn menus (`hud_draw.gd`), title and pause menus, all keyboard and touch driven. |

**What the assets genuinely support**, and so what was built:

- **Hair and beard as separate choices.** The kit's hair pieces (`Hair_SimpleParted`, `Hair_Buzzed`, `Hair_Beard`) were already in the model, fused into one part. I split them into their own parts in the model build, with no new geometry.
- **Headgear.** The hood exists. No helmets existed, so I made two original low-poly helmets in code (section 3).
- **Armour styles.** There is one shell, so gambeson, leather, mail and plate are **surface styles** drawn by the shader on that shell (quilting, stitched panels, rings, polished plates), not different shapes. This is honest about what the assets allow; separate armour models would need new rigged meshes.
- **Colours.** Clothing dye, accent trim, heraldic tabard and hair colour are shader tints on the existing textures.
- **Not supported:** face shape or head options (one head only). Skin tone remains the head option.

## 2. Options implemented (Phase B)

| Option | Values | How it's drawn |
|---|---|---|
| Armour | As worn (default: follows the armour you actually wear, as before), Tunic (no shell), Gambeson, Leather, Chainmail, Plate | shader style on the shell |
| Headgear | Hood (default), Bare-headed, Open helmet, Closed helmet | hood part / original helmet mesh on the head bone |
| Clothing | Forest green (default), Beige and brown (the kit's second colourway), Crimson, Royal blue, Charcoal, Ochre, Russet, Undyed white | kit colourways and dye |
| Armour accent | Iron (default), Brass, Blackened, Gilded, Crimson, Royal blue | trim on the shell, helmet rim and cross |
| Heraldry | None (default), Crimson, Royal blue, Forest, Gold, Black, White, Purple | a tabard band down the front and back of the shell, accent-edged |
| Hair | Long (default), Cropped, Shaven | hair parts |
| Hair colour | Brown (default), Black, Fair, Auburn, Grey | tint |
| Beard | Beard (default), Clean-shaven | beard part |
| Skin | the 5 existing tones | as before |
| Pack | Backpack (default), None | as before |

The defaults reproduce the previous look exactly, so existing players look the same until they choose otherwise.

The four visual styles from the brief are combinations, not classes:

- **Foot soldier:** gambeson, open helmet, russet, cropped hair.
- **Knight:** plate, closed helmet, royal blue, gold accent, heraldry.
- **Ranger:** leather, hood, green, brass.
- **Noble warrior:** chainmail, bare-headed, crimson, gold accent, crimson heraldry.

Screenshots: `perf/pe1_step2/shots/styles.jpg` (the four styles), `armour.jpg`, `headgear.jpg`, `hair.jpg`, `clothing.jpg`, `knight_close.jpg`, and `styles_walk.jpg` / `styles_run.jpg` (the same in motion); `screen_*.jpg` are the screen in the native game.

## 3. Assets and licences

| Asset | Source | Licence |
|---|---|---|
| Body, outfit, hood, hair, beard, armour shell, animations | Quaternius: Modular Character Outfits – Fantasy, Universal Base Characters, Universal Animation Library (already in the game) | CC0 1.0 |
| Helmets (open and closed) | Original, generated in code by `scripts/character_helmets.gd`: about 370 and 420 triangles, vertex colours, no texture | written for this project |
| Armour styles, dyes, tabard, hair colours | Original shader code in `shaders/character_atlas.gdshader`, on the existing textures | written for this project |

No new third-party files, no paid assets. `models/CREDITS.md` is updated.

## 4. The character screen (Phase C)

**Your survivor** is on the title screen (new and returning players) and in the pause menu.

- **Left:** a 3D preview of your survivor (the same model, shader and helmets the game uses), turning slowly; drag to turn it.
- **Right:** one row per option with `<` and `>`. Every change shows on the preview at once.
- **Bottom:** Default (every option back to the default), Cancel (nothing changes), Save.
- **Keys:** Up/Down choose a row, Left/Right change it, Enter saves, Esc cancels. While open, the game waits and no key reaches it.
- **Layout:** side by side on wide screens; preview above the options on narrow ones; on upright phones the whole screen is drawn larger so it fills the width.

Screenshots (`perf/pe1_step2/browser/`, the web build in Chromium):

- `look-screen-1280x720.jpg`, `look-screen-1280x720-changed.jpg`: desktop.
- `look-screen-844x390.jpg`: landscape phone.
- `look-screen-390x844.jpg`, `look-screen-390x844-changed.jpg`: upright phone.
- `look-together.jpg`: player 1's view in the room with player 2.

## 5. How the look is saved (Phase D)

- **In the save.** The save gains one key, `appearance`, the cleaned look. It goes wherever the save goes: the local file, its localStorage copy on the web, and the cloud save for an account. Loading a save restores it.
- **In this browser.** `user://profile.cfg` `[appearance] look`, plus, on the web, a localStorage copy (`islander_look`) written immediately. The profile file reaches the browser's storage only later (the delay found in MP7), so without the copy a refresh right after saving could lose the look. The browser test refreshes and checks it.
- **Older saves** have no `appearance`: the browser's look stays.
- **Save format:** one key added; no other change. The version number is unchanged, so saves from before PE1 load as before.
- **Every read is cleaned** (`Appearance.clean`): any missing, unknown or tampered value becomes its default. Values are only ever names from fixed lists, never paths or file names.

## 6. How the look reaches other players (Phase D)

- **Message.** MP2's `lk` message gains one optional field, `c`: eight small numbers, one per option (armour, headgear, hair, beard, clothing, accent, heraldry, hair colour), each an index into a fixed list in the game.
- **When it's sent.** As before: on joining, and when the look changes (checked once a second). Never with movement.
- **Room checks** (`server/src/mp.js`, `validateLook`): `c` must be an array of exactly 8 integers, each within its list's size (`LOOK_CHOICES = [6, 4, 3, 2, 8, 6, 8, 5]`). Anything else (out of range, wrong length, strings, paths, objects) is refused with `bad_look` or `bad_field`, and nothing is relayed. The room stores the last good look per player and sends it to newcomers, as MP2 did.
- **The receiving game** checks again: indices out of range, fractions and wrong types become defaults (`Appearance.from_wire`). It never loads anything named by another player.
- **Older games** send no `c`: their players show their MP2 look with the new options at their defaults. An older game ignores `c`.
- **No change** to the room architecture, tickets, authentication or Turso.

## 7. Gameplay safety (Phase E)

The look only drives drawing. The armour you wear, and its protection and warmth, still come from your gear; "As worn" keeps the old behaviour of showing your worn armour's tier colours. Damage, health, speed, the pack, trading and equipment rules don't read the look. Soldiers, villagers, raiders and enemies are unchanged; they don't use any of the new shader settings.

## 8. Files changed

| File | Change |
|---|---|
| `game/scripts/character_appearance.gd` | the options, names, defaults, `clean`, `apply`, `apply_armour`, `to_wire`, `from_wire` |
| `game/scripts/character_creator.gd` (new) | the Your survivor screen and its preview |
| `game/scripts/character_helmets.gd` (new) | the two helmets, attached to the head bone |
| `game/shaders/character_atlas.gdshader` | hair, beard and headgear visibility; armour styles; dye, tabard and hair tint |
| `game/tools/build_player_model.gd`, `game/models/player/ranger.scn` | hair, beard, hood and folded hood as separate parts (same triangles) |
| `game/scripts/player.gd` | `look`, `set_look`, helmet, styled shell |
| `game/scripts/remote_players.gd` | sends and applies `c`; the look in the test log line |
| `game/scripts/main.gd` | load and save the look, profile and web copy, menu entries |
| `game/scripts/hud.gd` | opens the screen; the game waits while it's open |
| `game/scripts/save_game.gd` | a shared helper for localStorage copies |
| `server/src/mp.js`, `server/src/room.js` | `c` checked, stored and relayed |
| `models/CREDITS.md` | the part split and the helmets |
| Tests: `server/test/mp.test.js`, `game/tools/appearance_test.gd` (new), `game/tools/sync_test.gd`, `game/tools/smoke_test.gd`, `perf/run_appearance_test.cjs` (new) | section 9 |
| Tools: `game/tools/appearance_shots.gd`, `game/tools/appearance_perf.gd` (new) | screenshots and performance |

## 9. Tests

All run on the final code, locally. Logs in `perf/pe1_step2/tests/`.

**New and extended tests for this step:**

| Test | Result | What it checks |
|---|---|---|
| `appearance_test.gd` (new, the real game) | **20/20** | every option's values named and matching the room's sizes; defaults; tampered values (paths, file names, wrong types) become defaults; a pre-PE1 look maps over; all 49 values survive the trip to the room and back; out-of-range, fractional, wrong-type and short wire values become defaults; an older game's look (no `c`); every value on the real survivor (shader settings, helmet present or not, hood, style, tabard); all 24 armour × headgear combinations walking, running and idle with the helmet staying on the head; cosmetic only (armour reduction, damage, health, worn armour, pack unchanged); the look saved, in the profile, restored on load, kept by an old save, defaulted from a tampered save; the screen: opens with the look and the game waits, arrows change the preview, Default, Cancel changes nothing, keys and Enter save, from the pause menu Save changes the survivor and the profile |
| `sync_test.gd` (real room server), 3 new checks | **27/27** | two players with different looks (plate + closed helmet; leather + hood) each see the other's; a late joiner sees both; out-of-range and path-like looks are refused by the room (`bad_look`, `bad_field`) and nobody's view changes |
| `server/test/mp.test.js`, look checks added | **85/85** (whole server suite) | `c` accepted when valid; out of range, wrong length, strings, paths and objects refused |
| `perf/run_appearance_test.cjs` (new, web build in Chromium, 2 browsers, room server) | **all 4 steps pass** | each player opens Your survivor from the title with the keyboard, changes options, saves, begins; player 2 joins by invitation; each sees the other's look (P1 plate/closed helmet, P2 leather/bare-headed); player 2 refreshes the page and keeps their look, and player 1 sees it again. Screenshots at 1280×720, 844×390 and 390×844 |
| `smoke_test.gd` parts check updated for the new parts | **396/396** single player, **396/396** multiplayer without a server | |

**Regression (everything else, unchanged code paths):**

| Suite | Result |
|---|---|
| Room server scenarios MP1–MP7 (`mp-load-test.mjs`) | 197/197 |
| Room server worlds (MP8) | 28/28 |
| Game multiplayer tests: props 15/15, shared 13/13, settlement 15/15, trade 13/13, lobby 14/14, net 10/10, world 8/8 | all pass |
| Game combat test | 13/14 in the full run, then **14/14 twice** on its own |
| Single-player tests: building 21, enterable 103, upgrades 43, defences 10, wall walk 12, production 5, dialogue 13, objectives 38, progression 61, quests 44, unlocks 44, rewards 29, story 11 | all pass |

The one combat miss was "the host's wolf bit the guest's soldier" (soldiers, not looks): in the full run the bite didn't land within the test's window. It passed in both reruns, so I count it as intermittent timing in that test, not a regression.

**Bugs the tests found, fixed:**

- **Screen size:** the character screen first came out at zero size. It now fills the window.
- **Upright phones:** the screen was tiny on upright phones; it is now drawn larger to fill the width.
- **Preview facing:** the preview first showed the survivor's back; it now starts facing the camera.
- **Fractional values:** the receiving game rounded a fractional wire value (1.5) into a valid choice. Only whole numbers count now; the room already refused these.
- **Lost look on refresh:** on the web, a look saved just before a refresh could be lost (the profile file reaches browser storage late). It is now also kept in localStorage at once.

## 10. Performance

`game/tools/appearance_perf.gd`: the same spot and camera, then 8 survivors walking in place; 300 frames measured after 120 to settle. **Software renderer (llvmpipe), not a GPU**: frame times are slow and noisy, so read them only side by side.

| Case | Draw calls | Primitives | Texture memory | Video memory | Frame ms (avg / p95) |
|---|---|---|---|---|---|
| No survivors | 221 | 925,410 | 23.1 MB | 41.6 MB | 328 / 386 |
| 8 in the default look (as before PE1) | 241 | 1,234,250 | 23.2 MB | 47.7 MB | 363 / 425 |
| 8 in the heaviest look (plate, closed helmet, tabard) | 259 | 1,241,810 | 23.2 MB | 47.7 MB | 365 / 427 |
| 8 different looks | 249 | 1,237,418 | 23.2 MB | 47.8 MB | 358 / 435 |
| 8 in the default look, measured again last | 241 | 1,234,250 | 23.2 MB | 47.8 MB | 364 / 438 |

- **Draw calls:** a helmet adds 2 (the helmet and its shadow); everything else is the same mesh and material as before.
- **Triangles:** the body model is unchanged at 31,184. Helmets add about 370 (open) or 420 (closed) each, so 8 closed helmets add 0.6%.
- **Textures:** none added. Styles, dyes and the tabard are shader code; helmets use vertex colours. Texture memory is unchanged.
- **Shader:** the extra shader work (armour patterns, tints) didn't show in frame time: 8 heavy survivors measured the same as 8 default ones, within noise (the default case measured again at the end varied as much).
- **Network:** no change in rate. The look adds 8 small numbers to the existing look message, sent on joining and when it changes, never with movement.
- **Download:** the web build's `.pck` is 11.8 MB; the model was rebuilt with the same triangles and textures, and the new scripts are small.

## 11. Limitations

- **Armour styles are surface styles on one shell.** Gambeson, leather, mail and plate differ in colour, sheen and pattern, not in shape: the kit has one armour mesh for this skeleton. Real separate shapes (pauldrons, skirts, greaves) need new rigged models.
- **No face or head-shape options:** the kit has one head. Skin tone is the only head option.
- **The tabard shows only over armour** (it is drawn on the shell). With Tunic, heraldry has nothing to show on; the screen says so.
- **Helmets** are simple original shapes, built to stay cheap. Hair is hidden under the closed helmet and the hood, and cropped under the open helmet.
- **Live and GPU not tested.** No run against the deployed Worker, and browser tests used a software renderer only, not a real GPU or a real phone.
- **Upright phones:** the screen is enlarged to fill the width, but the rest of the game is still drawn small upright (as before).
