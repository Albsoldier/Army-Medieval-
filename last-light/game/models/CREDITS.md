# Model credits

`horse.glb` is the **Barded War Horse**, a free CC0 model (vertex-coloured, rigged, with walk, idle and run
animations). Its tack (scale barding, saddle, plumed bridle) is shown on tame and war horses and hidden on wild ones,
and its coat is tinted in code.

All other models are by **Quaternius** (https://quaternius.com) and released under
**CC0 1.0** (public domain). They come from the `@netforge/asset-library-files`
CC0 bundle. No attribution is required, but credit is given anyway.

Each was decompressed (meshopt) and dequantized with glTF-Transform so Godot can import it.

| File | Original | Used for | Changes in code |
|---|---|---|---|
| `adventurer.glb` | `lowpoly/adventurer.glb` (animated adventurer) | the survivor and your soldiers | soldiers' clothes are recoloured by unit type |
| `raider.glb` | `lowpoly/hooded_adventurer.glb` | raiders and raider chiefs | leathers recoloured; chiefs get a helmet and mantle |
| `wolf.glb` | `lowpoly/wolf.glb` (animated wolf) | wolves | eyes glow; timber and dire wolves are recoloured and larger |

All characters get softer, more natural materials in `scripts/character_model.gd` (rim light on skin and fur, shiny metal).

## Nature models (`nature/`, environment prototype)

From the **Stylized Nature MegaKit** (Standard, free edition) by **Quaternius**,
https://quaternius.com/packs/stylizednaturemegakit.html, downloaded from
https://quaternius.itch.io/stylized-nature-megakit. Licence: **CC0 1.0 Universal**
(public domain dedication, stated in the kit's `License_Standard.txt`): commercial use and
redistribution allowed, no attribution required.

They were converted by `last-light/tools/prepare_nature_models.py`: scaled to the props they
replace, vertex colours replaced by per-vertex shader data, leaf normals bent outward, textures
shrunk and normal maps dropped. See `last-light/GRAPHICS_ENVIRONMENT_PROTOTYPE.md`.

| File | Original | Used for |
|---|---|---|
| `pine.glb` | `glTF/Pine_5.gltf` | pine trees |
| `oak.glb` | `glTF/CommonTree_5.gltf` | broad-leaved trees |
| `rock.glb` | `glTF/Rock_Medium_2.gltf` | boulders |
| `bush.glb` | `glTF/Bush_Common_Flowers.gltf` | berry bushes (flowers hidden once picked) |
| `bark.png` | `glTF/Bark_NormalTree.png` (2048 → 256 px) | pine and oak bark |
| `pine_needles.png` | `glTF/Leaf_Pine_C.png` (2048 → 256 px) | pine needles |
| `leaves.png` | `glTF/Leaves_NormalTree_C.png` (1024 → 512 px) | oak and bush leaves |
| `flowers.png` | `glTF/Flowers.png` (1008×981 → 128 px) | bush flowers |
| `rock.png` | `glTF/Rocks_Diffuse.png` (2048 → 256 px) | boulders |

## Building models (`buildings/`, building prototype)

From the **KayKit Medieval Hexagon Pack (1.0)** by **Kay Lousberg** (www.kaylousberg.com),
https://github.com/KayKit-Game-Assets/KayKit-Medieval-Hexagon-Pack-1.0 (also on
https://kaylousberg.itch.io/kaykit-medieval-hexagon). Licence: **CC0 1.0 Universal**, as stated in the
pack's `LICENSE.txt`: "This content is free to use in personal, educational and commercial projects."
Redistribution allowed; crediting Kay Lousberg is appreciated but not required.

Converted by `last-light/tools/prepare_building_models.py`: every node merged into one mesh, scaled
to the one-tile buildings they replace, and the wall cut to a 1 m section. See
`last-light/GRAPHICS_BUILDING_PROTOTYPE.md`.

| File | Original | Used for |
|---|---|---|
| `cottage.glb` | `Assets/gltf/buildings/yellow/building_home_A_yellow.gltf` | cottages |
| `stone_wall.glb` | `Assets/gltf/buildings/neutral/wall_straight.gltf` (one half) | stone walls |
| `archer_tower.glb` | `Assets/gltf/buildings/red/building_tower_A_red.gltf` | archer towers |
| `hexagons_medieval.png` | `Assets/gltf/buildings/neutral/hexagons_medieval.png` (1024 → 128 px) | the shared palette atlas |

## Player model (`player/`, character prototype)

`player/ranger.scn` is built by `game/tools/build_player_model.gd` from three kits by **Quaternius**
(https://quaternius.com), free Standard editions downloaded from quaternius.itch.io. Each kit's own
`License` file states **CC0 1.0 Universal** (public domain dedication): commercial use and redistribution
allowed, no attribution required.

| Kit | Files used | For |
|---|---|---|
| Modular Character Outfits – Fantasy (https://quaternius.com/packs/modularcharacteroutfitsfantasy.html) | `Exports/glTF (Godot-Unreal)/Outfits/Male_Ranger.gltf` and its `.bin` and textures (`T_Ranger_*`, `T_Regular_Male_*`; `T_Ranger_3_BaseColor.png` for the beige and brown outfit) | the outfit, hands, hood (up as made; folded down for the hood-down look) and armour shell (made from the tunic's chest) |
| Universal Base Characters (https://quaternius.com/packs/universalbasecharacters.html) | `Base Characters/Godot - UE/Superhero_Male_FullBody.gltf` (head, eyes and eyebrows only), and `Hairstyles/Rigged to Head Bone/glTF (Godot -Unreal)/Hair_Beard.gltf`, `Hair_SimpleParted.gltf` and `Hair_Buzzed.gltf`, with their textures | the head, beard, hair with the hood down, and cropped hair under the hood up |
| Universal Animation Library (https://quaternius.com/packs/universalanimationlibrary.html) | `Unreal-Godot/UAL1_Standard.glb` (Idle, Walk, Jog_Fwd, Punch_Jab, Sword_Attack, Death01) | the animations |

The textures were packed into `player/player_colour.png`, `player_normal.png` and `player_orm.png` (one
atlas, downscaled), plus `player_outfit_earth.png` (the second outfit), and every part merged into one
skinned mesh. The backpack is the one from `adventurer.glb` (see above), moved onto this skeleton. See
`last-light/GRAPHICS_CHARACTER_PROTOTYPE.md` and `last-light/GRAPHICS_PLAYER_REFINEMENT.md`.

PE1 step 2 (character customization, `last-light/PE1_STEP2_CHARACTER_CUSTOMIZATION_REPORT.md`) adds
no third-party files. The same kits' geometry was split into more parts (the hood over the head and the
folded hood; the beard, `Hair_SimpleParted` and `Hair_Buzzed` each on their own), so the hair, beard and
headgear can be chosen separately. The armour styles (gambeson, leather, mail, plate), the dyes, the
heraldic tabard and the hair colours are drawn by the existing shader
(`shaders/character_atlas.gdshader`) on the same textures. The two helmets (open and closed) are original
geometry made in code by `scripts/character_helmets.gd`, with no texture (vertex colours).

## Soldiers (`soldiers/`, phase 4D)

`soldiers/legionary.scn` (the standard legionary's body) is built by `game/tools/build_legionary_model.gd`
from the same CC0 Quaternius kits as the player (free Standard editions from quaternius.itch.io; each kit's
`License` file states **CC0 1.0 Universal**: commercial use and redistribution allowed, no attribution required):

| Kit | Files used | For |
|---|---|---|
| Modular Character Outfits – Fantasy | `Exports/glTF (Godot-Unreal)/Outfits/Male_Peasant.gltf`, its `.bin` and textures (`T_Peasant_*`, `T_Regular_Male_*`) | the tunic (dyed legion red), arms, trousers and boots; the iron plates are made from the tunic |
| Universal Base Characters | `Superhero_Male_FullBody.gltf` (head, eyes and eyebrows only), `Hair_Buzzed.gltf`, with their textures | the head and cropped hair |
| Universal Animation Library | `UAL1_Standard.glb` (Idle, Walk, Jog_Fwd, Sword_Attack, Death01) | the animations |

The textures are packed into `soldiers/legionary_colour.png`, `legionary_normal.png` and `legionary_orm.png`
(one small atlas, downscaled). See `last-light/GRAPHICS_PHASE_4D_LEGIONARY.md`.

`soldiers/centurion.scn` (phase 4D.2) is built by `game/tools/build_centurion_model.gd` from the same files as the
legionary (no other assets). Its crested helmet, phalerae and cloak are made in that tool, and it uses the
legionary's atlas: it adds no textures. See `last-light/GRAPHICS_PHASE_4D2_CENTURION.md`.

## Weapons (`weapons/`, phase 4E.1)

The player's swords (`gladius.res`, `spatha.res`, `gilded_sword.res`) and axe (`axe.res`), the raiders' axe
(`raider_axe.res`), their shared material (`weapons.tres`) and textures (`weapons_colour.png`, `weapons_orm.png`)
are original work, generated by `game/tools/build_weapon_models.gd` (geometry and procedurally painted textures).
No third-party assets are used. See `last-light/GRAPHICS_PHASE_4E1_SWORDS.md`.

The spears (`spear_*.res`), shields (`scutum.res`, `scutum_centurion.res`, `shield_raider.res`, `shield_chief.res`),
the shields' material (`shields.tres`) and textures (`shields_colour.png`, `shields_orm.png`) of phase 4E.2 are
original work too, from the same tool (`TARGETS=spears,shields`). See `last-light/GRAPHICS_PHASE_4E2_SPEARS_SHIELDS.md`.


## Ships (`ships/`)

**Dutch Ship Large 01** by **James Ray Cock** (model, textures, cleanup), **Rico Cilliers** (sails model,
textures) and **Nicolò Zubbini** (original model), from **Poly Haven**:
https://polyhaven.com/a/dutch_ship_large_01. Licence: **CC0 1.0** (public domain dedication). Poly Haven's
licence page: "Our assets are all licensed as CC0, which is effectively Public Domain even in jurisdictions that
do not support the Public Domain." Attribution is not required; given here for the record.

`ship_hull.res` (the galley's hull, also the shipwrecks') and `ship_rigging.res` (its masts, ropes and sails) are the 1k glTF decimated
(`game/tools/decimate_ship.py`, MeshLab's quadric edge collapse) and rebuilt for the game
(`game/tools/build_ship_model.gd`). `ship_hull.png`, `ship_rigging.png` and `ship_sails.png` are its colour maps
with the ambient occlusion baked in, downsized. `ship.tres` uses `game/shaders/ship.gdshader`. The original
files are not in the repository. See `last-light/GRAPHICS_SHIPS.md`.

## Village buildings (`village/`)

From **Quaternius** (quaternius.com), free Standard editions, **CC0 1.0** (each pack's `License_Standard.txt`:
"CC0 1.0 Universal (CC0 1.0) Public Domain Dedication"):

- **Medieval Village MegaKit** (https://quaternius.com/packs/medievalvillagemegakit.html): the wall, roof and
  gable pieces (`Wall_Plaster_*`, `Wall_UnevenBrick_*`, `Roof_RoundTiles_4x4`, `Roof_Front_Brick4`) and their colour
  maps (`T_WoodTrim`, `T_Plaster`, `T_RockTrim`, `T_Brick`, `T_UnevenBrick`, `T_RoundTiles`).
- **Fantasy Props MegaKit** (https://quaternius.com/packs/fantasypropsmegakit.html): `Workbench`, `Workbench_Drawers`,
  `Whetstone`, `Bench`, `Banner_1_Cloth`, `Banner_2` and their colour maps (`T_Trim_Furniture`, `T_Trim_Metal`,
  `T_Trim_Props`, `T_Trim_Cloth`).

`cottage_plaster.res`, `cottage_stone.res`, `smokehouse.res`, `barracks.res` and `workbench.res` are those pieces placed
together and merged by `game/tools/build_village_models.gd` (the chimneys and doors are made in that tool).
`village_textures.png` is the ten colour maps, downsized to 256², stacked into one texture array; `village.tres` uses
`game/shaders/village.gdshader`. The original files are not in the repository. See `last-light/GRAPHICS_VILLAGE_BUILDINGS.md`.

## Terrain textures (`../textures/terrain/`)

Five ground textures from **Poly Haven**, **CC0 1.0** (public domain dedication; Poly Haven's licence page: "Our
assets are all licensed as CC0"). Attribution is not required; given here for the record.

| Layer | Texture | Author | Page |
|---|---|---|---|
| 0 grass | Rocky Terrain 02 | Amal Kumar | https://polyhaven.com/a/rocky_terrain_02 |
| 1 forest floor | Forest Leaves 02 | Rob Tuytel | https://polyhaven.com/a/forest_leaves_02 |
| 2 dirt | Dirt | Charlotte Baglioni | https://polyhaven.com/a/dirt |
| 3 sand | Coast Sand 01 | Rob Tuytel | https://polyhaven.com/a/coast_sand_01 |
| 4 rock | Aerial Rocks 02 | Rob Tuytel | https://polyhaven.com/a/aerial_rocks_02 |

`ground_albedo.png` (their 1k colour maps at 512², normalised to 0.5 grey) and `ground_normal.png` (their OpenGL
normal maps at 256²) are 5-layer texture arrays built by `game/tools/build_terrain_textures.gd`, used by
`game/shaders/terrain_detail.gdshader`. The original files are not in the repository. See
`last-light/GRAPHICS_PHASE_5A_TERRAIN.md`.

## Environmental props and ruins (phase 5D.3, made in code)

The abandoned props (carts, barrels and crates, fences, timber, campfire remains, debris) and small ruins (a well,
broken walls, foundations, an arch, a wayside shrine, a watch-post stump, fragments) are original work, built in
code by `game/scripts/env_meshes.gd` from Godot primitive meshes and chipped stone blocks. No third-party assets.
The ruins use the existing rock texture (`nature/rock.png`, Quaternius Stylized Nature MegaKit, CC0, above), and the
wooden props' grain (`game/shaders/prop_wood.gdshader`) uses the existing village wood-trim texture (layer 0 of
`village/village_textures.png`, Quaternius Medieval Village MegaKit, CC0, above).
See `last-light/GRAPHICS_PHASE_5D3_ENVIRONMENTAL_PROPS.md`.
