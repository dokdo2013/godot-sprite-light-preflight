# Sprite Light Preflight for Godot 4

Read-only preflight checks for 2D sprite lighting in Godot 4. It reads your `.tscn` and `.tres`
**text** files and reports problems before you hit Play, so a broken lit sprite never makes it
into a build.

Free, MIT licensed, no telemetry, no network calls. Tested on **Godot 4.8** (headless CLI and
editor plugin paths).

## What it catches

| Code | Severity | What it means |
|---|---|---|
| `canvas_atlas_region_ignored` | error | A `CanvasTexture` uses an `AtlasTexture` as its diffuse / normal / specular map. Godot ignores the atlas region in this setup (godotengine/godot#67936), so the whole sheet is drawn instead of one frame. |
| `canvas_layer_size_mismatch` | error | Diffuse, normal and specular maps of the same `CanvasTexture` have different pixel sizes. The light normal map will not line up. |
| `atlas_region_out_of_bounds` | error | An `AtlasTexture` region extends past the edge of its atlas image. |
| `atlas_region_empty` | error | An `AtlasTexture` region has zero or negative size, so nothing is drawn. |
| `atlas_missing` | error | An `AtlasTexture` has no atlas assigned. |
| `atlas_size_unknown` | warning | The atlas image size could not be read, so the bounds check was skipped. |
| `canvas_atlas_region_ignored_masked` | info | The `CanvasTexture`-wrapped `AtlasTexture` is paired with `Sprite2D.region_enabled/region_rect` set to the same region, which works around #67936. No action needed. |

### Verified behaviour in Godot 4.8

`tests/art/hero_sheet.png` is a 96x32 atlas with three frames: red = frame 0, green = frame 1,
blue = frame 2. Rendering a `Sprite2D` whose texture is a `CanvasTexture(diffuse = AtlasTexture(region = frame 2))`
on Godot 4.8 (`gl_compatibility`, llvmpipe):

- without the workaround the sprite draws **frame 0 (red)**, not frame 2 (blue);
- with `region_enabled = true` and `region_rect` equal to the atlas region it draws **frame 2 (blue)**.

Reproduce it yourself:

```
godot --path . res://tests/render_probe/verify.tscn      # needs a display; use xvfb-run on CI
```

## Install

### Editor plugin (read-only panel)

1. Copy the `addons/sprite_light_preflight/` folder into your project's `addons/` folder.
2. In Godot: **Project > Project Settings > Plugins**, enable **Sprite Light Preflight**.
3. The a **Sprite Light Preflight** tab appears in the bottom panel. Press **Check Project**.

The panel only reads text scenes and resources. It never saves files, never instantiates your
scenes and never runs your project's scripts.

### Headless CLI (for CI)

Copy `addons/sprite_light_preflight/` into your project, then:

```
godot --headless --path <your project> \
  --script res://addons/sprite_light_preflight/cli.gd -- \
  res://scenes res://entities/hero.tscn --format json --out preflight.json
```

Options:

- `--format text|json` (default `text`)
- `--out <file>` write the JSON report to a file
- `--fail-on error|warning|never` (default `error`) exit-code policy

Exit code: `0` clean (at the chosen threshold), `1` issues found, `2` usage error.

The JSON report looks like this:

```json
{
  "tool": "sprite-light-preflight",
  "version": "0.1.0",
  "godot_tested": "4.8",
  "issues": [
    {
      "severity": "error",
      "code": "canvas_atlas_region_ignored",
      "file": "/path/to/scenes/bad_atlas_canvas.tscn",
      "node": "BadHero",
      "message": "CanvasTexture diffuse_texture is an AtlasTexture. ...",
      "detail": {"layer": "diffuse_texture", "region": {"x": 0, "y": 0, "w": 32, "h": 32}}
    }
  ],
  "summary": {"files_scanned": 1, "scenes": 1, "errors": 1, "warnings": 0, "infos": 0, "binary_skipped": 0}
}
```

## Fixes it suggests

- **CanvasTexture + AtlasTexture** (`canvas_atlas_region_ignored`): either
  - give the `Sprite2D` the atlas region explicitly (`region_enabled = true`,
    `region_rect = <the atlas region>`), or
  - assign a plain `ImageTexture` (the cropped frame) instead of an `AtlasTexture`.
- **Size mismatch**: export the normal and specular maps at the same pixel size as the diffuse map.
- **Out-of-bounds / empty region**: fix the `region` rect (pixel coordinates, not UV).

## Scope and limits

- Text `.tscn` / `.tres` files only. Binary `.scn` / `.res` scenes are counted in
  `binary_skipped` and not analyzed.
- The analyzer does not run GDScript. Assignments made from code at runtime
  (`sprite.texture = ...` in a `.gd` file) are not checked; only values saved in the scene
  or resource files are.
- The "masked" info check compares `region_rect` numbers with the atlas `region`; it does not
  verify that the normal map's content is correct in that region.
- `.tres` resources are checked when their root type is `CanvasTexture` or `AtlasTexture`.

## Tests

```
tests/run_tests.sh <path to godot binary>
```

The script runs the CLI over `tests/fixtures/` and asserts the exact set of codes per fixture.
Optional pixel verification: `xvfb-run -a godot --path . res://tests/render_probe/verify.tscn`.

## Pro: CI batch edition (US$9)

The addon above is free and MIT. If you need to enforce it across several projects in CI,
**Sprite Light Preflight Pro** adds:

- scan several projects in one headless run (`--roots A B C`) with per-project summaries;
- a baseline file (stable fingerprints) so only **new** errors or warnings fail the build;
- SARIF 2.1.0 output for GitHub code scanning, plus one aggregated JSON report;
- `--fail-on new|error|warning|never` with exit codes 0 / 1 / 2.

It bundles the same MIT analyzer, so results match the free addon.

Get the Pro addon (US$9, one-time, publishing shortly at our store): https://slateindex.gumroad.com/

## License

MIT. See `LICENSE`.

## Feedback

Bug reports and feature requests: open an issue on this repository.
