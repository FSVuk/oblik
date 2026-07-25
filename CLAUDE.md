# CLAUDE.md — Zemljar (Земљар)

> **Zemljar** (*ZEM-lyar*): a coined South Slavic trade-name — *zemlja* (earth) + *-ar*
> (artisan suffix, as in *zidar*/mason, *klesar*/stonecarver). The earth-wright.
> The zemljar carves the zemlja to make the zemljovid (the map).

Zemljar is the internal terrain editor for **Vanzemala**, a Kenshi-inspired tactics RPG
(Godot frontend, Rust simulation backend). Read this entire file before your first action
in this repo.

---

## 1. What Zemljar is — and is not

**Is:**
- A standalone desktop app for one user (Alex) to sculpt and paint the Vanzemala world.
- A Godot 4 project whose "game" is the editor. Terrain3D is the terrain engine underneath;
  Zemljar is a custom UI and workflow layer driving Terrain3D's runtime API.
- The **only writer** of the shared terrain data. The game (vz-godot) and the sim exporter
  are readers.

**Is not:**
- The game. No gameplay code lives here.
- A general-purpose tool. No multi-user features, no plugin system, no configurability
  beyond what Alex needs.
- A Godot **EditorPlugin**. Everything runs at runtime in a normal scene. Do not write
  `@tool` scripts or EditorPlugin code for core features.
- A terrain engine. Never reimplement rendering, LOD, or splat blending — Terrain3D owns those.

---

## 2. Prime directive: the Tired-Alex Test

Alex uses Zemljar in short evening sessions after 8–10 hour workdays. Every feature and
every UI decision must pass this test:

> **Can a mentally exhausted person open the app cold after two weeks away and be
> productively sculpting within 60 seconds, with zero relearning?**

Consequences, in priority order:
1. **Never lose work.** Autosave is mandatory from M1 onward. Crash = at most N minutes lost.
2. **Stable muscle memory.** Once a hotkey ships (end of M2), it never moves without Alex's
   explicit sign-off.
3. **No modal mazes.** Prefer always-visible panels and single-key mode toggles over nested
   menus and dialogs.
4. **Fast boot.** Launch → last camera position → brush in hand. No project pickers or splash
   flows on the happy path.
5. **When in doubt, cut scope.** A smaller tool Alex actually uses beats a complete tool
   he bounces off.

---

## 3. Hard constraints

| Constraint | Value |
|---|---|
| Engine | Godot 4.x — **match vz-godot's pin exactly** (see Open Items). Terrain3D 1.0.2 is verified on 4.4–4.6. **Never 4.7+** until Terrain3D confirms support. |
| Terrain system | Terrain3D **v1.0.2-stable** (TokisanGames), vendored in `addons/terrain_3d/`, treated as **read-only**. Never modify addon files; workarounds go in our code + `KNOWN_ISSUES.md`. |
| Language | **Typed GDScript only.** No C# (avoids the .NET editor build). Rust lives in vz-sim, not here. |
| Region size | **1024** (set at world creation; effectively permanent — changing it requires the export/reimport roundtrip in §7.4). |
| Vertex spacing | **1.0 m — FROZEN at M4 (Alex, 2026-07-25)**; `WorldIO.VERTEX_SPACING` constant, stamped into the export manifest. Changing it laterally rescales the entire world. |
| World ceiling | 32×32 region grid × 1024 m = **32.77 km per side (~1,074 km²)**. Sparse: regions exist only where created. |
| Texture slots | Max **32** (IDs 0–31), driven entirely by `materials.json`. |
| Dependencies | No new third-party addons or external services without asking Alex first. |

---

## 4. Architecture: one repo, two doors

- **Door 1 — the exported binary** (`zemljar` / `zemljar.exe`): Alex's daily driver. One
  window: 3D viewport + tool UI. This is the product.
