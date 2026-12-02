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
