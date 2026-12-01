# Plan: Compute shader emission in victory-shader (mesh intrinsics → UAV stores)

Goal: when `VICTORY_MESH_FALLBACK=1`, a mesh-stage program is emitted as a
*compute* shader (`HwStage::Cs`) whose generated vertices, primitive indices and
counts land in the UAV buffer defined by the shader↔GPU contract, instead of
using mesh-shader exports (`setMeshOutputCounts`, `storeVertexOutput`,
`storePrimitiveOutput`, `emitIndices`).

This is the first item of `docs/mesh-fallback-design.md` and is the critical
path for the low-end port. It is large; this plan splits it into independently
buildable, testable passes. Each pass must keep `cargo test -p victory-shader`
green and must not regress the non-fallback (mesh) path, which stays the
default.

## Contract (from docs/port-lowend-plan.md §1.2)

Output buffer, all `u32`, little-endian, `base` = root constant 0 (dword index):

```
[base+0]  vertex count    (atomic max of exported count)
[base+4]  primitive count (atomic max of exported count)
[base+8]  overflow flag   (1 if any export exceeded a declared limit)
[base+16 ..] vertex attributes, stride = MeshIo.outputs stride (dwords)
[..]      primitive indices, 3 u32 per primitive
```

Compute shader requirements:
- thread group size = `MeshIo.threads` (1-D);
- same root signature / user data / descriptors / samplers as the mesh
  translation, so the existing `bind` path works unchanged;
- root UAV 0 (or a documented slot) is the output buffer; the host binds the
  fallback UAV buffer there.

## Pass 0 — Already done (this session)

- `translate_plain` and `triangle_mesh_to` relabel `HostShader.stage` to
  `HwStage::Cs` when `VICTORY_MESH_FALLBACK=1`.
- `VICTORY_MESH_FALLBACK` added to the shader cache build fingerprint.
- Stub `eprintln!`/TODO removed from `triangle_mesh_to`.

This pass keeps DXIL as a mesh shader (validates) but reports Cs stage. It is
a placeholder only.

## Pass 1 — Lowering flag and mesh-stage I/O conversion (no codegen change)

1. Add a lowering flag `Lower::mesh_fallback: bool`, set from
   `VICTORY_MESH_FALLBACK` in `translate_plain`/`emit` when `native.stage ==
   HwStage::Ms`. Thread it through `lower::Parts`.
2. When the flag is on, convert `NativeProgram.io` from `StageIo::Ms(MeshIo)`
   to a new `StageIo::MsFallback(MeshIo)` (or keep Ms but mark the flag) so
   the rest of the pipeline can branch. Add the variant to `StageIo` in
   `native.rs`.
3. Keep `s.mesh = Some(...)` so `mesh_prologue` still runs and the declared
   maxima/limits are computed; but the prologue must not emit
   `setMeshOutputCounts` or `emitIndices` (those are mesh intrinsics). Gate
   those calls on `!mesh_fallback`.
4. Tests: unit-test the conversion and that maxima survive.

Deliverable: translation still produces a mesh shader DXIL, but lowering knows
it is in fallback mode. No behaviour change yet.

## Pass 2 — Compute entry point and thread-group size

1. In `bitcode.rs`/`container.rs`, when `native.stage == HwStage::Cs` and
   `mesh_fallback`, emit the DXIL as a compute shader (`cs_6_6`) with
   `[numthreads(MeshIo.threads, 1, 1)]`, wave size optional (console wave64
   only when the host supports 64 lanes).
2. Ensure `Shader::threads = Some([threads,1,1])` is set (already done via
   `StageIo::Cs` path; for the MsFallback variant set it explicitly).
3. The root signature stays identical (same `UserData`, root views, samplers).
   Add the fallback UAV as root UAV 0 in `root_uavs` so the codegen can store
   to `u0`. The host will bind the output buffer there.
4. Tests: validator accepts the compute DXIL on Windows.

## Pass 3 — Replace vertex exports with UAV stores

1. In `Lower::export`, when `mesh_fallback`:
   - Do not call `storeVertexOutput`/`storePrimitiveOutput`.
   - Instead, for each `(output_id, col, value)` that would have been stored,
     compute the destination dword offset:
       `vertex_base = 16/4 (4 dwords header) + vertex_index * stride_dwords + output_offset`,
     where `stride_dwords = MeshIo.outputs stride` (sum of output cols), and
     `output_offset` is the cumulative column of that output element.
   - Emit a `buffer_store_dword` (or typed store) to the UAV at that offset,
     with the exported value. Use the same value conversion (f16→f32, etc.)
     as today.
   - Track the maximum vertex index written; after all stores, atomically
     update `[base+0]` with `max(current, vertex_index+1)` via an atomic max
     on the UAV (SM 6.6 `InterlockedMax`).
