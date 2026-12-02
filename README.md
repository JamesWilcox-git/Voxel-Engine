# Voxel Engine

A streamed, server-authoritative voxel engine for Roblox, written in Luau, and the Viking survival game built on it.

<p align="center"><img src="media/gameplay-flyover.webp" width="720" alt="Gliding from a tower across the island"></p>
<p align="center"><sub>Gliding from a tower across the island (2x speed): exact blocks near the player, far terrain to the horizon.</sub></p>

- A 1024 x 1024 x 192-block world generated from a seed on parallel worker threads.
- The server owns every edit. Natural terrain is never sent: clients generate it, and receive only edits.
- Exact block meshes near the player, and a quadtree of height tiles out to the edge of the map.
- Edits persist as sparse per-chunk overlays with revisions and optimistic merges.
- 41 self-test modules, and fixed-seed A/B benchmarks for every renderer change.

## Rendering

<p align="center"><img src="media/far-terrain-lod.gif" width="800" alt="Far terrain quadtree following a player across the map"></p>

Near the player the world is drawn as full-height pages of 32 x 192 x 32 blocks, each baked into one static mesh from
only the faces that touch air. Beyond that window the whole map is a quadtree of height tiles that splits as the
player approaches, with the exact window snapped to its grid so the two never overlap.

## Architecture

<p align="center"><img src="media/architecture.svg" width="900" alt="Server, client and shared layers"></p>

World model, generation, both renderers, networking, persistence, collision and the texture atlas are covered in
[docs/architecture.md](docs/architecture.md).

## Measured

Renderer changes were kept or rejected on fixed-seed A/B benchmarks against a same-build control.

| Change | Result |
| --- | --- |
| Chunk generation on 4 Actors | full column build 164 ms to 109 ms |
| Packed face extraction | builder time 104 ms to 64 ms |
| Intrusive LRU for the chunk cache | 13.7 us to 0.84 us per eviction |
| One opaque atlas instead of two | up to 25.9% more pages per second |

## Code samples

The full source is private. These files are from it, unchanged.

| File | What it shows |
| --- | --- |
| [PageFaceExtractor.luau](samples/shared/PageFaceExtractor.luau) | Table-driven face culling with word-wise empty-layer skips and packed face records |
| [ChunkGenerationWorker.client.luau](samples/client/ChunkGenerationWorker.client.luau) | A parallel Luau worker generating chunks into one packed buffer |
| [CaveGenerator.luau](samples/shared/CaveGenerator.luau) | Deterministic tunnel and room noise with per-voxel early exits |
| [ChunkWireCodec.luau](samples/shared/ChunkWireCodec.luau) | Validated binary encoding of chunk edits, picking the smallest layout |
| [ChunkPersistenceMerge.luau](samples/shared/ChunkPersistenceMerge.luau) | Revision-based optimistic merging of saved chunks |
| [GreedyVoxelBoxes.luau](samples/shared/GreedyVoxelBoxes.luau) | Merging solid voxels into few collision boxes |
| [GreedyVoxelBoxesSelfTest.luau](samples/tests/GreedyVoxelBoxesSelfTest.luau) | Its self-test |
| [FarTerrainMeshBuilder.luau](samples/client/FarTerrainMeshBuilder.luau) | Worker output to textured far-terrain meshes under the engine's vertex limits |

## Game art

Key art for the game, rendered in Blender from the game's own models.

<p align="center"><img src="media/art/hero-forest-night.jpg" width="880" alt="A Viking facing the forest guardian at night"></p>
<p align="center"><img src="media/art/hero-odin-raft.jpg" width="880" alt="A Viking on a raft facing a storm god"></p>
<p align="center"><img src="media/art/odin-raft-loop.webp" width="880" alt="Animated render of the raft scene"></p>
<p align="center"><img src="media/art/renders-sheet.jpg" width="880" alt="Contact sheet of 35 renders"></p>
<p align="center"><img src="media/art/item-icons.png" width="700" alt="Item icons"></p>

