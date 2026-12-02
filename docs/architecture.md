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
- Caves are noise tunnels and rooms with an early-out bound, so most chunks skip the cave pass
  ([CaveGenerator.luau](../samples/shared/CaveGenerator.luau)).
