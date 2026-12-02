# Architecture

## Overview

| Layer | Runs on | Holds |
| --- | --- | --- |
| shared | server and every client | chunk storage, the deterministic world generator, the wire and persistence codecs, voxel queries and raycasts, material traits |
| server | server | the authoritative edit overlay, mining and building validation, chunk replication, persistence |
| client | each player | worker-thread generation, the near and far terrain renderers, local collision, input |

388 Luau modules, about 144,000 lines, with 41 self-test modules.

## World model

- The map is finite: 1024 x 1024 blocks horizontally and 192 blocks tall.
- Storage chunks are 8 x 8 x 8. Each is a dense 512-byte buffer with one byte of material per cell; 0 is air.
- Natural terrain is a pure function of the seed and the generator, palette and world versions. It is never stored
  and never sent.
- Player edits live in a sparse overlay per chunk: a 64-byte removed-cell bitmask, a table of placed cells, an
  optional 16-bit block state, a revision that only goes up, and a 128-entry operation log.
- Clients keep generated chunks in an intrusive LRU of 12,288 buffers (about 6 MiB).

## Generation

- One seed per server. The generator produces an archipelago of themed lands, ridged-multifractal mountains, six
  surface biomes, noise caves with rooms, ores, ruins, towers, strongholds, a volcano and floating islands.
- Clients generate chunks on 4 Actors (2 on touch devices) running in parallel Luau
  ([ChunkGenerationWorker.client.luau](../samples/client/ChunkGenerationWorker.client.luau)). Chunk coordinates go in;
  one packed buffer of finished chunks comes back.
- Each worker takes batches of 24 jobs inside a 4 ms frame budget. The budget drops to 70% after a late frame and
  grows by 5% per on-time frame, up to twice the base.
- Caves are tunnel and room noise fields evaluated one at a time per voxel, stopping as soon as the answer is
  settled; most solid voxels need one or two of the three fields
  ([CaveGenerator.luau](../samples/shared/CaveGenerator.luau)).

## Near renderer

- The world near the player is drawn as full-height pages of 32 x 192 x 32 blocks, each one static mesh.
- Face extraction uses a 256 x 256 face-visibility table, skips empty layers four bytes at a time and packs each
  visible face into one 32-bit record of voxel, material and face
  ([PageFaceExtractor.luau](../samples/shared/PageFaceExtractor.luau)).
- A page is built in an `EditableMesh`, baked with `CreateDataModelContentAsync`, and turned into a `MeshPart` with
  collision and queries off. The `EditableMesh` is destroyed after the bake, so no mutable mesh memory is held.
- Pieces over 14,000 triangles (the engine limit is 20,000) are halved recursively.
- Swaps are atomic: the new page is staged and preloaded, and the old one is destroyed only after its replacement has
  drawn a frame. An edit rebuilds its page and any page sharing a face with it.
- A page being dug keeps its `EditableMesh` and skips the bake until digging stops there, so mining costs one bake
  instead of one per block.
- Up to 86 pages are visible and 107 more are cached outside the workspace for instant return, evicted least
  recently used.

## Far terrain

Beyond the exact pages the whole map is drawn as a quadtree of height-only tiles.

- Root tiles are 256 blocks wide and leaves 32. A tile splits while the player is closer than 0.75 x its width, or
  while it touches the exact window.
- Cells are 8, 4, 1 and 1 blocks for 256, 128, 64 and 32-block tiles, and heights snap to coarser steps with
  distance, so distant faces merge.
- The exact window is 3 x 3 pages, snapped to the leaf grid so every leaf tile is wholly inside or wholly outside it
  and the two renderers never overlap.
- Tiles are built on the workers, baked with their own small texture, and capped at 6,000 quads per mesh
  ([FarTerrainMeshBuilder.luau](../samples/client/FarTerrainMeshBuilder.luau)).

## Networking and validation

- The server sends edits, never terrain. A chunk request whose revision matches gets "unchanged"; otherwise a
  snapshot of its edits. Live edits go out as deltas batched every 50 ms.
- Each player has an interest radius of 12 chunks horizontally and 24 vertically. Requests are capped at 5,200 chunks
  with a 0.1 s cooldown, and replies at 1 MiB.
- Placed cells go over the wire as whichever is smallest: a 3-byte list, a 4-bit packing or an 8-bit packing
  ([ChunkWireCodec.luau](../samples/shared/ChunkWireCodec.luau)).
- Mining is held and timed on the server. Reach (28 studs), the hit face and the block are checked against the
  authoritative world when it starts and again when it completes.
- Placement checks reach, face adjacency, overlap with characters and a per-player cap, and drops duplicate
  operation IDs.

## Persistence

- Only edits are saved: removed cells, placed cells with their owner, and feature state.
- Every chunk carries a revision. Saves merge with optimistic concurrency and report each chunk as inserted, updated,
  idempotent, conflicting or corrupt ([ChunkPersistenceMerge.luau](../samples/shared/ChunkPersistenceMerge.luau)).
- The world is stored in shards of 4 x 4 x 4 chunks, up to 3.5 MB each, autosaved every 20 s in batches of 32. The
  store's namespace is keyed by world epoch, seed, generator, palette and chunk size, so a generator change can never
  apply old edits to new terrain.

## Collision and interaction

- Render meshes never collide. Physics uses a player-centred window of 7 x 12 x 7 blocks, merged into at most 64 box
  parts and refreshed every 0.08 s ([GreedyVoxelBoxes.luau](../samples/shared/GreedyVoxelBoxes.luau)).
- Mining and placing pick their block with a grid-stepping (DDA) raycast over the voxel data.

## Texture atlas

- One 1024 x 1024 atlas of 11 x 11 cells. Each 16-pixel tile is scaled to 80 pixels with 6 pixels of edge extrusion
  and a half-texel UV inset, so mipmaps never bleed between tiles.
- Colour, roughness, normal and emissive maps share the layout.

## Measurements

Renderer changes were kept or rejected on fixed-seed A/B benchmarks against a same-build control.

| Change | Result |
| --- | --- |
| Chunk generation on 4 Actors | full column build 164 ms to 109 ms; main-thread scan CPU down 63% |
| Packed face extraction | builder time 104 ms to 64 ms; throughput up 19.5% |
| Intrusive LRU for the chunk cache | 13.7 us to 0.84 us per eviction |
| One opaque atlas instead of two | 19.7% and 25.9% more pages per second over two runs |

In a long Studio playtest after the far terrain landed: about 60 fps on average, 62 draw calls and 78,000
triangles on screen.

## Testing

- 41 self-test modules with assertions, run in Studio edit mode
  ([GreedyVoxelBoxesSelfTest.luau](../samples/tests/GreedyVoxelBoxesSelfTest.luau)).
- Codecs are round-trip tested. The packed chunk snapshots matched the old sampler on 64,152 checked values, across
  natural, mined, placed and negative-coordinate chunks, before they replaced it.