2. `setMeshOutputCounts` becomes: write vertex count and primitive count to
   `[base+0]`/`[base+4]` (atomic max) and set overflow if either exceeds its
   declared limit. Since the console's counts come from one lane's allocation
   request, keep the current "maxima as counts" shortcut (already used) but
   emit it as UAV stores.
3. Tests: synthetic triangle mesh produces a compute shader that validates and
   whose buffer contents match the mesh path's vertex positions.

## Pass 4 — Replace primitive exports with index writes

1. In `Lower::emit_indices` (called for `Target::Primitive` exports), when
   `mesh_fallback`:
   - Do not call `emitIndices`.
   - Compute primitive dword offset:
       `prim_base = (16/4) + max_vertices*stride_dwords + primitive_index*3`.
   - Store the three indices as `buffer_store_dword` to the UAV.
   - Atomically update `[base+4]` with `max(current, primitive_index+1)`.
   - Apply the same culling logic (culled primitives write (0,0,0) or are
     skipped) as today; keep the `written` vertex bound check.
2. Overflow: if `primitive_index >= max_primitives` or any index >=
   `max_vertices`, set `[base+8] = 1`.

## Pass 5 — Culling, edge flags and clip distances

1. Port the culling bit (bit 31 of the prim export) to the compute path: a
   culled primitive writes indices (0,0,0) and does not count.
2. Clip/cull distances (`pos1`/`pos2`) are part of the vertex attributes
   already (they are outputs), so no extra work beyond Pass 3.
3. Edge flags (bits 9/19/29) are ignored on the host (console never exports
   primitive id/cull flag), so drop them as today.

## Pass 6 — Host side: bind UAV buffer and read counts

(GPU side, `wt-gpu`; depends on Pass 2's root UAV slot.)

1. `mesh_pipeline_fallback` in `crates/victory-gpu/src/pipeline/host.rs`:
   - Build a compute PSO from the fallback compute DXIL (root signature
     identical to the mesh one plus the UAV buffer as root UAV 0).
   - Build a graphics PSO with a synthetic vertex shader reading vertices by
     `SV_VertexID` from the UAV buffer + the title's pixel shader, using the
     same `GraphicsState`.
2. `draw.rs`: route mesh dispatches through compute dispatch → UAV barrier →
   `ExecuteIndirect` draw sized by `[base+4]`. Reuse `crate::indirect`.
3. Buffer sizing from `MeshIo` maxima: `size = 16 + max_vertices*stride*4 +
   max_primitives*3*4` bytes, with a generation counter and overflow drop.
4. Gate behind `VICTORY_MESH_FALLBACK=1` (already gated).

## Pass 7 — Tests and validation

1. `cargo test -p victory-shader` green in both env settings.
2. New unit tests:
   - `mesh_fallback_stage_is_cs`: with env var set, `triangle_mesh` returns
     `HwStage::Cs`.
   - `mesh_fallback_validates`: the DXIL validates as a compute shader
     (Windows).
   - `mesh_fallback_buffer_layout`: synthetic maxima produce the documented
     byte size.
3. `victory selftest --warp` on a mesh-capable card compares fallback output
   against the native path.
4. In-game smoke test: `run-c.cmd`, geometry appears, draw count rises.

## Ordering and risk

- Passes 1–2 are safe and additive; they can merge first.
- Passes 3–4 are the risky ones (codegen); keep them behind the env var and
  fall back to the mesh path on any lowering error.
- Pass 5 is small follow-up.
- Pass 6 depends on Pass 2's root-UAV slot choice; coordinate with `wt-gpu`.
- If a pass fails to lower a particular mesh program, refuse gracefully
  (return `ShaderError::Unsupported`) so the draw is dropped rather than
  crashing, matching current behaviour for unsupported programs.

## Files to touch

- `crates/victory-shader/src/native.rs` — `StageIo::MsFallback` variant
  (or reuse `Ms` + flag).
- `crates/victory-shader/src/emit/lower.rs` — `mesh_fallback` flag,
  `mesh_prologue`, `export`, `emit_indices`.
- `crates/victory-shader/src/emit/mod.rs` — `translate_plain`,
  `triangle_mesh_to`, emit wrapper, cache fingerprint (already partly done).
- `crates/victory-shader/src/emit/bitcode.rs` / `container.rs` — compute
  entry point when fallback.
- `crates/victory-gpu/src/pipeline/host.rs` — `mesh_pipeline_fallback`
  (Pass 6).
- `crates/victory-gpu/src/draw.rs` — routing (Pass 6).
- Tests in `crates/victory-shader/src/emit/mod.rs`.

## Out of scope for this item

- CPU emulation (wt-cpu), VRAM defaults (wt-lowend), and the GPU pipeline
  beyond the contract above (wt-gpu owns those).
- Performance: fallback is for completeness/correctness, not speed.
