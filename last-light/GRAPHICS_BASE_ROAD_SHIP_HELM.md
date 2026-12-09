# The road from your base, and steering at the helm

**Branch:** `claude/base-road-ship-helm`, from `claude/enterable-buildings-14b` (Phase 14B, PR #83, not yet merged). Merge 14B first.
**Switches:** `?baseRoad=0` turns off the road from your base; `?helm=0` restores the old sailing (you run about the deck, the boat under you).

## 1. The road from your base

Your save isn't on this machine, so this isn't a road drawn by hand for one base. **Every base gets a road** to the island's roads: yours will have one when you load your game.

**What you get:**
- **A real dirt road** as wide as the island's own roads (3.2 m), drawn the same way, wheel ruts and all.
- **It runs from the edge of your base** (the building nearest the road network, of those people walk to) **to the nearest existing road**.
- **The route** is planned over the ground as the island's roads were. It goes round steep slopes and rock, through forest only where it must, and never across deep water. Where it meets the network, it merges into the road.
- **Your base's footpaths** (5C.2) now join this road, where before they only joined a road within 40 tiles.

**When there's a road:**
- **Only when it's needed:** the nearest road must be more than 10 tiles from your base (closer, the footpaths already reach it) and within 220 tiles.
- **It's redrawn when you build or take something down.** The route is reused while its two ends stay put.
- **It disappears if your base is taken down.**

**No trees over roads (added after review):**
- **On the island's own roads,** no tree grows within 2 tiles of a road or trail's edge, so no crown hangs over them.
  - This changes the island's generated forest along its roads.
  - In an existing save, a tree you'd felled there leaves its stump record behind. That's harmless.
- **On the road from your base,** everything that grew on it is cleared: trees, bushes, rocks and stumps (ore stays). Trees within 2 tiles of its edge are cleared too.
  - The clearing is kept in the save like felling.
  - If you take your base down, the road goes but the cleared trees stay cleared.

**What it doesn't do:**
- Like the island's roads, it's only the look. It changes no heights, collision or walking speed, isn't saved (the same base gives the same road), and grass is cleared from it.

**Code:**
- `roads.gd`: `route_points` and `draw_road`, reusing the island's road router and drawing.
- `village_paths.gd`: the base road, before the footpaths.
- `world.gd`: grass along it is refreshed.

## 2. Steering at the helm

**Before:** aboard, you stood in the middle of the deck, on top of the ship, and ran about. The boat followed you wherever you ran.

**Now:** you stand **at the helm, inside the ship, and steer her:**
- **Galley:**
  - **She's now drawn 2.4 times larger** (first 1.6, raised after review because she still looked small). The ship model was only 1.7 m in the beam and 6 m long, smaller than the people aboard, so there was no "inside" to stand in. She's now 4.1 × 14.4 m, with her quarterdeck 2.9 m above the water. Her speed and the water she can sail are unchanged.
  - **The camera** stays at least 24 m back while you're at her helm, so it sees her whole rather than from among her sails.
  - **You stand on her quarterdeck behind a new ship's wheel,** inside the stern rail. The spot was measured from the hull and rigging: the quarterdeck is 1.2 m up between the mizzen mast and the stern.
  - **The wheel spins as you put the helm over.**
- **Raft:** you stand at the stern by a new steering oar, which swings as you steer.
- **Controls:**
  - **W** sails her ahead and **S** slows her (and takes her a little astern). **A/D** put the helm to port and starboard.
  - She gathers and loses way gently, turns faster with way on, and loses her way if she runs aground.
- **You stand, not run.** You stay at the helm as she moves and turns, including in first person, where you look over the deck ahead.
- **The hint** says "At the helm of the galley · W/S sail, A/D steer · E: go ashore".

**Boarding and going ashore:**
- **Boarding:** you can board a galley from up to 120 px from her middle, against 36 px for a raft, because she's larger.
- **Going ashore:** the search for land reaches 136 px from her middle, because her middle now lies further from the shore.

**Code:**
- `player.gd`: `sail()`, standing at the helm.
- `boat.gd`: the size, the helm points, the wheel and the oar, and turning with the helm.
- `main.gd`: the controls, boarding range, going ashore, the hint and the switches.

## 3. Tests (all run)

| Test | Result |
|---|---|
| New test `tools/helm_road_test.gd` | **12/12** (with the two tree checks) |
| … with `--helm=0 --baseRoad=0` (no road drawn) | 1/1 |
| Smoke test: default, `--helm=0`, `--baseRoad=0` | **396 ok, 0 failed** in each |
| Phase 14B walk-in test | 103/103 |
| 14A building test | 21/21 |

**All of the above were rerun on the final code,** after the tree clearing and the larger galley (`perf/base_road_helm/logs/`).

**What the new test covers:**
- **The road:**
  - a base put up 25–60 tiles from the nearest road gets a road 23 tiles long, starting beside the base and ending on a road;
  - its whole length is drawn;
  - the footpaths join it;
  - nothing stands on it and no tree within 2 tiles of it;
  - no tree within 2 tiles of the island's roads near the start (438 trees checked);
  - taken down, it goes.
- **The galley:**
  - you stand at her wheel on the quarterdeck;
  - **W** sails her ahead (101 px in 1.5 s, you standing);
  - **A** turns her to port (99° in 1.5 s);
  - the wheel turns;
  - **S** slows her;
  - you stay at the wheel as she moves.
- **The raft:** you stand at the steering oar.

**Smoke test change:** its check of the galley's model now leaves out the wheel's parts and expects her larger deck height.

**Screenshots** are in `perf/base_road_helm/shots/`:
- `road_from_base.jpg` and `road_at_base.jpg`;
- `helm_galley_on.jpg`, `helm_galley_close.jpg`, `helm_galley_turning.jpg` and `helm_galley_first_person.jpg`;
- `helm_raft_on.jpg`;
- `_off` versions with `?helm=0`.

## 4. Limitations

- **Minimap:** the road isn't drawn on the minimap or island map. They draw the island's roads when the map is first painted.
- **The larger galley pokes further over the shore** when moored close in, because her position is still one point, as before.
- **No GPU or browser runs** were done for this change; the tests ran natively on a software renderer.
