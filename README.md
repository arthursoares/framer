# Framer

A Swift macOS app and CLI tool for adding professional borders, captions, texture overlays, dithering, LUTs, and GPU effects to photos. Designed for photographers to post-process images exported from Adobe Lightroom with vintage-style borders and EXIF metadata captions.

> **Note**: This project was created using [Claude Code](https://docs.anthropic.com/en/docs/agents-and-tools/claude-code/overview) as an experiment in AI-assisted development.

## Inspiration

The border format is inspired by an old box of photos from my grandfather, featuring white borders with machine-printed dates.

## Features

### New in v3.1.1

- **Optimize JPEG in Output settings:** Adaptive JPEG moved out of **Add Layer → Export** into the Output settings on Mac and iPhone (next to Format, Quality, and Strip EXIF metadata for JPEG output), with **Off**, **Preserve**, **Balanced**, **Compact**, and **Target Size** (decimal KB) options.
- **Preset and export bar support:** When enabled, the quality slider acts as **Max Quality** on export only (not in preview), saves and applies with presets, and displays the active setting in the export bar and preset summary.
- **Automatic migration and YAML config:** Existing presets and YAML files using the Adaptive JPEG layer convert automatically on open, and CLI/YAML configs add a top-level `adaptive_jpeg:` key while continuing to accept `- type: adaptive_jpeg`.

See the [v3.1.1 changelog](CHANGELOG.md#311---2026-12-18) for details and compatibility notes.

### New in v3.1.0
- **Optimize JPEG (Adaptive JPEG) output setting:** Set `Optimize JPEG` under Output on macOS and iOS (next to Format, Quality and Strip EXIF metadata), in a saved preset, or in the CLI with an `adaptive_jpeg:` YAML key (`mode: preserve | balanced | compact | target_size`, `target_kb: 800`) to pick the smallest qualifying JPEG with `Preserve`, `Balanced`, `Compact`, or a decimal KB `Target Size` budget (for example, shrinking a 3000×1987 JPEG 100 sample from 5.04 MB to 1.48 MB with `Balanced`). It is `Off` by default, applies to JPEG exports only, and `Quality` becomes the upper limit. Presets and YAML files that used the earlier `Adaptive JPEG` layer (`type: adaptive_jpeg`) still load and are converted to this setting.
- **Trustworthy macOS previews and metadata:** Previews and thumbnails now match export proportions, hidden GPU effects no longer render, `"Strip metadata"` stays on when applying presets, and the multi-preset export sheet shows `Metadata kept` or `Metadata removed` per version.
- **Safer presets and clearer macOS batch exports:** Preset imports ask `Keep Both`, `Replace`, or `Skip` without overwriting and preserve unreadable files; the first-session preset shelf opens on the framing presets with `Save Preset` in the header; batch exports report one combined result with `Retry Failed`, a single Finder reveal, missing LUT/overlay confirmation, and `Export Selected` as primary for subsets.
- **Focused iOS editing and export safeguards:** First edits change only what you touched, Before/After and compare views are fixed, captions support custom colors, framing presets come first, and exports add an export-size badge, size validation with a 50 MP output budget, `Share All` partial-result confirmation, keyboard `Done`, and `Reduce Motion` support.
- **iPhone TestFlight builds and refreshed Mac download site:** Version tags now upload iPhone-only TestFlight builds (iOS 17+, maintainer invitations), alongside a refreshed GitHub Pages site with support/FAQ, privacy, and credits/license pages.

See the [v3.1.0 changelog](CHANGELOG.md#310---2026-12-17) for details and compatibility notes.

### macOS App (SwiftUI)
- **Photo Library Integration**: Browse and select photos from your library
- **Live Preview**: Real-time, WYSIWYG preview — scale-sensitive effects render with the same pattern density the export will have
- **Preset Management**: Create, edit, and apply processing presets with thumbnails
- **Batch Export**: Process multiple images with a concurrent export queue

### CLI Tool
- **Batch Processing**: Process single images or entire directories
- **Concurrent Workers**: Multi-core processing with configurable worker count
- **Shell Scripting**: Integrate into automated workflows

### Layer-Based Composition (12 layer types)

Every render is a fold over one ordered layer stack — the CLI, the app, and every preset format produce identical pixels from the same stack.

- **Border / Padding / Canvas / Resize / Aspect Ratio**: framing and geometry — solid, dominant-color, and gradient fills; Instagram (4:5) and print (10x15cm) formats
- **Orientation**: force landscape or portrait via 90-degree rotation
- **Caption**: EXIF-based captions with template tokens and font styling
- **Overlay**: 168 bundled texture overlays (dirt, film dust, light leaks, wet plate, frames) with blend modes
- **Dither**: 16 algorithms — Bayer (ordered), Floyd–Steinberg, Atkinson, Sierra / Sierra Two-Row / Sierra Lite, Jarvis–Judice–Ninke, Burkes, Stucki, Riemersma (Hilbert curve), Blue Noise, Interleaved Gradient Noise, White Noise, Artistic Drip, Halftone, CMYK Halftone — with B&W, two-tone, dominant-two-tone, per-channel color, and vintage-palette color modes
- **LUT**: `.cube` color lookup tables with Metal-compute rendering and a user LUT library
- **Shader**: 12 stylized looks — ASCII, Pixel Sort, Crimewave, Narc, Shiba, Distant Past, CRT, Halftone, Kuwahara, and the B&W film stack (B&W Film, Film Grain, Rough Border — see below)
- **GPU Effects**: 12 Metal effects across four families — dots, blockify, matrix rain, threshold, crosshatch, edge detection, contour, wave lines, voronoi, noise field, pixel sort, VHS

Effects render on the GPU. Metal is a hard requirement for the dither/shader/GPU-effect layers as of v2.0.0 (present on every supported Mac); output is regression-locked by golden-reference tests rather than eyeballing.

### B&W Film Stack (v2.1.0)

Three shader looks that together reproduce the classic Silver Efex Pro darkroom stack — B&W conversion → film grain → rough border — built by *measuring* Silver Efex Pro 3 rather than imitating it by eye: its GUI was driven programmatically to export calibration ramps, and the extracted transfer curves were fit directly into the shaders (measurement kit and datasets in [`tools/sep-measurement/`](tools/sep-measurement/)).

- **B&W Film**: six-channel spectral sensitivity conversion (R/Ye/G/Cy/B/Mg), a tonality engine fit to measured transfer curves, 30 film response profiles (25 with measured characteristic curves), split toning with a 24-preset darkroom table, vignette, burn edges, and two-scale structure
- **Film Grain**: grains-per-pixel density, soft↔hard kernel, highlight/shadow protection, and 30 real-name film stocks (Kodak, Ilford, Fuji, Agfa, Rollei, Adox, Fomapan, Bergger) with grain values measured from Silver Efex Pro 3's own defaults
- **Rough Border**: 14 seeded procedural border types — exactly reproducible, proportional at any resolution, with per-image variation that keeps preview identical to export

### Caption Templates
- **EXIF Date Extraction**: Automatically displays date as "MON 'YY" format
- **Custom Templates**: Use `{{field}}` placeholders for dynamic captions
  - `{{camera}}`, `{{lens}}`, `{{iso}}`, `{{aperture}}`, `{{shutter}}`, `{{focal}}`
  - `{{year}}`, `{{year2}}`, `{{month}}`, `{{mon}}`, `{{day}}`, `{{date}}`
  - `{{width}}`, `{{height}}` (canvas dimensions)
- **Font Styling**: Bold and italic font style options, any installed font family

### Presets
- **JSON presets** (app-managed): saved under the app's Application Support directory.
  Sandboxed macOS builds use `~/Library/Containers/com.arthursoares.Framer/Data/Library/Application Support/Framer/presets/`;
  unsandboxed builds and the CLI use `~/Library/Application Support/Framer/presets/`.
  App-managed JSON presets are not currently resolvable by name via CLI `--preset`.
  Saving a YAML preset in the app retires its matching YAML only after the JSON
  replacement succeeds, so that edited preset stops resolving by CLI name.
  Unreadable preset files are preserved for recovery.
- **YAML presets/configs**: v1-compatible schema. Explicit `--config path` takes
  precedence; otherwise `--preset name` loads `<name>.yaml` from the CLI preset
  folder above. A missing, unreadable, or malformed explicit config/preset fails
  with a validation error. With neither option, automatic discovery checks
  `./.framer.yaml`, then `~/.config/framer/default.yaml`, then built-in defaults.
- **Built-in presets** (seeded as YAML on first CLI run): `film`, `instagram`, `minimal`, `print 10x15`, `dark gradient`, `Shader ASCII`, `Shader Crimewave`

## Architecture

Swift Package (SPM) + XcodeGen project with four targets:

| Target | Built by | Description |
|--------|----------|-------------|
| **FramerCore** | SPM | Image-processing library — layers, effects, Metal pipeline, presets |
| **FramerCLI** | SPM | `framer` command-line interface (Swift Argument Parser) |
| **Framer** | XcodeGen/Xcode | SwiftUI macOS app (module name `Framer`, sources in `Sources/FramerApp/`) |
| **FramerMobile** | XcodeGen/Xcode | SwiftUI iOS app (in progress) |

Dependencies:
- [swift-argument-parser](https://github.com/apple/swift-argument-parser) — CLI argument parsing
- [Yams](https://github.com/jpsim/Yams) — YAML preset/config parsing

## Installation

### From a GitHub Release

#### macOS app (Apple Silicon and Intel)

Download `Framer-v3.1.1-macos-universal.zip` and
`Framer-v3.1.1-macos-universal.zip.sha256` from the
[latest release](https://github.com/arthursoares/framer/releases/latest).
Verify and extract the full app:

```bash
shasum -a 256 -c Framer-v3.1.1-macos-universal.zip.sha256
ditto -x -k Framer-v3.1.1-macos-universal.zip ./Framer-download
```

Move the extracted `Framer.app` to Applications. The app requires macOS 14+
and includes its textures, fonts, icons, and Metal shaders. It is ad-hoc signed,
not Developer ID-signed or notarized; macOS may block first launch of the download.
This build is not sandboxed and uses the non-sandbox preset folder documented above.
Sandboxed Application Support data (presets, saved palettes, user LUTs/overlays)
and app preferences are separate and are not migrated automatically.
If macOS blocks your first launch and you trust this build, open **System Settings →
Privacy & Security → Open Anyway**, then confirm **Open**. See
[Apple's instructions](https://support.apple.com/en-us/102445).

#### CLI (Apple Silicon)

Download `framer-v3.1.1-macos-arm64.tar.gz` and `SHA256SUMS` from the
[latest release](https://github.com/arthursoares/framer/releases/latest).
Verify and extract the unsigned CLI package:

```bash
shasum -a 256 -c SHA256SUMS
tar -xzf framer-v3.1.1-macos-arm64.tar.gz
./framer --version
```

If macOS quarantines the downloaded executable, run
`xattr -d com.apple.quarantine ./framer` and retry.

Keep `framer_FramerCore.bundle` beside the executable, including when moving it
to another installation directory. It contains the shaders and ASCII atlases.
Texture overlays still require the source assets described below.

### From Source

Requires Swift 5.10+, macOS 14+, and [Git LFS](https://git-lfs.com) (texture overlays are LFS objects — without `git lfs pull` they are 132-byte pointer files and render as garbage).

```bash
git clone https://github.com/arthursoares/framer.git
cd framer
git lfs install && git lfs pull

# Build + test the CLI and core library
swift build
swift test

# Run
swift run framer -i photo.jpg -o output/
```

### macOS App

```bash
# Generate Xcode project (requires xcodegen)
xcodegen generate

# Open and build in Xcode
open Framer.xcodeproj
```

## CLI Usage

Explicit layer stacks retain their captions unless a caption or font flag is
supplied. Use `--caption-template` to replace captions, font-only flags to update
existing caption typography, or `--no-caption` to remove captions. Batch inputs
that would overwrite the same output filename are rejected before processing.

```bash
# Process a single image
framer -i photo.jpg -o output/

# Process a folder
framer -i photos/ -o output/

# Use a preset
framer -i photo.jpg -o output/ --preset film

# Custom caption template
framer -i photo.jpg -o output/ --caption-template "{{camera}} {{aperture}} {{shutter}}"

# Bold italic caption
framer -i photo.jpg -o output/ --font-bold --font-italic

# Instagram format
framer -i photo.jpg -o output/ --border-style instagram

# Full layer stacks (dither, shaders, LUTs, GPU effects) via YAML config
framer -i photo.jpg -f out.png --output-format png --config my-look.yaml

# Process with 8 workers
framer -i photos/ -o output/ --workers 8
```

## Development

```bash
# Build
swift build

# Test
swift test

# Regenerate Xcode project (required after adding files under Sources/FramerApp/ or Tests/FramerAppTests/)
xcodegen generate
```

Process, architecture, and testing conventions live in the skill library under [.claude/skills/](.claude/skills/) (see [CLAUDE.md](CLAUDE.md)). Releases follow [.claude/skills/release/SKILL.md](.claude/skills/release/SKILL.md); the change record is [CHANGELOG.md](CHANGELOG.md).

## LUT Benchmark

The CLI includes a focused LUT benchmark command for comparing the CPU reference path against the real automatic render path used by the app and CLI.

```bash
swift run framer benchmark lut \
  --input docs/sample.jpg \
  --lut assets/luts/ANDP-KodakPortra800-32bit.CUBE \
  --preview-base 1200 \
  --iterations 10 \
  --warmup 2
```

Measured on `2026-04-01` with `docs/sample.jpg` (`3000x1987`) and `assets/luts/ANDP-KodakPortra800-32bit.CUBE`:

- Preview mode (`--preview-base 1200`)
  - CPU: `233.04 ms`
  - Auto(Metal): `32.44 ms`
  - Speedup: `7.18x`
- Full export mode (no `--preview-base`)
  - CPU: `1964.00 ms`
  - Auto(Metal): `78.16 ms`
  - Speedup: `25.13x`

The LUT layer's automatic path uses Metal when available and falls back to its CPU reference otherwise (the one deliberate exception to the GPU-only effects contract — it doubles as the benchmark baseline).

Next LUT performance step:
- Preview still blocks on GPU readback and `CGImage` reconstruction after the Metal pass.
- The next high-impact optimization is to present preview output closer to a Metal texture so the preview path no longer has to read pixels back to CPU on every LUT change.
- That work is intentionally deferred because it touches preview/UI architecture, not just LUT internals.

## License

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.

## Acknowledgments

- Built with [Claude Code](https://docs.anthropic.com/en/docs/agents-and-tools/claude-code/overview)
- Inspired by vintage photo printing techniques
- Texture overlays from analog film scanning artifacts
