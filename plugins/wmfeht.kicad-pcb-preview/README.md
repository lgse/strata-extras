# KiCad PCB Preview

Previews KiCad PCB (`.kicad_pcb`) files in [Strata](https://github.com/lgse/strata)
with an interactive 2D board viewer, bill of materials (BOM), net highlighter, and
layer stackup inspector. Supports KiCad 6, 7, 8, 9, and 10 S-expression board files.

## Features

- **Board viewer** with Both / Front (`F.Cu`) / Back (`B.Cu`, mirrored) views, a
  **Flip** toolbar button, layer toggles (`F.Cu`, `B.Cu`, Zones, Silk, Fab,
  Labels), net highlighting, search match boxes, and a scale bar placed in the
  bottom margin outside the board outline.
- **Native GPU zoom and pan** via Strata's `image_viewport` (Ctrl+Scroll or
  pinch to zoom, drag to pan when zoomed) when ImageMagick (`magick`) or
  `rsvg-convert` is available, with an automatic pure-Luau `ui.canvas` fallback.
- **BOM tab** with flat and grouped views plus CSV clipboard export.
- **Nets tab** sorted by connection count with one-click jump-to-highlight and
  CSV clipboard export.
- **Info tab** showing board dimensions, thickness, generator metadata,
  component/routing counts, and declared layer stackup.
- **Ctrl+F search** matching footprint references, values, package names, and
  connected nets.
- **Six soldermask themes**: KiCad Dark, Green, Matte Black, Blue, Purple (OSH
  Park), and Red.

## Requirements

- Optional: **ImageMagick** (`magick`) with RSVG delegate for synchronous RGBA
  rendering into Strata's native zoom/pan `image_viewport`.
- Optional: **`rsvg-convert`** (`librsvg`) as a PNG fallback for
  `image_viewport`.
- If neither program is available, the plugin falls back to pure-Luau vector
  rendering via `ui.canvas`.

## What it asks for

- **Clipboard** (`clipboard`) — copies BOM or net tables as CSV when you click
  **Copy CSV** or **Copy Nets**.
- **Sandboxed process** (`process`) — runs `magick` (`rsvg:- -depth 8 rgba:-`) or
  `rsvg-convert` (`-f png`) inside Strata's `bwrap` sandbox, passing only the
  plugin-generated SVG on `stdin` and reading rendered pixels from `stdout`. No
  host files are mounted or written.

## Settings

- **Board theme** — Soldermask and copper palette (`kicad_dark`, `green_pcb`,
  `black_pcb`, `blue_pcb`, `purple_pcb`, `red_pcb`).
- **Default board side** — Initial viewing side (`both`, `front`, `back`).
- **Show copper zones** — Render filled copper pours and keepout zones.
- **Show silkscreen** — Render `F.SilkS` and `B.SilkS` graphics and board text.
- **Show reference labels** — Render footprint reference designators.
- **Show fab & courtyard** — Render fabrication and courtyard outlines.

## Try it

1. Copy `plugins/wmfeht.kicad-pcb-preview/` to
   `~/.config/strata/plugins/wmfeht.kicad-pcb-preview/` and enable it in
   **Settings → Plugins**.
2. Select any `.kicad_pcb` file to open the preview drawer.

Run the tests from the repository root with:

```bash
python3 scripts/plugin_tests.py
```
