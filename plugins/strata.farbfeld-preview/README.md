# Farbfeld Image Preview

Previews [farbfeld](https://tools.suckless.org/farbfeld/) (`.ff`) images in
[Strata](https://github.com/lgse/strata): the image as a thumbnail, with its
dimensions, bit depth, pixel count and size.

Up to 1.5.0, Strata came with this plugin. It keeps its id, so your settings
for it still apply.

## Requirements

One of these draws the image. Without one, the preview shows only what the file's
header says.

- [ImageMagick](https://imagemagick.org), as `magick` or `convert`
- `ff2png` from farbfeld, for files up to 4 MiB

With ImageMagick installed, Strata shows these images by itself, without the
details. To use this plugin instead, turn on **Override built-in previews** in
its settings.

## What it asks for

It may run `magick`, `convert` and `ff2png`. Strata runs them in a sandbox
that can read the previewed file and none of your others.

## Settings

- **Maximum preview edge:** larger images are scaled down to this size.
- **Transparency handling:** keep transparency, or show the colors under it.
- **Show image metadata:** the rows below the image.

## Try it

Make an image and select it in Strata:

```bash
magick -size 640x400 gradient:navy-orange gradient.ff
```

Run the tests with `python3 scripts/plugin_tests.py` from the repository's root.
