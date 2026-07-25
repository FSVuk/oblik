# Look Lab (Door 2)

Throwaway experiment scenes for shader / lighting / look exploration, opened in the
Godot editor on this project (CLAUDE.md §4). Nothing in this directory ships in the
exported binary, and nothing in `src/` may depend on it.

Conventions:
- One scene per experiment, named `YYYY-MM-DD_short_description.tscn`.
- Copy shaders out of `addons/terrain_3d/` into an experiment folder before editing —
  the addon itself is read-only (§3).
- A settled look graduates out of here into `src/look/environment_builder.gd`.