- **Door 2 — the project opened in the Godot editor**: the development workbench and
  "Look Lab" for shader/lighting experiments on throwaway scenes. Free because Zemljar is
  a Godot project; requires no plugin work.

Process model: Zemljar and the Godot editor (open on vz-godot) may run simultaneously —
they are independent processes sharing a data directory on disk. **Convention: Zemljar owns
all writes to terrain data.** Never build anything that assumes exclusive filesystem locks.

Data flow:

```
materials.json ──▶ Zemljar (author: sculpt / paint / tint)
                      │
                      ▼
        Terrain3D region files  ◀── single source of truth (shared world dir)
                      │
        ┌─────────────┴─────────────┐
        ▼                           ▼
  vz-godot loads natively     Zemljar exporter ──▶ export bundle (§7.3)
  (same Terrain3D data)                                  │
                                                         ▼
                                        vz-sim (Rust) reads EXR/PNG/JSON only.
                                        Rust never parses Godot resources.
```

---

## 5. Repo layout

```
zemljar/
├── CLAUDE.md                  # this file
├── KNOWN_ISSUES.md            # Terrain3D quirks + our workarounds
├── project.godot
├── addons/terrain_3d/         # vendored v1.0.2 — READ-ONLY
├── src/
│   ├── main.tscn / main.gd    # app shell: viewport + UI + mode manager
│   ├── camera/                # fly cam, ortho toggle, bookmarks
│   ├── modes/                 # sculpt_mode.gd, material_mode.gd, prop_mode.gd, (color_mode.gd)
│   ├── brush/                 # brush state, cursor decal, Terrain3DEditor driver
│   ├── undo/                  # snapshot-based history (§8)
│   ├── io/                    # world open/save, autosave, importer, exporter
│   └── ui/                    # panels, palette dock, minimap, toasts
├── look_lab/                  # Door-2 experiment scenes (never shipped in export)
├── settings.template.json     # committed template
└── settings.json              # user-local, gitignored (§7.2)
```

Terrain data does **not** live in this repo. Proposed home: `<vz-godot>/world/terrain/`
(versioned with the game); exports to `<vz-godot>/world/export/`. Confirm paths with Alex
at M0 (Open Items).

---

## 6. Terrain3D integration notes (verified against 1.0.2 docs)

**Golden rule: verify every API signature before use.** Sources, in order: Godot's built-in
help (F1) with the addon installed; `addons/terrain_3d` doc comments; the GitHub repo's
`doc/` sources; https://terrain3d.readthedocs.io/en/stable/. **Never guess signatures** —
if a call errors, re-check the docs before restructuring code.

Verified touchpoints:

- **Brushing** — `Terrain3DEditor` is the same C++ brush engine the Godot editor plugin
  uses, fully exposed at runtime:
  `set_terrain()`, `set_tool()`, `set_operation()` (add/subtract/etc.),
  `set_brush_data({...})` (verify exact dict keys in docs),
  then per stroke: `start_operation(pos)` → `operate(pos, camera_direction)` each frame →
  `stop_operation()`.
- **Cursor** — `terrain.get_intersection(src_pos, direction)`: GPU raycast against terrain,
  **no physics/collision needed**. It reserves a render layer for the cursor mechanism
  (default 32) — never use that layer for app geometry.
- **Point queries** — on `terrain.data` (Terrain3DData): `get_height(gpos)`,
  `get_control_base_id(gpos)`, `get_control_overlay_id(gpos)` (IDs 0–31),
  `get_control_scale(gpos)`, `get_color(gpos)`. Out-of-region queries return NAN/UINT32_MAX
  sentinels — always handle them.
- **Texture slots** — managed through `Terrain3DAssets` holding `Terrain3DTextureAsset`
  entries; **slot index = material ID (0–31)**. Zemljar rebuilds/updates this list from
  `materials.json` on load and on any change (verify exact asset API names in docs first).
