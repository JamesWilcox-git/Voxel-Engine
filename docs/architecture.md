# Architecture

## Overview

| Layer | Runs on | Holds |
| --- | --- | --- |
| shared | server and every client | chunk storage, the deterministic world generator, the wire and persistence codecs, voxel queries and raycasts, material traits |
| server | server | the authoritative edit overlay, mining and building validation, chunk replication, persistence |
| client | each player | worker-thread generation, the near and far terrain renderers, local collision, input |

388 Luau modules, about 144,000 lines, with 41 self-test modules.
