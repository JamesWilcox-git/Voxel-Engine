# Voxel Engine

A streamed, server-authoritative voxel engine for Roblox, written in Luau, and the Viking survival game built on it.

<p align="center"><img src="media/gameplay-flyover.webp" width="720" alt="Gliding from a tower across the island"></p>
<p align="center"><sub>Gliding from a tower across the island (2x speed): exact blocks near the player, far terrain to the horizon.</sub></p>

- A 1024 x 1024 x 192-block world generated from a seed on parallel worker threads.
- The server owns every edit. Natural terrain is never sent: clients generate it, and receive only edits.
- Exact block meshes near the player, and a quadtree of height tiles out to the edge of the map.
- Edits persist as sparse per-chunk overlays with revisions and optimistic merges.
- 41 self-test modules, and fixed-seed A/B benchmarks for every renderer change.