- **Bulk / procedural edits** — `set_pixel` is fine for a few pixels; for thousands, get the
  region (`Terrain3DRegion.get_map(type)`), edit the `Image` directly, then call
  `update_maps()`. This is the injection point for future procedural operators.
- **Import/Export** — `data.export_image(file_name, map_type)` supports r16/raw, exr, jpg,
  png, webp, res, tres. **EXR heights are real values in meters, not normalized**; r16 is
  normalized 0–65535 and does not store dimensions or min/max. Export covers the smallest
  rectangle around all active regions. Import positions round to the nearest `region_size`.
- **Map formats** — height: 32-bit float (FORMAT_RF). Control: uint32 bitfield (base ID,
  overlay ID, blend, flags) — documented on the "Control Map Format" docs page; prefer the
  decoded getters above over manual bit-twiddling. Color: RGBA where **alpha = wetness/
  roughness modifier**, exportable as lossless PNG/WebP.
- **Collision** — not needed for editing (cursor is physics-free). Leave disabled unless a
  feature specifically requires it.
- **Saving** — regions persist as individual files in the world directory. Verify the exact
  save call (Terrain3DData/Terrain3D save API) in docs during M1; wire it to autosave and
  manual save.

**Gotchas:**
- Terrain3D's built-in undo hooks bind to the **Godot editor's** UndoRedo. They do nothing
  for us at runtime. Undo is ours — see §8.
- Custom look work goes through Terrain3D's shader override / material hooks and scene
  Environment. Never fork the addon's shader files; copy into `src/` if extending.

---

## 7. Data contracts

### 7.1 `materials.json` (authoring input — lives in the world dir, next to terrain data)

```json
{
  "version": 1,
  "materials": [
    { "id": 0, "name": "grass_dry",   "albedo": "textures/grass_dry_alb.png",
      "normal": null, "uv_scale": 1.0, "movement_cost": 1.0, "tags": [] },
    { "id": 5, "name": "road_packed", "albedo": "textures/road_packed_alb.png",
      "normal": null, "uv_scale": 1.0, "movement_cost": 0.5, "tags": ["road"] }
  ]
}
```

Rules:
- **IDs are forever.** Once an ID has been painted anywhere, never renumber or reuse it —
  deprecate by tag instead. IDs 0–31 only.
- The in-app palette is **generated from this file**, and the file is **watched**: external
  edits hot-reload the palette and terrain textures without a restart (from M0). From M2,
  the **Material Manager panel** is the primary create/edit path — it writes this file, so
  hand-editing stays possible but never required. Painting a material and authoring its
  gameplay metadata are the same act; there is no second bookkeeping step.
- Zemljar wires existing texture *files* into material slots; it does not author the texture
  images themselves (those come from Justin, CC0 packs, or an image editor).
- Schema is extensible (footstep audio, dust color, etc. later) — extend, don't break.

### 7.2 `settings.json` (user-local, gitignored; template committed)

`world_data_path`, `export_path`, `autosave_minutes` (default 3), `undo_history` (default 32),
camera speeds, hotkey overrides, last camera transform (for fast boot).

### 7.3 Export bundle (written to `export_path`; consumed by vz-sim and any converter)

| File | Contents |
|---|---|
| `height.exr` | 32-bit float, **real meters**, smallest rect over active regions. |
| `material_id.png` | 8-bit grayscale; pixel value = dominant texture ID. Dominance rule: overlay if blend ≥ 0.5, else base. The rule lives **in the exporter only** — changing it later is a re-export, never a repaint. |
| `world_manifest.json` | Format version, export-rect origin in world coords (region-aligned), `vertex_spacing`, `region_size`, world bounds, min/max height, dominance rule, embedded copy of `materials.json`. |

Requirements: **deterministic** (identical world in → byte-identical bundle out; fixed
iteration order, no timestamps in data files) and runnable **headless**
(`--headless` + script/CLI arg) so exports can be scripted. Rust reads this bundle with the
`image` + `serde_json` crates; that is the entire Godot↔Rust boundary.

