# Mesh-shader fallback for cards without mesh shaders

Design note for the work item tracked as Rox-box #13: let a title that draws
geometry with mesh shaders run on a host card that has no mesh shaders
(Pascal and earlier, and any card whose `MeshShaderTier` is not supported).

## Why

`crates/victory-gpu/src/pipeline/host.rs:449` refuses every mesh pipeline with
"the host GPU has no mesh shaders (or no shader model 6.6)" when
`Host::mesh_shaders()` is false. `crates/victory-gpu/src/draw.rs` then drops
those draws (logged as "dropped N without a host pipeline"). On a GTX 1060
this is roughly half of every frame, so the picture is missing most of its
geometry and what remains is slow. There is no setting that helps: it is a
hardware capability gap.

## Strategy

Turn a mesh dispatch into something every card can run:

1. **Compile** the translated mesh program (`HwStage::Ms`, `ms_6_6`,
   `StageIo::Ms` in `crates/victory-shader/src/emit/native.rs`) into a
   compute shader instead of a mesh shader. The compute shader runs the mesh
   program's vertex generation and primitive assembly, writing its outputs
   (vertices, indices, primitive counts) into UAV buffers.
2. **Allocate** an output buffer sized from the mesh program's declared
   limits (max vertices, max primitives, max amplification). Amplification
   is the hard part: the console mesh program may emit up to its limit per
   dispatch, so the buffer must be `limit * sizeof(vertex)` with a
   generation counter, and an overflow path (drop the draw, or split it).
3. **Draw** the generated geometry with an ordinary vertex pipeline (a
   synthetic vertex shader that reads vertices from the UAV buffer by
   `SV_VertexID`, plus the original pixel shader), using an indirect draw
   sized by the primitive count the compute pass wrote.
4. **Gate** everything behind `VICTORY_MESH_FALLBACK=1`, with the present
   refusal behaviour selectable (default off) so nothing changes for cards
   that have mesh shaders.

## Limits

- **Output sizes / amplification.** Mesh shaders can amplify (one input
  vertex -> many output vertices/primitives). The fallback must size buffers
  for the program's declared maxima; pathological amplification either
  overflows (draw dropped) or needs chunking. Unit-test the sizing on
  synthetic limits.
- **SM 6.6 features.** The mesh program may use wave intrinsics and other
  6.6-only operations. The compute translation must either lower them or
  refuse gracefully. On Pascal the compute path is also slower than native
  mesh on Turing, so even a successful fallback will not reach native speed.
- **Primitive types.** Only the primitive topologies the title actually
  uses need support; start with triangles.
- **Indirect draw.** Requires a count buffer and an indirect argument
  buffer; the layer already has indirect infrastructure
  (`crates/victory-gpu/src/indirect/`), so reuse it rather than inventing
  a new path.
- **Descriptor heap.** The compute pass needs UAV descriptors; the layer's
  bindless heaps must have room, or the fallback must allocate its own.

## Where to start

- `crates/victory-gpu/src/pipeline/host.rs:449` — the refusal. Branch on
  `VICTORY_MESH_FALLBACK` and call a new `mesh_pipeline_fallback(...)`.
- `crates/victory-gpu/src/pipeline/host.rs:949` — `mesh_pipeline`, the
  native maker; add the fallback maker next to it.
- `crates/victory-shader/src/emit/mod.rs` — `HwStage::Ms`, `ms_6_6`,
  `StageIo::Ms`: what the program declares (outputs, limits).
- `crates/victory-shader/src/emit/native.rs` — the lowering; add a
  compute-target lowering for the mesh stage.
- `crates/victory-gpu/src/draw.rs` — mesh dispatch issuance (~line 4489,
  5390) and `VICTORY_MESH_TEST` handling; route through the fallback.
- `apps/victory/src/preflight.rs` and `crates/victory-gpu/src/preflight.rs`
  — the "Mesh shaders" item should report "fallback in use" instead of
  "draws left out" when the switch is on.
- `crates/victory-shader/src/native.rs` synth — synthetic mesh program for
  comparison tests.

## Testing without title files

- Force the fallback on a card that *has* mesh shaders with the switch and
  compare the fallback output against the native path in the self-test scene
  (`victory selftest --warp`); the software adapter's mesh-shader support
  must be reported.
- Unit-test buffer sizing on synthetic limits.
- A diagnostics switch that pretends mesh shaders are absent
  (`VICTORY_MESH_SHADERS=0` or similar) so the fallback can be exercised on
  development hardware.

## Realistic assessment

Even a complete fallback does not make this title playable on a GTX 1060:
the mesh work moves to compute on the same weak Pascal ALUs, the 3 GB VRAM
wall remains (~5 GB of textures over a 2 GB budget), and the i7-7700
caps frame preparation near 7-10 fps. The fallback's value is completeness
(geometry appears) and correctness (a reference implementation), not speed.
It is a multi-week project and should be scheduled as such, not treated as a
setting.
