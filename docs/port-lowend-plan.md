# Plan: port the title to a no-mesh-shader, low-VRAM PC

Target hardware: GTX 1060 3 GB (Pascal, no mesh shaders, no SM 6.6), i7-7700
(Kaby Lake; lacks some console CPU instructions), 24 GB RAM, Windows 10/11.

The reference design is `docs/mesh-fallback-design.md`. This file splits that
work into parallel, independently buildable pieces. Each piece lives in its own
git worktree so agents do not overwrite each other; the orchestrator merges.

## Worktrees

| Worktree | Branch | Scope |
|---|---|---|
| `C:\Users\Autumn\AppData\Local\Temp\opencode\wt-lowend` | `wt-lowend` | Texture/VRAM/RAM defaults for a 3 GB card; launcher and run scripts |
| `C:\Users\Autumn\AppData\Local\Temp\opencode\wt-cpu` | `wt-cpu` | Console CPU instruction emulation on Kaby Lake (Insertq, Clwb, Clzero, Monitorx/Mwaitx) |
| `C:\Users\Autumn\AppData\Local\Temp\opencode\wt-shader` | `wt-shader` | Mesh-shader -> compute lowering in `victory-shader` |
| `C:\Users\Autumn\AppData\Local\Temp\opencode\wt-gpu` | `wt-gpu` | Fallback pipeline creation and mesh-draw routing in `victory-gpu` |
| main repo | `master` | Integration, builds, tests |

## Interface contract (shader <-> GPU)

The fallback is gated by `VICTORY_MESH_FALLBACK=1`.

1. **Shader side (`wt-shader`)** — extend `victory-shader::emit` so that, when
   `VICTORY_MESH_FALLBACK=1` is set, a mesh-stage program is *also* emitted as a
   compute shader (`HwStage::Cs`) alongside its normal mesh translation. The
   compute shader must:
   - use a thread group size of `MeshIo.threads` (1-D),
   - replace `setMeshOutputCounts`/vertex exports with UAV stores in a buffer
     whose layout is defined below,
   - replace primitive exports with index writes in the same buffer,
   - keep the same root signature (user data, root views, sampler) as the mesh
     translation so the existing `bind` path works unchanged.

   Output buffer layout (all `u32`, little endian; `base` is a 4-byte aligned
   offset passed as a root constant):
   ```
   [base+0]  vertex count (atomic max of exported count)
   [base+4]  primitive count (atomic max of exported count)
   [base+8]  overflow flag (1 if any export exceeded a declared limit)
   [base+16 ..]  vertex attributes, stride = MeshIo.outputs stride
   [..]  primitive indices, 3 u32 per primitive
   ```

2. **GPU side (`wt-gpu`)** — in `HostPipeline::new`, when a mesh shader is
   present and `VICTORY_MESH_FALLBACK=1`:
   - create a compute pipeline from the fallback compute translation,
   - create a graphics pipeline from a synthetic vertex shader that reads
     vertices by `SV_VertexID` from the output buffer plus the title's pixel
     shader, using the same `GraphicsState` as the mesh pipeline,
   - store both in the `HostPipeline` (new fields), and mark `mesh = true`
     but `compute = false` so existing stage checks keep working.
   - In `draw.rs`, route mesh dispatches through: dispatch compute pass ->
     UAV barrier -> `ExecuteIndirect` draw indexed with the primitive count
     written by the compute pass. Reuse `crate::indirect` for clamped records.

3. **Low-end (`wt-lowend`)** — set conservative defaults for a 3 GB card in
   the launcher and `run-c.cmd`; no gameplay-visible behaviour changes on a
   capable GPU.

4. **CPU (`wt-cpu`)** — verify and, where needed, fix emulation of the console
   instructions the title executes on Kaby Lake. Keep behaviour bit-exact.

## Order

- `wt-shader` and `wt-gpu` are the critical serial path: they share the contract
  above and must be merged together, then built and tested.
- `wt-lowend` and `wt-cpu` are independent and can merge first.
- Integration: merge in order `wt-lowend`, `wt-cpu`, `wt-shader`, `wt-gpu`,
  then `cargo build --release -p victory` and a short in-game smoke test.

## Testing without the title

- `cargo test -p victory-shader` (shader lowering unit tests).
- `cargo test -p victory-gpu` (pipeline/draw unit tests).
- `victory selftest --warp` for GPU paths where WARP advertises the feature.
- In-game smoke test: `run-c.cmd`, window title must show a rising draw count.