<details>
<summary>All 57 renders</summary>
<p align="center">
<a href="media/renders/full/01_studio_true_size.jpg"><img src="media/renders/thumbs/01_studio_true_size.jpg" width="280" alt="01 studio true size"></a>
<a href="media/renders/full/02_studio_player.jpg"><img src="media/renders/thumbs/02_studio_player.jpg" width="280" alt="02 studio player"></a>
<a href="media/renders/full/03_studio_side.jpg"><img src="media/renders/thumbs/03_studio_side.jpg" width="280" alt="03 studio side"></a>
<a href="media/renders/full/04_studio_behind.jpg"><img src="media/renders/thumbs/04_studio_behind.jpg" width="280" alt="04 studio behind"></a>
<a href="media/renders/full/05_blocks_day.jpg"><img src="media/renders/thumbs/05_blocks_day.jpg" width="280" alt="05 blocks day"></a>
<a href="media/renders/full/06_forest_gold.jpg"><img src="media/renders/thumbs/06_forest_gold.jpg" width="280" alt="06 forest gold"></a>
<a href="media/renders/full/07_forest_night.jpg"><img src="media/renders/thumbs/07_forest_night.jpg" width="280" alt="07 forest night"></a>
<a href="media/renders/full/08_forest_sunset.jpg"><img src="media/renders/thumbs/08_forest_sunset.jpg" width="280" alt="08 forest sunset"></a>
<a href="media/renders/full/09_colossus.jpg"><img src="media/renders/thumbs/09_colossus.jpg" width="280" alt="09 colossus"></a>
<a href="media/renders/full/10_cutout.jpg"><img src="media/renders/thumbs/10_cutout.jpg" width="280" alt="10 cutout"></a>
<a href="media/renders/full/aegir_01_studio_side.jpg"><img src="media/renders/thumbs/aegir_01_studio_side.jpg" width="280" alt="aegir 01 studio side"></a>
<a href="media/renders/full/aegir_02_studio_behind.jpg"><img src="media/renders/thumbs/aegir_02_studio_behind.jpg" width="280" alt="aegir 02 studio behind"></a>
<a href="media/renders/full/aegir_03_sea_sunset.jpg"><img src="media/renders/thumbs/aegir_03_sea_sunset.jpg" width="280" alt="aegir 03 sea sunset"></a>
<a href="media/renders/full/aegir_04_sea_deep.jpg"><img src="media/renders/thumbs/aegir_04_sea_deep.jpg" width="280" alt="aegir 04 sea deep"></a>
<a href="media/renders/full/aegir_05_sea_violet.jpg"><img src="media/renders/thumbs/aegir_05_sea_violet.jpg" width="280" alt="aegir 05 sea violet"></a>
<a href="media/renders/full/aegir_06_colossus.jpg"><img src="media/renders/thumbs/aegir_06_colossus.jpg" width="280" alt="aegir 06 colossus"></a>
<a href="media/renders/full/aegir_07_cutout.jpg"><img src="media/renders/thumbs/aegir_07_cutout.jpg" width="280" alt="aegir 07 cutout"></a>
<a href="media/renders/full/aegir_08_raft_defiant.jpg"><img src="media/renders/thumbs/aegir_08_raft_defiant.jpg" width="280" alt="aegir 08 raft defiant"></a>
<a href="media/renders/full/crew_01_crew_day.jpg"><img src="media/renders/thumbs/crew_01_crew_day.jpg" width="280" alt="crew 01 crew day"></a>
<a href="media/renders/full/crew_02_crew_evening.jpg"><img src="media/renders/thumbs/crew_02_crew_evening.jpg" width="280" alt="crew 02 crew evening"></a>
<a href="media/renders/full/crew_03_crew_storm.jpg"><img src="media/renders/thumbs/crew_03_crew_storm.jpg" width="280" alt="crew 03 crew storm"></a>
<a href="media/renders/full/dragon_01_chase_dusk.jpg"><img src="media/renders/thumbs/dragon_01_chase_dusk.jpg" width="280" alt="dragon 01 chase dusk"></a>
<a href="media/renders/full/dragon_02_chase_night.jpg"><img src="media/renders/thumbs/dragon_02_chase_night.jpg" width="280" alt="dragon 02 chase night"></a>
<a href="media/renders/full/dragon_03_chase_sunset.jpg"><img src="media/renders/thumbs/dragon_03_chase_sunset.jpg" width="280" alt="dragon 03 chase sunset"></a>
<a href="media/renders/full/hoard_01_hoard_gold.jpg"><img src="media/renders/thumbs/hoard_01_hoard_gold.jpg" width="280" alt="hoard 01 hoard gold"></a>
<a href="media/renders/full/hoard_02_hoard_ice.jpg"><img src="media/renders/thumbs/hoard_02_hoard_ice.jpg" width="280" alt="hoard 02 hoard ice"></a>
<a href="media/renders/full/hoard_03_hoard_violet.jpg"><img src="media/renders/thumbs/hoard_03_hoard_violet.jpg" width="280" alt="hoard 03 hoard violet"></a>
<a href="media/renders/full/horde_01_horde_moon.jpg"><img src="media/renders/thumbs/horde_01_horde_moon.jpg" width="280" alt="horde 01 horde moon"></a>
<a href="media/renders/full/horde_02_horde_fog.jpg"><img src="media/renders/thumbs/horde_02_horde_fog.jpg" width="280" alt="horde 02 horde fog"></a>
<a href="media/renders/full/horde_03_horde_dusk.jpg"><img src="media/renders/thumbs/horde_03_horde_dusk.jpg" width="280" alt="horde 03 horde dusk"></a>
<a href="media/renders/full/kari_01_studio_side.jpg"><img src="media/renders/thumbs/kari_01_studio_side.jpg" width="280" alt="kari 01 studio side"></a>
<a href="media/renders/full/kari_02_studio_behind.jpg"><img src="media/renders/thumbs/kari_02_studio_behind.jpg" width="280" alt="kari 02 studio behind"></a>
<a href="media/renders/full/kari_03_peak_violet.jpg"><img src="media/renders/thumbs/kari_03_peak_violet.jpg" width="280" alt="kari 03 peak violet"></a>
<a href="media/renders/full/kari_04_peak_rose.jpg"><img src="media/renders/thumbs/kari_04_peak_rose.jpg" width="280" alt="kari 04 peak rose"></a>
<a href="media/renders/full/kari_05_peak_night.jpg"><img src="media/renders/thumbs/kari_05_peak_night.jpg" width="280" alt="kari 05 peak night"></a>
<a href="media/renders/full/kari_06_colossus.jpg"><img src="media/renders/thumbs/kari_06_colossus.jpg" width="280" alt="kari 06 colossus"></a>
<a href="media/renders/full/kari_07_cutout.jpg"><img src="media/renders/thumbs/kari_07_cutout.jpg" width="280" alt="kari 07 cutout"></a>
<a href="media/renders/full/kari_08_crag_defiant.jpg"><img src="media/renders/thumbs/kari_08_crag_defiant.jpg" width="280" alt="kari 08 crag defiant"></a>
<a href="media/renders/full/odin_01_studio_side.jpg"><img src="media/renders/thumbs/odin_01_studio_side.jpg" width="280" alt="odin 01 studio side"></a>
<a href="media/renders/full/odin_02_studio_behind.jpg"><img src="media/renders/thumbs/odin_02_studio_behind.jpg" width="280" alt="odin 02 studio behind"></a>
<a href="media/renders/full/odin_03_sea_storm.jpg"><img src="media/renders/thumbs/odin_03_sea_storm.jpg" width="280" alt="odin 03 sea storm"></a>
<a href="media/renders/full/odin_04_sea_gold.jpg"><img src="media/renders/thumbs/odin_04_sea_gold.jpg" width="280" alt="odin 04 sea gold"></a>
<a href="media/renders/full/odin_05_sea_night.jpg"><img src="media/renders/thumbs/odin_05_sea_night.jpg" width="280" alt="odin 05 sea night"></a>
<a href="media/renders/full/odin_06_colossus.jpg"><img src="media/renders/thumbs/odin_06_colossus.jpg" width="280" alt="odin 06 colossus"></a>
<a href="media/renders/full/odin_07_cutout.jpg"><img src="media/renders/thumbs/odin_07_cutout.jpg" width="280" alt="odin 07 cutout"></a>
<a href="media/renders/full/odin_08_raft_defiant.jpg"><img src="media/renders/thumbs/odin_08_raft_defiant.jpg" width="280" alt="odin 08 raft defiant"></a>
<a href="media/renders/full/surtr_01_studio_side.jpg"><img src="media/renders/thumbs/surtr_01_studio_side.jpg" width="280" alt="surtr 01 studio side"></a>
<a href="media/renders/full/surtr_02_studio_behind.jpg"><img src="media/renders/thumbs/surtr_02_studio_behind.jpg" width="280" alt="surtr 02 studio behind"></a>
<a href="media/renders/full/surtr_03_crater_fire.jpg"><img src="media/renders/thumbs/surtr_03_crater_fire.jpg" width="280" alt="surtr 03 crater fire"></a>
<a href="media/renders/full/surtr_04_crater_dusk.jpg"><img src="media/renders/thumbs/surtr_04_crater_dusk.jpg" width="280" alt="surtr 04 crater dusk"></a>
<a href="media/renders/full/surtr_05_crater_night.jpg"><img src="media/renders/thumbs/surtr_05_crater_night.jpg" width="280" alt="surtr 05 crater night"></a>
<a href="media/renders/full/surtr_06_colossus.jpg"><img src="media/renders/thumbs/surtr_06_colossus.jpg" width="280" alt="surtr 06 colossus"></a>
<a href="media/renders/full/surtr_07_cutout.jpg"><img src="media/renders/thumbs/surtr_07_cutout.jpg" width="280" alt="surtr 07 cutout"></a>
<a href="media/renders/full/surtr_08_ledge_defiant.jpg"><img src="media/renders/thumbs/surtr_08_ledge_defiant.jpg" width="280" alt="surtr 08 ledge defiant"></a>
<a href="media/renders/full/timber_01_timber_gold.jpg"><img src="media/renders/thumbs/timber_01_timber_gold.jpg" width="280" alt="timber 01 timber gold"></a>
<a href="media/renders/full/timber_02_timber_dusk.jpg"><img src="media/renders/thumbs/timber_02_timber_dusk.jpg" width="280" alt="timber 02 timber dusk"></a>
<a href="media/renders/full/timber_03_timber_morning.jpg"><img src="media/renders/thumbs/timber_03_timber_morning.jpg" width="280" alt="timber 03 timber morning"></a>
</p>
</details>

