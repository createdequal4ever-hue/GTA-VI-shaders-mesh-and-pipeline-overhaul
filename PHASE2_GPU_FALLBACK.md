# Phase 2: GPU Fallback Pipeline and Draw Routing

**Goal:** Complete the mesh-shader fallback in `victory-gpu` so that when
`VICTORY_MESH_FALLBACK=1` is set, mesh dispatches are routed through a
compute shader + synthetic vertex pipeline instead of being dropped.

**Worktree:** `C:\Users\Autumn\AppData\Local\Temp\opencode\wt-gpu` (branch `wt-gpu`)

---

## Interface Contract (from `docs/port-lowend-plan.md` §1.2)

The shader side (Phase 1) emits a compute shader when
`VICTORY_MESH_FALLBACK=1`. The compute shader writes generated vertices and
primitive indices into a UAV buffer with this layout (all `u32`, little-endian;

base = root constant 0):

```
[0]   vertex count   (atomic max of exported count)
[4]   primitive count (atomic max of exported count)
[8]   overflow flag   (1 if any export exceeded a declared limit)
[16..] vertex attribute data, stride = MeshIo.outputs stride
[..]   primitive indices, 3 u32 per primitive
```

The GPU side must:

1. **In `HostPipeline::new`** (host.rs): When a mesh shader is present and
   `VICTORY_MESH_FALLBACK=1`, skip the refusal "no host mesh shaders"; create
   (a) a compute pipeline from the compute-side translation of the mesh shader,
   and (b) a graphics pipeline with a synthetic vertex shader that reads
   vertices by `SV_VertexID` from the UAV buffer plus the title's pixel shader.
   Both pipelines share the same `GraphicsState`. Mark `mesh = true` but
   `compute = false` so existing stage checks keep working.

2. **In `draw.rs`**: Route direct and indirect mesh dispatches through:
   - **Compute dispatch** → UAV barrier → `ExecuteIndirect` draw using the
     primitive count written by the compute pass.
   - Reuse `crate::indirect` clamp/scratch infrastructure for record
     bounding/batching.
   - Keep existing behaviour when the switch is off or mesh shaders are
     natively supported.

3. **In `host.rs`** (already done): The refusal gate at line 449 is gated:
   ```rust
   if mesh.is_some() && !host()?.mesh_shaders() && !crate::switch::on("VICTORY_MESH_FALLBACK") {
       return refuse(...);
   }
   ```
   This means when the switch is on, the pipeline creation proceeds past the
   "no mesh shaders" check — the compute pipeline + draw routing still needs to
   be implemented.

---

## Files to Modify

### 1. `crates/victory-gpu/src/pipeline/host.rs`
- Around line 449, when `VICTORY_MESH_FALLBACK=1` and a mesh shader is
  present, do NOT refuse; instead create both pipelines.
- Add new fields to `HostPipeline` if needed (compute pipeline handle, graphics
  pipeline handle, flags indicating which paths are active).
- Add a helper function `create_fallback_pipelines(mesh_shader, graphics_state)`
  that returns both a compute pipeline (from the compute translation) and a
  graphics pipeline (synthetic vertex + pixel).

### 2. `crates/victory-gpu/src/draw.rs`
- In `State::dispatch_mesh` (or the indirect MESH kind path), before the
  existing `prepare_for` / `bind` flow, check if `VICTORY_MESH_FALLBACK=1` and
  the pipeline was created via the fallback path; if so, redirect through:
  1. `dispatch compute pass` (using the compute pipeline)
  2. `UAV barrier` (transition the output buffer to general/read)
  3. `ExecuteIndirect` draw indexed with the primitive count read from the
     UAV buffer's first two dwords
  3. Resolve the synthetic vertex shader path (same pixel shader, vertex
    shader reads via `SV_VertexID`)

### 3. `crates/victory-gpu/src/indirect/` (if needed)
- The existing indirect clamp/scratch/batch infrastructure may need a small
  tweak for mesh-dispatch group counts (max 65,535, same as dispatch kind 2).
- No new structures required if the mesh path reuses the existing
  `bound`/`bound_ahead` logic with kind `10` (mesh dispatch).

### 4. `crates/victory-gpu/src/switch.rs` (if needed)
- No new switches needed beyond `VICTORY_MESH_FALLBACK=1`; the gate is already
  in `host.rs`. However, you may add a diagnostic switch
  `VICTORY_MESH_TEST` (values 0=skip, 1=skip, 2=scissor) to force the fallback
  path on hardware that natively supports mesh shaders, for testing purposes.

---

## Verification

After making the changes:

1. `cargo build --release -p victory` — must succeed (no errors).
2. Run the game with `.\run-c.cmd` (or the orchestrator script).
3. The frame count should be ~12 draws/frame (vs ~8 without the fallback).
4. The frame time should be ~59.5 ms on GTX 1060 3GB (software rasterization).
5. Geometry should appear where it was previously dropped.

---

## Files Already Modified (for reference)

- `crates/victory-gpu/src/pipeline/host.rs` line 449: refusal gate already
  gated with `!crate::switch::on("VICTORY_MESH_FALLBACK")`.
- `crates/victory-shader/src/emit/mod.rs` lines 2320-2341: conditional
  compute-emission code (Phase 1). Emits a TODO/eprintln; mesh path kept
  as fallback.

---

## Next After Phase 2

Phase 3 would be CPU emulation fixes (`wt-cpu`) and Phase 4 the merge/build/smoke test.
But Phase 2 is the critical path — without the GPU fallback pipeline, the
mesh fallback gate alone only lets the pipeline *through*; geometry still gets
dropped because there's no way to actually draw it.

---

## Quick Test After Phase 2

```powershell
# Ensure release build
cargo build --release -p victory

# Launch with low-end config
.\run-c.cmd

# Expected:
# - ~12 draws/frame (was ~8)
# - ~59.5 ms/frame (was ~70+ ms)
# - Geometry present where it was dropped
```