### 7.4 Escape hatch / world resize (documented, do not delete)

Full conversion out of Terrain3D = `height.exr` + `color.png` + material-ID grid via the
decoded getters (~100-line script; the exporter is ~80% of it). The same roundtrip
(export all maps → recreate world with new `region_size` → reimport at same position) is
the recovery path if the 32-region-grid ceiling is ever hit. Terrain3D is MIT — vendoring
source is always an option.

### 7.5 `props.json` (scale reference dummies — sidecar in the world dir)

```json
{
  "version": 1,
  "props": [
    { "shape": "hut", "position": [120.5, 14.2, -300.0], "rotation": [0.0, 1.57, 0.0], "scale": 1.0 }
  ]
}
```

- `shape` is a fixed enum — `dummy_person` (1.8 m), `hut`, `long_hall`, `tower` — composed
  at runtime from Godot primitive meshes (BoxMesh / PrismMesh), flat grey, ≤24 faces each.
  **No asset files exist or ever will for these.**
- `rotation` is full XYZ euler radians (gizmo era, Alex-approved 2026-07-25); legacy
  files with only `rotation_y` load fine and are rewritten in the new form on next save.
- **The fence (non-goals — do not "improve" past it):** no model import, no per-prop
  materials or textures, no presence in the export bundle (§7.3), no coverage by terrain
  undo (§8). Props get explicit select/delete instead. If Alex asks for any of the above,
  that is a new conversation about a real prop system — flag it, don't build it.
- Loaded/saved with the world; a missing or malformed `props.json` must never block world
  load (warn in a toast, continue with an empty list).

---

## 8. Undo/redo (ours, snapshot-based)

- Before a stroke's first `operate()`, snapshot the `Image` of the **map type being edited
  only** (sculpt → height; paint → control; tint → color) for every region under the brush;
  extend the snapshot set live as the stroke crosses region borders.
- One history entry = `{ [region_loc, map_type, image_copy], ... }` per stroke.
  Undo = restore images + `update_maps()`. Redo = inverse snapshot taken at undo time.
- Budget: a 1024-region map is ~4 MB per snapshot. Cap history (default 32 strokes,
  configurable), drop-oldest. If memory pressure appears later, move to dirty-rect deltas —
  do not prematurely optimize.
- Ctrl+Z / Ctrl+Shift+Z (and Ctrl+Y). Undo must feel instant.
- **Scope: terrain maps only.** Props (§7.5) are deliberately outside this system — do not
  generalize it into a command-pattern history to cover them.

---

## 9. Milestones