## How it was built

I built this engine in Roblox Studio with AI coding agents (Claude) working from an implementation plan I devised. The
agents followed a specialized set of rules for Roblox development, used custom skills I designed for modeling and
animation, and communicated with Studio via an MCP server. Each completed feature was tracked via Git, and ran through
self-tests, fixed-seed benchmarks and human-in-the-loop testing before being shipped.

- **Architecture:** server-authoritative edits over deterministic, seed-generated terrain. Clients generate natural
  terrain themselves and receive only edits, so bandwidth scales with what players change, not with the world.
- **Rendering:** exact baked pages near the player, a quadtree of height tiles to the map edge, and chunk generation
  on parallel workers under an adaptive frame budget.
- **Requirements:** I set the engine's invariants and acceptance checks: exact blocks near the player, no seams
  between pages, no hole while a page rebuilds, and no visual part per block.
- **Measurement:** every renderer change was A/B benchmarked on a fixed seed against a same-build control, then kept
  or rejected on the numbers.
- **Test and evaluation:** 41 self-test modules, plus playtests of every build. Nothing shipped without my sign-off.
- **Output:** 464 commits and about 144,000 lines of Luau: the engine and a full survival game on it, with creatures,
  a rideable dragon, disasters, crafting, boats, villages and bosses.

**Tools:** Luau, Roblox Studio, Rojo, Blender (Python), Python, Claude Code.

## More work

[Networked Combat Simulation](https://github.com/JamesWilcox-git/networked-combat-simulation): a server-authoritative
first-person combat system for Roblox, with deterministic ballistics and lag-compensated hit validation.
