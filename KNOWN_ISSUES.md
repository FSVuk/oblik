# KNOWN_ISSUES — Terrain3D quirks & our workarounds

Entry format:

```
## T3D-N — short title
- Affects: <Terrain3D version / Godot version / renderer>
- Symptom: what goes wrong
- Workaround: what we do in our code instead
- Status: open | worked-around | fixed-upstream-in-X
```

## T3D-1 — deprecation warning on Terrain3D node creation
- Affects: Terrain3D 1.0.2 on Godot 4.6.1 (any renderer)
- Symptom: one `instance_reset_physics_interpolation() is deprecated` WARNING in the
  log when the Terrain3D node enters the tree (triggered from our `WorldIO.open_or_create`).
- Workaround: none needed — cosmetic, emitted by addon-internal compat code we must
  not modify (§3 read-only).
- Status: open (upstream will catch up with the Godot API; harmless)

## T3D-2 — runtime-loaded albedo textures render double-gamma (washed-out overbright)
- Affects: any texture given to Terrain3D as a runtime `ImageTexture` (our whole
  materials pipeline), Godot 4.6.1, seen on GL Compatibility
- Symptom: terrain materials render far brighter/yellower than their PNGs; palette
  swatches (2D canvas) look correct. Runtime `ImageTexture`s carry no sRGB GPU flag,
  so the 3D pipeline gamma-encodes pixels that are already sRGB-encoded. Editor-
  imported textures don't hit this (import flags them for hardware sRGB decode).
- Workaround: `MaterialsRegistry` uploads a `srgb_to_linear()`-converted copy to the
  terrain (alpha/height untouched, normal maps never converted); the raw sRGB image
  is kept for 2D swatches.
- Status: worked-around in `src/io/materials_registry.gd`

---

## T3D-3 — `_store_undo: _terrain isn't initialized` error on every stroke end at runtime
- Affects: Terrain3DEditor used outside the Godot editor (our whole sculpt pipeline)
- Symptom: one red ERROR line per `stop_operation()` in the log. The editor's
  built-in undo hook tries to store an editor-UndoRedo entry, which only exists
  inside the Godot editor (§6 gotcha).
- Workaround: none needed — sculpting, saving, and our snapshot undo (§8) are
  unaffected; the error is cosmetic log noise. Do not "fix" this by initializing
  editor plumbing at runtime.
- Status: open (cosmetic)

## T3D-4 — no usable decal path for a brush cursor at runtime on GL Compatibility
- Affects: brush cursor rendering, Godot 4.6.1 GL Compatibility + Terrain3D 1.0.2
- Symptom: two dead ends, both verified empirically: (a) Godot `Decal` nodes do
  not render on the Compatibility renderer in this setup; (b) Terrain3D's own
  shader decal (`_editor_decal_*`, the plugin's cursor) is **stripped from the
  runtime-generated shader** — a parameter dump of the compiled shader shows 38
  uniforms and none of the `_editor_*` family, so `material_set_param` on them is
  a silent no-op outside the editor.
- Workaround: `src/brush/cursor_ring.gd` draws a terrain-conforming ring as an
  ImmediateMesh ribbon (vertices sample `data.get_height()` per frame, unshaded
  vertex-color material). Keep this in mind for any future on-terrain overlay
  (region highlights, spline previews): mesh or custom shader override, not decals.
- Status: worked-around

## Constraints to remember (documented behavior, not bugs)

- **Render layer 32 is reserved** by `terrain.get_intersection()` for its raycast
  mechanism — never put app geometry on that layer (CLAUDE.md §6).
- **Terrain3D's built-in undo binds to the Godot editor's UndoRedo** and does nothing
  at runtime. Undo is Zemljar's own snapshot system (CLAUDE.md §8).
- **`region_size` is a `RegionSize` enum**; assigning the int `1024` is valid
  (enum values equal the sizes — verified in the shipped CodeGenerated demo).
- **Persistence**: setting `Terrain3D.data_directory` loads any region files found
  there; saving goes through `Terrain3DData.save_directory(dir)`.
- **`vertex_spacing` is a node property, not stored in region files.** Until it is
  frozen after M0's look tests, Zemljar records the working value in `settings.json`
  (`look_lab.vertex_spacing`); after freeze it becomes a code constant and an export
  manifest field.
- **GL Compatibility renderer** is fully supported by Terrain3D 1.0 on Godot 4.4+
  (shader preprocessor overrides `fma()` / `dFdxCoarse()` internally). Zemljar runs
  Compatibility to match vz-godot.
- **`brush_data["strength"]` is a percent** — the plugin's slider is 1–100
  (default 33, larger allowed), not 0–1. `TerrainEditorDriver` multiplies our human
  0–2 scale by 100. Sending 0–1 values makes every stroke feather-light.
- **`brush_data["brush"]` is `[Image (FORMAT_RF), ImageTexture]`**, and `operate()`'s
  second argument is the **camera Y rotation in radians** (a float), not a direction
  vector.