Build strictly in order. Each milestone ends with an acceptance test **Alex can run in
≤5 minutes** in the exported binary (except M0's editor half). Do not start milestone N+1
until Alex has accepted N.

**M0 — Look Lab.** Project boots; opens/creates the shared world (region_size 1024,
1 m spacing); free-fly camera (RMB+WASD, scroll speed); one region with an imported test
heightmap; placeholder texture set loaded from `materials.json`, **hot-reloaded on
external edit** (palette and terrain textures update live — this is also the
texture-iteration loop for the look tests); toggles for
nearest-neighbor filtering, game Environment on/off, fog. Purpose: settle vertex spacing
and the retro look direction before mass production.
*Accept: launch, fly, flip toggles, screenshot something worth sending Justin and David.*

**M1 — Sculpt.** Raise / lower / smooth / flatten-to-sampled-height; brush radius, strength,
falloff; on-terrain cursor ring; hotkeys (`[` `]` size, tool keys on Q/W/E/R — number row is
reserved for materials); snapshot undo; autosave (timer + on-quit) and manual save.
*Approved addition (Alex, 2026-07-24):* **Mountains tool** — a noise brush (generated
ridged-FBM brush shapes, variant cycled per stroke) for raising mountain ranges; wheel
adjusts brush size when not flying (camera speed keeps the wheel while flying).
*Approved change (Alex, 2026-07-25):* sculpt tool hotkeys moved OFF the WASD flight
cluster to **H raise / J lower / K smooth / L flatten / M mountains**, and all sculpt
hotkeys are inert while RMB-flying (fly keys were triggering tool switches).
*Accept: sculpt a hill and a valley, undo 10 steps, force-quit, relaunch — everything
including camera position survives.*

**M2 — Materials.** Palette dock generated from `materials.json` (hotkeys 1–0 for the first
ten); base/overlay painting with blend; per-material `uv_scale` respected; simple color-tint
brush; **Tab toggles Sculpt ↔ Material instantly**, preserving brush size per mode.
**Material Manager panel**: create a material in-app (name + native file pickers for
albedo/normal, sane defaults for everything else), edit `uv_scale` / `movement_cost` /
`tags` / texture paths live, deprecate via tag (IDs never reused, per §7.1). The panel
writes `materials.json` and syncs the live Terrain3D texture slots — no restart, no text
editor. Hotkeys freeze at the end of this milestone.
*Build notes (2026-07-25):* material-mode paint tools reuse the right-hand row
contextually (H paint / J spray / K tint, Ctrl+drag erases tint); clicking a palette row
or Manager "+ New" auto-switches to Material mode; picked textures are copied into
`<world>/textures/`; unknown materials.json fields round-trip through the Manager
(verified); the M2 paint test created region (0,1) as the two-region acceptance enabler
(real region UI is M3).

**FROZEN HOTKEYS — locked at M2 acceptance (Alex, 2026-07-25). Never move any of
these without Alex's explicit sign-off (§2.2):**

| Binding | Action |
|---|---|
| RMB hold + WASD, Space/C, Shift | Fly camera (up/down, boost); sculpt/paint keys inert while flying |
| Mouse wheel | Camera speed while flying · brush size on the ground (Shift: strength) |
| Tab | Toggle Sculpt ↔ Material (per-mode brush memory) |
| H / J / K / L / M | Sculpt: raise / lower / smooth / flatten / mountains |
| H / J / K | Material: paint base / spray overlay / tint (Ctrl+drag = erase tint) |
| 1–0 | Select first ten non-deprecated materials |
| `[` `]` (Shift+) | Brush size (strength) |
| LMB drag | Apply active tool |
| Ctrl+Z / Ctrl+Shift+Z / Ctrl+Y | Undo / redo / redo |
| Ctrl+S | Manual save |
| F1–F8 / Shift+F1–F8 | Jump to / set camera bookmark (M3) |
| P *(added at M3 approval)* | Enter/leave Layout mode (props & water); Tab from Layout lands in Sculpt |
| O *(added at M3 approval)* | Orthographic top-down toggle (wheel zooms, WASD pans) |
| H / J / K / L / M | Layout: person / hut / long hall / tower / water volume |
| LMB · Ctrl+LMB · Del · Esc | Layout: place (on ground) / select (on a model) · select nearest · delete selected · deselect |
| Space *(added with gizmo)* | Layout: cycle gizmo — props move ↔ rotate, water move ↔ size |
| `[` `]` / wheel (Shift+) | Layout: rotate prop 15° (scale); on water: surface height |
| LMB · Del · Esc *(M5)* | Pawn mode: spawn/select/order (Shift-click = run) · remove · deselect |
| Mouse wheel *(M5)* | Pawn mode (not flying): camera dolly zoom |
*Accept: create a new material entirely in-app, paint a road with it across two regions,
tweak its `movement_cost`, tint a hillside, Tab back and forth mid-flow.*

**M3 — World & navigation.** Minimap: top-down region-occupancy grid, click-to-jump;
camera bookmarks (Shift+F1–F8 set, F1–F8 jump); create/delete region under cursor (delete
requires confirm); orthographic top-down toggle. **Scale reference dummies** (§7.5): the
fixed four-shape kit, placed on click with Y snapped via `get_height()`, rotate,
nearest-to-click select, delete — nothing else. Persisted to `props.json`; excluded from
terrain undo and the export bundle per the §7.5 fence.
*Approved addition (Alex, 2026-07-25):* **water volumes** — flat translucent lake
rectangles ({center, size, surface_y, color, opacity}) authored in Layout mode,
persisted to a `water.json` sidecar with the same never-block-load resilience as
props.json; visualization only, NOT in the §7.3 export bundle (extending
world_manifest with these analytic rects is an M4 conversation). Region deletion
verified clean on disk: removed regions stay removed after save + relaunch.
*Accept: bookmark three places and jump between them; drop three houses and a person in a
valley, rotate one, relaunch — all still standing; delete one prop and one empty region.*

**M4 — Export & sim contract.** Exporter per §7.3, menu-triggered and headless-scriptable;
round-trip test in CI-style script: export → fresh world → import → height diff ≈ 0.
*Accept: run export, open `height.exr` in an image viewer, hand the bundle path to David.*
*Build notes (2026-07-25):* world_manifest gained an approved `"water"` array (analytic
rects from water.json); `material_id.png` uses void_value 255 for in-rect pixels outside
any region; headless CLI: `zemljar.exe --headless -- export=<dir>` (plus `worlddir=` /
`skipbootstrap=` CI overrides — worlddir boots never write settings.json); determinism
verified by hash-identical repeat exports; round-trip max height diff ~5e-14.
**UI restructure shipped with M4 (Alex-requested):** top mode bar (icon buttons:
Sculpt/Paint/Layout, Top-down, Look Lab toggle, Save, Export) + per-mode sub-bar strip,
XP-style retro theme (code-built bevels, silver, blue selection), status readouts
consolidated top-right, palette+Manager visible in Paint mode only, Look Lab hidden
behind the bar's eye toggle, hotkey hints moved into tooltips. No frozen hotkeys moved.

**M5 — Comfort pass.** Brush feel tuning (spacing/flow), tooltips, autosave `.bak` rotation,
any friction notes from real sessions. Definition of done: one full 30-minute session
produces **zero** new friction notes.
*Approved additions (Alex, 2026-07-25):*
- **Pawn mode** (4th mode, bar button only): transient 1.8 m walking scale probes —
  Kenshi-style click-to-move (walk 1.5 / run 6.0 m/s, Shift = run), wheel dollies the
  camera, optional follow-cam, ground-snap via `get_height`. Fenced hard: no
  persistence, no export, no undo, no AI beyond straight-line walk — reuses the §7.5
  dummy_person mesh read-only. Not gameplay code; a measuring instrument.
- **World workspaces**: sandboxes in `Documents/Zemljar-worlds/<name>/`; in-app
  switcher in the map panel (Worlds section); Import VZ = full copy into a new
  sandbox; **Publish = full replace of the VZ terrain dir** via rename-swap
  (Windows-lock-safe abort) after an unconditional backup to
  `Zemljar-worlds/_vz_backups/slot-1..3`. Zemljar never creates new directories
  inside the vz-godot repo — sandbox session backups live in `<world>/.backups/`
  (3 slots, rotated once per session before the first disk write). `settings.json`
  fields: `vz_world_path`, `sandbox_root`, `world_cameras` (per-world camera memory).
  World switching is an in-place synchronous teardown/reopen (setup-once/
  retarget-only rule; NO await may enter `_switch_world`). **Reset** wipes the
  active world's terrain/props/water back to a flat start (materials +
  textures KEPT, backup rotated unconditionally first, confirm dialog names the
  world — extra warning when it is VZ); **Duplicate** copies the active world to
  a new named sandbox. The driver rebuilds its Terrain3DEditor on every world
  switch (fresh instance; the old one is a plain Object and gets freed).
