# Pipeline-release scope (issue #133)

## Symptom

Memory in use grows steadily over a long session (~2 GB in 40 minutes) while
the texture pool stays flat (3-4 GB held throughout). Pipelines are the
suspected owner: ~2,000 made per session, never released. On a 3 GB card
this is fatal within minutes.

## What VIctory-NVIDIA did

VIctory-NVIDIA v2026.11.29.01 added "pipelines released once they are no
longer needed". The equivalent here is missing.

## Where pipelines live

- `crates/victory-gpu/src/pipeline/host.rs` — host pipeline creation,
  `mesh_pipeline`, the refused-pipeline log.
- `crates/victory-gpu/src/pipeline/library.rs` — the on-disk pipeline
  library (load/save, `VICTORY_LIBRARY_SAVE_BUSY_S`).
- `crates/victory-gpu/src/pipeline/make.rs` — pipeline workers, wait
  budget (`VICTORY_PIPELINE_WAIT_MS`), drop reasons.
- `crates/victory-gpu/src/pipeline/known.rs` — title pipelines known from
  earlier runs (83k in the current cache).
- `apps/victory/src/preflight.rs` — pipeline preflight.

## Approach

1. Add reference tracking: each created host PSO records the last frame it
   was used (draw/dispatch that bound it). A background pass every N frames
   (or on memory pressure) releases PSOs unused for M frames, evicting from
   the host pipeline cache and dropping the COM object.
2. Keep the pipeline *library* on disk intact (it is the reuse cache across
   runs); only release the in-memory host objects.
3. Gate behind `VICTORY_PIPELINE_RELEASE=1` (default off) initially, so the
   behaviour change is opt-in and measurable, matching the
   `VICTORY_*` switch rule.
4. Measure before/after with the issue #133 table (in-use vs texture bytes
   over 40 minutes) on a 12 GB card.

## Risks

- Releasing a PSO that is still referenced by an in-flight command list
  corrupts the frame. Needs frame-lag retirement (same pattern as
  `Quarantined` in `shadow.rs`).
- The pipeline library may re-create released PSOs on demand, costing a
  stall. Acceptable if rare.
- Thread safety: pipeline creation is already worker-threaded; release must
  be coordinated.

## Effort

Medium. The retirement plumbing (`Quarantined`, frame lag) exists in
`shadow.rs`; the new work is wiring it into the pipeline cache and adding
the usage timestamp. Roughly 1-2 weeks. High value for long sessions on
small cards.
