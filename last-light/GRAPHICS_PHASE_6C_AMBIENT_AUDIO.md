# Phase 6C: ambient audio

## Git baseline and branch

- **Branch:** `claude/ambient-audio-6c`, from `main` at `81ba2e0` (the merge of #57).
- **What `main` contains:** **Phase 6A (dynamic weather) is merged**; I checked #57 before starting. The ambience therefore follows 6A's weather states rather than duplicating them. `main` also contains every Phase 5 change.
- **Not implemented:** Phase 6B, skipped at your request.
- **Working tree:** clean before starting.
- **Status:** not merged, and there's no pull request. It's waiting for your review.

**What existed before** (`scripts/audio.gd`)
- **Buses:** two, SFX and Music, each with a switch in the in-game Settings dialog ("Sound: on/off", "Music: on/off"), kept in `user://settings.cfg`.
- **Effects:** 16 sound effects.
- **Ambience:** one day loop (breeze and birds) and one night loop (wind and crickets), crossfaded by `night_amount()`.
- **Music:** day and night tracks.
- **Fires:** a crackle loop on campfires and torch posts.
- **Origin:** every sound was **synthesized by `tools/make_sounds.py`** (numpy and ffmpeg): original, with no recordings and no licences.
- **Web export:** Godot 4.4.1's standard Web template, **without threads** (`thread_support=false`), using Godot's own Web Audio driver.

**What 6C adds** (sound only):
- **Wind:** gentle, coastal, storm and winter.
- **Forest:** leaves rustling and wind through the trees.
- **Water:** waves on the sea and lapping at the shore, plus a river near shallow water, all placed left or right by direction.
- **Village:** work sounds by day and a forge nearby.
- **Rain:** light and heavy, on leaves and on roofs.
- **Thunder:** follows 6A's lightning.
- **Smooth mixing:** fades follow the place, weather, time of day and season.
- **Control:** a master ambience switch in Settings.

All new sounds are original, synthesized the same way, and **none are animal sounds**.

## 1. Architecture

**`scripts/ambience.gd` (new): the ambient sound controller.** `main.gd` creates one after the weather.

**Buses**

| Bus | Sends to | What's on it |
|---|---|---|
| **Ambient** | SFX | Wind, forest, and the existing day and night ambience (moved onto it, so the ambience volume covers them too) |
| Weather | Ambient | Rain (light, heavy, on leaves, on roofs), thunder |
| Water | Ambient | Sea waves, shore lapping, river |
| Village | Ambient | Village work, forge |

- **The existing Sound switch** still silences everything, because the Ambient bus goes through SFX.
- **The Ambient bus is the master ambience control:**
  - `set_enabled()` and `set_volume_db()`, kept in the same settings file;
  - an **"Ambience: on/off"** line added to the existing Settings dialog (one more option in the same list, not a redesign);
  - for developers, `?ambienceVolume=-6` sets it in dB, and `?ambience=0` turns the ambience off entirely, giving the audio exactly as before.
- **Music:** the existing music system is untouched, on its own bus.

**Players**
- **One per sound:** 13 looping players and one for thunder, **made once**, so there are never two copies of a sound.
- **Placed by direction:** the sea, shore, river and forge players are `AudioStreamPlayer3D`, moved to the nearest sea, shallow water or forge. Their volume is set by the controller (distance attenuation off); the 3D player only places them left or right.
- **Silent layers are stopped,** so they cost nothing to mix.

**Updating, not every frame**
- **Looking around:** twice a second, the controller checks around the player:
  - the nearest deep sea and shallow water, in 16 directions out to 40 m;
  - forest cover and the trees within 9 m;
  - buildings within 30 m and the nearest forge;
  - the 6A weather (`weather_ctl.cur`: rain, wind, snow, storm);
  - the existing clock (`night_amount()`, time of day) and season.
- **Fading:** ten times a second (a `Timer`, not `_process`), each layer's volume moves towards its target, settling in about 1.6 s. The fades follow **real elapsed time**, so they keep the same speed when the frame rate drops.
- **Variety:** a layer coming in starts at a random point of its loop, and the winds drift slightly in pitch, so the loops don't line up and repeat audibly.
- **Random numbers:** the controller has its own random generator, so the game's random numbers are untouched. The smoke test checks this.

**Weather integration (6A).**
- **Reading the weather:** the ambience only reads `weather_ctl.cur`.
- **Unchanged in 6A:** scheduling, transitions, synchronisation and visuals.
- **The one change to `weather.gd`:** a `lightning_struck` signal, emitted when a strike happens. The thunder follows **0.8–3 s later** (distant), at a random pitch and volume. It's audio only.

## 2. What plays where

| Where and when | Layers (target levels) |
|---|---|
| Open countryside | Gentle wind (louder in the open, quieter in the morning and at night) |
| Coast | Gentle wind (stronger by the sea), sea waves (by distance, with direction), shore lapping |
| Forest | Leaves rustling and wind through the trees (more with wind; less in winter, when the oaks are bare; more in autumn) |
| River and lakes | River babble near shallow water away from the sea; silent when the water freezes in winter |
| Village | Distant hammering and wood creaks by day (quiet at night and in heavy rain); the forge near it |
| Light rain | Light rain; on leaves in the forest; on roofs in the village |
| Heavy rain | Heavy rain crossfading from light; more on leaves and roofs; stronger wind |
| Storm | Strong wind (3× gusts), heavy rain, louder sea, distant thunder after each lightning flash |
| Snow and winter | A hollow, colder wind instead of the gentle wind; the sea still runs (only shallow water freezes) |
| Day and night | The existing day and night ambience as before; the new wind is calmer in the morning and at night |
| Seasons | Autumn windier, with more rustling; winter's hollow wind and fewer leaves; summer's calm sea in fine weather |

Measured in the game (Movie Maker tour, levels after fading):

| Scene | Layers playing |
|---|---|
| Countryside | wind 0.54, forest 0.14 |
| Dense forest | wind 0.53, forest 0.16 |
| Forest, autumn heavy rain | wind 0.33 + strong 0.39, forest 0.30, heavy rain 0.90, rain on leaves 0.36 |
| Coast (summer) | wind 0.86, sea 0.42, shore 0.89 |
| River | wind 0.66, shore 0.89, river 0.93 |
| Village by day | wind 0.62, village 1.0, forge 0.84 |
| Village at night | wind 0.44, forge 0.34 (no village work) |
| Village, light rain | light rain 1.0, rain on roofs 0.42, village 1.0, forge 0.84 |
| Heavy rain | heavy rain 0.90, rain on leaves 0.36, strong wind 0.39 |
| Storm on the coast | strong wind 1.0, heavy rain 1.0, sea 0.64, shore 0.44 |
| Winter snow | snowy wind 1.0 (gentle wind 0.11) |

## 3. Audio samples

`perf/ambience/samples/` holds 7.5-second recordings of the game's actual mixed output: one per scene in the table above, in OGG at 44.1 kHz stereo. They were recorded with Godot's Movie Maker mode from `tools/ambience_tour.gd`.

| File | Loudness |
|---|---|
| `countryside.ogg` | −26.2 dBFS |
| `forest.ogg` | −25.8 dBFS |
| `forest_windy.ogg` | −20.9 dBFS |
| `coast.ogg` | −23.0 dBFS |
| `river.ogg` | −24.0 dBFS |
| `village_day.ogg` | −23.7 dBFS |
| `village_night.ogg` | −26.9 dBFS |
| `light_rain.ogg` | −23.0 dBFS |
| `heavy_rain.ogg` | −20.6 dBFS |
| `storm_coast.ogg` | **−18.2 dBFS** (loudest) |
| `winter_snow.ogg` | −23.5 dBFS |

The loudest scene (the storm) is 9 dB above the quietest (the village at night), and nothing clips (peaks ≤ 0.7).

The individual loops are in `game/sounds/amb_*.ogg`.

## 4. Assets and licences

**Every new sound is original, synthesized in code. There are no recordings, no external assets and no licences to verify.**
- **Generator:** `tools/make_sounds.py ambience` makes them, with its own random seed, so the existing sounds aren't regenerated or changed.
- **Ingredients:** band-limited noise, slow random gust curves, scattered noise bursts and short decaying tones, crossfaded so they loop.
- **No animal sounds:** none was added. The existing day and night loops, which were already in the game, still contain synthesized birdsong and crickets; they're untouched.

| File | Length | Size | What |
|---|---|---|---|
| `amb_wind_soft.ogg` | 19 s | 38 KB | Gentle gusting wind |
| `amb_wind_strong.ogg` | 19 s | 39 KB | Strong gusts, rumble, whistle |
| `amb_snow_wind.ogg` | 19 s | 25 KB | Hollow, whistling winter wind |
| `amb_forest_rustle.ogg` | 17 s | 58 KB | Leaves fluttering, wind through trees |
| `amb_ocean_waves.ogg` | 22.5 s | 81 KB | Surf, waves building and breaking |
| `amb_shore_lap.ogg` | 15 s | 43 KB | Small laps at the water's edge |
| `amb_river.ogg` | 15 s | 49 KB | Babbling water |
| `amb_rain_light.ogg` | 15 s | 72 KB | Light patter |
| `amb_rain_heavy.ogg` | 15 s | 64 KB | Heavy rain, hiss and rumble |
| `amb_rain_leaves.ogg` | 15 s | 62 KB | Rain on leaves |
| `amb_rain_roof.ogg` | 15 s | 75 KB | Rain tapping on wood, drips |
| `amb_village_loop.ogg` | 19 s | 31 KB | Distant hammering, wood creaks |
| `amb_forge_loop.ogg` | 11 s | 34 KB | Forge roar, bellows, sparks |
| `amb_thunder.ogg` | 7 s | 17 KB | Crack and rolling thunder |
| **Total** | | **688 KB** | |

- **Encoding:** mono, 22.05 kHz OGG Vorbis at quality 0 (rain: about 4.8 KB/s; wind about 2 KB/s), the same settings as the game's other loops.
- **Loop seams:** measured within the normal sample-to-sample step for all loops except light rain and strong wind, whose small seam steps are masked by their own noise.
- **`CREDITS.md`:** needs no new entry; the sounds are original and generated in the repository.

## 5. Browser and native compatibility

**Browser: Chromium + ANGLE, WebGL 2, Godot Web export without threads** (`perf/run_audio_test.cjs`, results in `perf/ambience/browser-audio.json`). The test records every Web Audio context the page makes.

| Step | Audio context | Ambience |
|---|---|---|
| Loaded, no click yet | **suspended** (no sound) | nothing playing |
| After a click | **running**: the game resumed it | wind and forest playing, 14 players |
| Tab hidden and **frozen for 5 s** (the browser's background-tab freeze), then back | running | the same 14 players, sound continuing |
| Back, after another click | running | the same |
| Storm page, after a click | running | heavy rain, strong wind, rain on leaves |
| Page errors | **none** | |

- **Autoplay:** the game never assumes it may play sound before the user interacts. Godot's Web audio driver resumes the context on the first input.
- **How autoplay was tested:** this Chromium build doesn't enforce the autoplay rule under automation (even with `--autoplay-policy=document-user-activation-required`). So the test **emulates the rule exactly**: every context starts suspended. The resume is then the game's own.
- **No duplicates:** the player count stays at 14 through every step.

**Native: Linux, Godot 4.4.1**
- **Mixing:** the ambient sound was mixed and recorded natively with Godot's Movie Maker mode (the samples above), so mixing works on desktop.
- **Smoke tests:** the headless tests run with the dummy audio driver; the players, buses and switches all behave.
- **Speakers:** there's no sound card in this container, so I couldn't listen live.
- **Not tested:** native Windows (no machine).

## 6. Performance

> **Software renderer.** Frame times are from Chromium + ANGLE on **llvmpipe**, which draws on the CPU, and vary ±10–15% between runs. The audio is mixed on the CPU in every case (Web Audio, or Godot's mixer natively), so its cost shows as CPU time either way.

**Browser: Chromium + ANGLE, WebGL 2, llvmpipe (software), 1280×720.**
- **What ran:** the standard, water and weather benchmark scenes, first with `?ambience=0`, then with the ambience, back to back, from the same build.
- **Data:** `perf/ambience/web-off.json`, `web-on.json`; `compare.py` prints this table.

| Scene | Ambience layers playing | Frame p50 ms | p95 ms | Game CPU ms | Draw calls |
|---|---|---|---|---|---|
| Starting village | 4 (forest, forge, village, wind) | 940 → 629 | 2274 → 1785 | 1484 → 1087 | 576 → 570 |
| Village + 30 soldiers | 4 (forest, forge, village, wind) | 804 → 748 | 886 → 857 | 816 → 757 | 605 → 605 |
| Night village + 30 soldiers | 3 (forest, forge, wind; no village work) | 817 → 858 | 896 → 914 | 825 → 833 | 693 → 692 |
| Dense forest | 2 (forest, wind) | 829 → 886 | 1467 → 1457 | 1057 → 1048 | 361 → 361 |
| Open countryside | 2 (forest, wind) | 680 → 621 | 1092 → 1079 | 729 → 712 | 327 → 327 |
| Coastline | 4 (forest, sea, shore, wind) | 469 → 448 | 578 → 552 | 473 → 478 | 255 → 255 |
| River | 5 (forest, sea, river, shore, wind) | 542 → 557 | 914 → 809 | 578 → 588 | 274 → 274 |
| Village, light rain | 8 | 678 → 657 | 738 → 715 | 682 → 644 | 550 → 550 |
| Village, heavy rain | 9 (the most) | 674 → 680 | 719 → 764 | 670 → 665 | 549 → 549 |
| Village, storm | 7 | 651 → 659 | 684 → 675 | 637 → 636 | 546 → 546 |
| Village (winter), snow | 6 (snowy wind…) | 573 → 558 | 611 → 617 | 563 → 551 | 543 → 543 |
| Coast, storm | 6 (sea, shore, heavy rain, strong wind…) | 495 → 458 | 574 → 545 | 491 → 453 | 255 → 255 |
| Dense forest, storm | 4 | 1316 → 856 | 1603 → 1641 | 1220 → 1088 | 367 → 362 |

**Reading it**
- **The ambience costs nothing measurable here.** The median frame time changed by −3.1%, within this renderer's noise; scenes go both ways.
- **Game CPU per frame:** unchanged.
- **Draw calls:** unchanged (sound has none).
- **Mixing:** 2–9 compressed loops is light work for the browser's audio thread.
- **Not available:** a separate audio-thread CPU figure. Godot exposes none, and the browser mixes on its own thread.

**Memory, size and loading**

| Measure | Value |
|---|---|
| Players | 14, made once (13 loops + thunder); typically 2–5 playing, at most 9 (the village in heavy rain). Silent ones are stopped. |
| Audio memory | +1.3 MB (the 14 streams, kept compressed and decoded while playing; measured natively) |
| Audio loading | 8 ms for all 14 streams (native) |
| Download, `index.pck` raw | 10,140,176 → 10,954,832 B (**+815 KB**: the 14 sounds, 688 KB, and scripts) |
| Download, `index.pck` gzipped | 8,270,784 → 8,977,881 B (**+707 KB**; OGG doesn't compress further) |
| Browser load to first frame | 18.0 s → 15.8 s (within run-to-run variation) |

## 7. Regression tests

`tools/smoke_test.gd`, headless:

| Run | Result |
|---|---|
| Default (ambience on) | **360 ok, 0 FAIL — passed** |
| `--ambience=0` | **360 ok, 0 FAIL — passed** |
| `--weather=0` | **360 ok, 0 FAIL — passed** |
| `--lod=0` | **358 ok, 0 FAIL — passed** |
| `--renderOpt=0` | **356 ok, 0 FAIL — passed** |
| `--roads=0` | **352 ok, 0 FAIL — passed** |
| `--terrain=0` | **354 ok, 0 FAIL — passed** |

New checks:
- **Players:** 14, made once and not duplicated after changes.
- **Buses:** Ambient, Weather, Water and Village, routed to SFX.
- **Weather:** heavy rain and thunder follow it.
- **Switch:** the ambience switch mutes the bus.
- **Random numbers:** the game's random-number state is untouched.
- **Existing ambience:** the day and night ambience is on the Ambient bus.
- **Off:** `--ambience=0` has no ambient sound, and the day and night ambience stays on SFX as before.

| Item | Result |
|---|---|
| Gameplay, movement, combat, AI, stamina, damage | **Unchanged.** No gameplay code touched; all their checks pass. |
| Wildlife | **None added.** No entities; no new animal sounds. |
| Weather visuals (6A) | **Unchanged.** `weather.gd` only gained a signal; the weather checks pass. |
| Day/night | **Unchanged.** The clock is read, never written. |
| World generation, terrain, collision | **Unchanged.** Hashes `1279805263` / `120632883` / `4209641608` in every run. |
| Save/load | **Unchanged.** Nothing about the ambience is saved in the game save (only its switch and volume, in the settings file beside Sound and Music). |
| Multiplayer, networking, Workers, Turso | **Untouched.** |
| Audio leaks, duplicate playback | None. A fixed set of 14 players; silent layers stop. |
| Fades and transitions | Checked in the tour recording and the benchmark. The fades now follow real time; a bug that slowed them at low frame rates was found and fixed (see 10). |

## 8. Files changed

| File | Change |
|---|---|
| `game/scripts/ambience.gd` | **New.** The ambient sound controller. |
| `game/sounds/amb_*.ogg` | **New.** 14 generated sounds. |
| `tools/make_sounds.py` | `ambience` mode: the generators for the new sounds |
| `game/scripts/main.gd` | Creates the ambience (`?ambience=`, `?ambienceVolume=`); Ambience line in Settings |
| `game/scripts/audio.gd` | `use_ambient_bus()`: the day and night ambience onto the Ambient bus when the ambience is on |
| `game/scripts/weather.gd` | A `lightning_struck` signal (nothing else changed) |
| `game/scripts/perf_bench.gd` | Ambience layers playing in every result |
| `game/tools/ambience_tour.gd` | **New.** The recorded tour of every scene. |
| `game/tools/smoke_test.gd` | Ambience checks |
| `perf/run_audio_test.cjs` | **New.** The browser audio test. |
| `perf/ambience/*` | Samples, browser test results, benchmarks, `compare.py` |

## 9. Known limitations

1. **No live listening here.** The container has no sound card. I checked the sounds by their measured levels, seams and spectra, and the in-game mix through Movie Maker recordings, but **they need a listen on real speakers** to judge their character.
2. **Synthesized ambience is plainer than recordings.** The wind, rain and sea are convincing textures, but a recorded CC0 library would be richer. Swapping a file means replacing an `amb_*.ogg`; the names and lengths are free.
3. **No occlusion.** Rain on roofs is a village-wide layer, not per roof; the sea and river are placed only left or right, not blocked by terrain.
4. **Thunder isn't tied to the bolt's direction.** It comes 0.8–3 s after any flash, not timed to the flash's distance.
5. **No new animal sounds,** as asked. The existing day and night loops' birdsong and crickets remain from before.
6. **Browser autoplay was emulated.** The browser under automation doesn't enforce the rule itself.
7. **The settings dialog has an on/off switch only.** The volume (`set_volume_db`) is ready for a future slider, and developers can use `?ambienceVolume=`.

## 10. Bug found and fixed during testing

The fades were driven by a 0.1 s timer. At very low frame rates (about 1 frame per second on the software renderer) a timer fires at most once per frame, so fades ran up to 7× slower. In the benchmark, a previous scene's sounds lingered into the next. The fades now use the real time elapsed, and the smoke test steps them the same way.

## 11. Recommendations for Phase 6D

1. **Listen on real speakers** and adjust the per-layer levels in `ambience.gd` `LAYERS`, which are one number each.
2. **Recorded CC0 ambience** for the sea, rain and wind if you want more realism: drop-in replacements with the same file names. Record each source and licence in `CREDITS.md`.
3. **Music and ambience:** duck the music slightly in storms, and let the night music breathe with the night ambience.
4. **Spatial detail:** occlusion by terrain for the sea, per-building rain on roofs, and the thunder delay from the lightning's actual distance (6A knows where the bolt is).
5. **A volume slider** for ambience in Settings, which is a one-line change once the settings UI gets sliders.
6. **Footsteps by surface** (grass, sand, wood, snow) and boats creaking: effects, not ambience, but next in line for atmosphere.

## How to compare

- **Browser:**
  - `?ambience=0`: the game without the ambient sound;
  - `?ambienceVolume=-10`: quieter;
  - `?weather=storm`: hear the storm.
- **In the game:** Settings, Ambience: on/off.
- **Recording:**

```bash
xvfb-run godot --path last-light/game --resolution 320x180 --fixed-fps 30 --write-movie tour.avi --script res://tools/ambience_tour.gd
```

- **Regenerating the sounds:**

```bash
python3 last-light/tools/make_sounds.py ambience
```