*Post-M5 batch (Alex, 2026-07-25):*
- **Fresh/reset worlds start totally flat at 0 m** (one blank region; the M0-era
  FBM look-test hills are gone).
- **Props: manual XYZ position spinners** in the Layout sub-bar (gizmo follows).
- **Four new sculpt tools, button-only (no hotkeys — frozen table untouched):**
  Ramp (two-click engine GRADIENT — the plugin's builder walk, empirically
  verified: midpoint interpolates exactly), Terrace and Sharpen (GDScript
  image-space via `ImageBrushOps`, size-capped 128 m; Sharpen's unsharp kernel
  is brush-scale-aware — metre-scale kernels see no curvature on landforms),
  Blend (multi-tap AVERAGE diffusion, v1). Plus **Feather edges**: one-click
  L3DT-style blend-depth feathering of a region's seams against all neighbors
  (width spinner, undoable) — the import-a-tile stitching workflow.
- Erosion and Clone-stamp brushes: researched (Gaea/Unity refs), deferred to
  the backlog by Alex's pick.

**Backlog (post-M5, in rough priority):** spline road tool (flatten + paint + tag along a
path — the single biggest authoring time-saver for a Kenshi-like); procedural operator slot
(landform generators writing region Images with feathered blend boundaries — revives the
March brush-compiler concept); additional metadata raster layers (spawn zones, territory);
Terrain3D instancer scatter brushes (rocks, dead trees); hole punching + cave mesh linking.

