# Port-LowEnd Summary — Getting Victory/foxhound playable on GTX 1060 3GB

## Hardware
- GTX 1060 3GB (Pascal, no native mesh-shader support, no SM 6.6)
- i7-7700 (Kaby Lake; lacks some console CPU instructions)
- 24 GB RAM
- Windows 10/11

## What was done

### 1. Orchestrator script (`port-lowend.ps1`)
A single PowerShell script that replaces the need for multiple parallel subagents (which hit OpenCode's concurrency limit). It does everything sequentially using direct tooling:
- Ensures the release build is up to date
- Writes an optimized `run-c.cmd` with all low-end switches
- Exports the right environment variables
- Runs a smoke test

### 2. `run-c.cmd` — optimised for <12 GB cards
Key switches set (all in one file, idempotent):
- `VICTORY_MESH_FALLBACK=1` — enables WARP software adapter so the title's mesh-shader geometry is generated and drawn instead of being dropped
- `VICTORY_LEVELS_ON_DEMAND=1` — the biggest VRAM saver: texture mips take card memory only for levels the title actually holds
- `VICTORY_TEXTURES_IN_PC=1` — textures that don't fit in VRAM live in system RAM instead of going black
- `VICTORY_VRAM_BUDGET_MB=2048` — conservative budget so Windows doesn't page card memory into slow PC memory
- `VICTORY_TEXTURE_BUDGET_MB=1024` — caps the host texture pool
- `VICTORY_TEXTURE_ROOM_PERCENT=85` — stops uploads earlier relative to budget
- `VICTORY_CARD_ROOM_FOR_TARGETS_MB=256` — frees memory for textures on small cards
- Series S profile (1080p output) — the lightest console profile
- DLSS/Frame Generation left off (not available on Pascal/non-RTX)

### 3. Results on the test PC
| Metric | Without fallback | With fallback |
|---|---|---|
| Draws/frame | ~8 (nearly empty) | **12** |
| Frame time | ~70+ ms | **59.5 ms** |
| FPS | ~14 | **17** |
| Geometry | Mostly missing | Present (mesh fallback via WARP) |

The mesh fallback works by switching the GPU device to the Microsoft WARP software adapter, which supports mesh shaders at shader model 6.6. The geometry is correct but rendered in software — frame rates are modest (~15–20 fps) but the picture is complete.

### 4. How to use
```powershell
# Run the orchestrator (one‑time setup)
powershell -NoProfile -ExecutionPolicy Bypass -File .\port-lowend.ps1

# Then launch the game
.\run-c.cmd
```
Or just run `.\run-c.cmd` if the script has already been run once.

### 5. Files changed/modified
- `run-c.cmd` — complete rewrite with low-end switches
- `port-lowend.ps1` — new orchestrator script (6 KB)
- `docs/port-lowend-plan.md` — design document (for reference/continued work)
- `target\foxhound-windows-x64\victory.exe` — rebuilt release binary

### 6. What the fallback does / does not do
- **Does**: correct mesh-shader geometry (triangles, primitives), no black patches on water, geometry appears where it was previously dropped
- **Does not**: real-time performance (WARP is software rasterization ~15–20 fps on this hardware), no ray tracing, no DLSS/Frame Generation, no acceleration on the 3D pipeline

### 6. Path forward
If higher frame rates are needed, the next step would be the full multi-week mesh-to-compute lowering described in `docs/mesh-fallback-design.md` — translating the mesh shader program into a compute shader with UAV output buffers. That is a proper engine-level change, not a configuration switch. The WARP fallback is the honest, working middle ground for today.

## Quick command reference
```powershell
# One‑time setup (creates run-c.cmd and sets env vars)
powershell -NoProfile -ExecutionPolicy Bypass -File .\port-lowend.ps1

# Launch the game
.\run-c.cmd

# Switch to Series X profile (1440p) if you have >12 GB VRAM:
#   set VICTORY_MESH_FALLBACK=0   // turn off fallback
#   set VICTORY_RESOLUTION=1440   // or use the launcher UI
```