---

## 10. Coding conventions

- Typed GDScript everywhere (`var x: float`, typed args/returns, `class_name` for shared types).
- Scene-per-panel; UI communicates via signals up, calls down. No god objects; `main.gd`
  is a thin mode/state coordinator.
- Brush logic must not know about UI; UI must not call Terrain3D directly — everything
  routes through the mode + brush layer.
- Frame budget: **≥60 fps while brushing** on Alex's machine. If a feature threatens it,
  degrade gracefully (coarser preview, deferred `update_maps()`), never block input.
- Every destructive action (region delete, overwrite import) gets a confirm; everything
  else must not nag.

---

## 11. Working agreement (Claude Code ↔ Alex)

- **Plan first** at the start of each milestone: a short written plan Alex approves before
  significant code. Keep diffs small and reviewable.
- **Decide autonomously:** UI layout details, internal naming, refactors within a milestone,
  placeholder assets.
- **Ask first:** anything touching data formats or the export contract; hotkey changes after
  M2; new dependencies; anything that writes inside the vz-godot repo; scope additions.
- **Verify, don't guess:** Terrain3D signatures per §6; Godot APIs against the matching
  version's docs.
- When Alex reports friction, treat it as a bug with priority over features — see §2.

---

## 12. Open items (resolved at project init, 2026-07-24)

- [x] **Godot version pin** — **4.6** (vz-godot's `project.godot` pins `4.6` + GL
      Compatibility; Alex's binary is 4.6.1-stable at `C:\Users\alexa\Documents\Godot\godot.exe`).
      Zemljar mirrors both the pin and the **gl_compatibility** rendering method for look
      parity with the game. Hard rule stands: not 4.7+ until Terrain3D confirms support.
- [x] **World data path** — confirmed by Alex: terrain data in
      `C:/Users/alexa/Documents/Vanzemla/godot/world/terrain`, export bundle in
      `C:/Users/alexa/Documents/Vanzemla/godot/world/export`; hardcoded as defaults in
      `settings.template.json`. The game can load the terrain natively via `res://world/terrain`.
- [x] **First texture set** — locally generated placeholders (no downloads): 8 retro
      128px albedo PNGs (grass_dry, dirt, rock, sand, road_packed, scree, ash, snow;
      ids 0–7) self-generated into the world dir on first boot by
      `src/io/placeholder_textures.gd` when `materials.json` is absent. Justin's real
      textures replace the files / edit `materials.json`; the registry hot-reloads them.
