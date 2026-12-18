# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [3.1.1] - 2026-12-18

### Changed

- **Optimize JPEG in Output settings (#85):** Moved Adaptive JPEG out of **Add Layer → Export** and into the Output settings as **Optimize JPEG** on Mac (inspector Output section) and iPhone (Output tab), next to Format, Quality, and Strip EXIF metadata whenever Format is JPEG. Choices are **Off** (default), **Preserve**, **Balanced**, **Compact**, and **Target Size** (decimal KB). While enabled, the quality slider reads **Max Quality** as the upper limit and optimization applies on export only, not in preview. The setting is saved and applied with presets like JPEG quality, and appears in the export bar and preset summary (for example, `JPEG 92% · Optimized (Balanced)` or `JPEG 92% · Target ~800 KB`). Exports with **Optimize JPEG** set to **Off** and the encoder itself are unchanged.
- **CLI and YAML configuration (#85):** Added the top-level `adaptive_jpeg:` key with `mode: preserve | balanced | compact | target_size` and `target_kb:`. Existing `- type: adaptive_jpeg` layer entries continue to work and map to the top-level setting.

### Compatibility

- **Automatic preset and YAML migration:** Existing presets and YAML files that used the Adaptive JPEG layer are converted automatically on open—the last enabled layer becomes the **Optimize JPEG** setting and the layer is removed. A preset saved by v3.1.1 opened in v3.1.0 reads the setting as **Off**.
- **Developer note:** Added `ProcessingConfig.jpegOptimization` and `JPEGCompressionChoice`; removed `AdaptiveJPEGLayerStatus` and the `LayerCatalogGroup.export` group. The `CompositionLayer.adaptiveJPEG` case remains only so older presets decode.

## [3.1.0] - 2026-12-17

Framer 3.1.0 introduces the Adaptive JPEG export layer across macOS, iOS, JSON
presets, and the CLI; aligns macOS previews, metadata handling, preset imports,
and batch exports with what actually ships; brings focused editing fixes and
automated iPhone-only TestFlight builds to iOS; and refreshes the Mac download
website.

### Added

- Adaptive JPEG export layer (`Add Layer → Export → Adaptive JPEG` on macOS and
  iOS, JSON presets, and CLI `adaptive_jpeg` YAML layer) with `Preserve`,
  `Balanced`, and `Compact` modes that compare trial encodes against the
  finished composition and keep the smallest qualifying file (falling back to
  normal JPEG), plus `Target Size` for best-effort fitting within a decimal KB
  budget including metadata.
- macOS preset import conflict prompts (`Keep Both`, `Replace`, `Skip`) that
  never overwrite existing presets automatically and preserve unreadable preset
  files.
- macOS first-session preset shelf with `Show All`, `Save Preset` in the
  section header, a shared-settings note, missing LUT/overlay warnings, and
  pre-export confirmation.
- iOS caption custom color, export-size badge, keyboard `Done` control,
  `Reduce Motion` support, and automated iPhone-only TestFlight builds on
  version tags.
- Refreshed GitHub Pages site for the Mac download with support/FAQ, privacy,
  and credits/license pages, plus App Store screenshots and metadata (no app
  changes).

### Changed

- Adaptive JPEG runs once after all visual layers using the last enabled
  Adaptive JPEG layer, treats the quality control as a ceiling, and is ignored
  by PNG exports and previews.
- macOS multi-preset export sheet now displays `Metadata kept` or
  `Metadata removed` per version, and `Export Selected` is the primary action
  when exporting a subset.
- macOS batch export now reports one combined result with `Retry Failed` and a
  single Finder reveal.
- iOS now places framing presets first, enforces size validation with a 50 MP
  output budget, and has `Share All` confirm partial results first.

### Fixed

- macOS previews and thumbnails now match export proportions, and hidden GPU
  effects no longer render.
- macOS `"Strip metadata"` now stays enabled when applying presets, and
  cancelled batch exports no longer report success.
- iOS first edit now changes only what you touched, alongside Before/After and
  compare view fixes.

### Compatibility

- Additive minor release with no breaking API changes.
- Developer/API additions in `FramerCore`: `PresetApplication`, preset import
  conflict API, built-in preset identity, `BorderRenderer.outputSize`, and
  `LayerAssetCheck`; `PresetOutputSummary` now reports `"removes metadata"`
  instead of `"strips EXIF"` / `"keeps EXIF"`.

## [3.0.0] - 2026-10-19

Major version for the source-breaking FramerCore saved-palette read API. Native
app and CLI changes focus on safer exports and recoverable saved data.

### Fixed
- Explicit CLI config/preset failures and invalid override values now report
  validation errors instead of silently using fallback settings.
- Single-file CLI exports reject direct, normalized-path, symlink, and hard-link
  aliases of their input photo before encoding.
- Desktop exports plan unique filenames before rendering, avoid existing files,
  and reserve destinations across concurrent jobs, including cancellation cleanup.
- Unreadable saved-palette files are preserved when saving or deleting. Both
  editors report read/write errors instead of silently replacing the collection.
- Unsupported JSON/YAML layers and unknown YAML shader/effect kinds fail preset
  loading instead of silently dropping layers or switching to legacy rendering.
- Historical source-build dither presets missing preprocessing fields retain
  their complete layer stack, using threshold/sharpen/contrast defaults of 0.5/0/0.

### Changed
- Release downloads include the complete universal macOS app with textures,
  fonts, icons, and shaders, plus its own checksum. The app is ad-hoc signed,
  not notarized, and uses the non-sandbox Application Support preset folder.
- macOS and iOS share common, geometry, and color parameter mutations in
  FramerCore, preserving layer identity, enabled state, and effect payloads.
- CI compiles both native apps and runs focused macOS/iOS interaction tests.

### Compatibility
- Deployment targets remain macOS 14+ and iOS 17+. The downloadable CLI remains
  an unsigned macOS arm64 executable packaged with its required resource bundle.
- Callers of the public FramerCore `UserPaletteStore.list()` API must now handle
  thrown read/decode errors. Saving and deleting propagate these failures.
- CLI batch processing still requires a separate output folder to avoid writing
  over another input photo; the new source-alias guard covers single-file exports.

## [2.2.1] - 2026-10-19

### Fixed
- Selecting Custom in an Aspect Ratio layer reveals editable Width and Height
  controls on macOS and iOS without changing the current crop. The choice survives
  layer collapse, Undo, and preset save/load; parameter edits preserve layer visibility.
- Left and Right arrows move between photos after a macOS filmstrip thumbnail
  receives keyboard focus. Selection and focus stay in sync, including after
  menu navigation, and navigation stops at the ends of the library.

### Changed
- GitHub Pages now presents the native editors, current photo finishes, and
  downloadable effect recipes with updated installation examples.

### Compatibility
- macOS 14+ and iOS 17+ deployment targets are unchanged. Existing presets remain
  readable; older aspect-ratio layers default to their existing editor behavior.
- The downloadable CLI remains an unsigned macOS arm64 binary packaged with its
  required resource bundle. Native app builds are validated locally from source.

## [2.2.0] - 2026-09-05

Safer presets and exports, clearer photo editing, and more accessible controls
across macOS and iOS. Existing effect looks and legacy preset decoding are preserved.

### Added
- Direct photo-import actions in empty libraries, explicit preview/original
  loading and failure states, and Retry / Show Edited recovery actions.
- Visible Before/After controls on iOS, with press-to-compare behavior that
  remains stable while loading or panning.
- Preset name validation, save/import failure feedback, confirmation before
  deleting saved presets, and partial-success reports for preset/photo imports.
- Dedicated iOS regression tests, runtime text-contrast checks, and controlled
  tests for overlapping preview, import, and thumbnail operations.

### Changed
- Secondary text is brighter while retaining the Darkroom palette. Mobile tabs
  and layer visibility controls have larger hit areas, selected-state semantics,
  and room for larger text; desktop filmstrip items support accessible selection.
- Same-photo adjustments keep the current preview visible while rendering.
  New selections immediately clear the previous photo's image and metadata.
- Layer editors are organized into focused, platform-specific files instead of
  two large coordinator files. Unreachable CPU effect implementations were removed;
  supported legacy CPU paths and GPU output remain unchanged.
- SwiftPM and Xcode now pin identical dependency revisions. CI covers `develop`
  pushes as well as pull requests and `main`.

### Fixed
- Preset saves write their JSON replacement before retiring matching YAML and
  match by stable identity instead of constructing deletion paths from names.
- Listing presets preserves unreadable files for recovery instead of deleting
  them. Failed saves no longer mark nonexistent presets active.
- CLI processing preserves explicit caption layers unless caption/font flags
  request a change. Font-only flags preserve unsupplied fields and layer identity.
- CLI batches reject colliding output paths before writing, including case-only
  conflicts on case-insensitive or unknown volumes.
- Before previews respect photo rotation. Stale asynchronous work cannot overwrite
  current previews, loading/error state, thumbnails, or photo-import results.
- iOS layer navigation uses stable editor IDs without rewriting legacy rendering
  configs. Preset thumbnails refresh after photo, rotation, or preset changes.
- Mobile preset exports use importable JSON and safe temporary filenames; share
  cleanup and partial-failure feedback are sequenced after sharing completes.
- Export queues can clear finished failures, expose labeled actions, and announce
  waiting jobs correctly.
- CLI release archives include the shader/texture resource bundle required for
  GPU effects on machines without the source checkout, plus SHA-256 checksums.

### Compatibility
- macOS 14+ and iOS 17+ deployment targets are unchanged. The downloadable binary
  remains an unsigned macOS arm64 CLI; app builds are available from source.
- Scripts that relied on a default caption being appended to an explicit layer
  stack should now pass `--caption` or `--caption-template` explicitly.

## [2.1.0] - 2026-07-20

The Silver Efex replication release: three new effect layers that together
reproduce the Silver Efex Pro darkroom stack (B&W conversion → film grain →
rough border), built by measuring Silver Efex Pro 3 itself rather than
tuning by eye — its GUI was driven programmatically to export calibration
ramps, and the extracted transfer curves were fit into the shaders
(measurement kit and datasets in `tools/sep-measurement/`).

### Added

#### Rough Border (new shader layer)
- 14 procedural border types (clean line, double rebate, torn, brushed,
  jagged, dashed, soft fade, spatter, wavy, turbulent, grunge band, …) —
  seeded and exactly reproducible; proportional at any resolution or aspect
  ratio (all geometry in min-dimension units)
- Seed field with one-tap shuffle, plus "Vary per Image": each image in a
  batch derives its own border from a stable hash of its filename, so
  preview always matches export and re-runs reproduce
- Border color picker (defaults to black); Size displayed 2–100

#### Film Grain (new shader layer)
- Silver Efex grain model: grains-per-pixel density (higher = finer),
  soft↔hard kernel, and highlight/shadow protection so grain lives in the
  midtones
- 30 film stocks under their real names (Kodak, Ilford, Fuji, Agfa, Rollei,
  Adox, Fomapan, Bergger) with per-stock grain values **measured from Silver
  Efex Pro 3's own defaults**; manufacturer-grouped picker
- Same seed / shuffle / vary-per-image system as Rough Border; grain size
  is preview→export compensated

#### B&W Film (new shader layer)
- Six-channel spectral sensitivity conversion (R/Ye/G/Cy/B/Mg) — the film
  way of rendering color into gray; achromatic pixels are untouched
- Tonality engine **fit to measured Silver Efex transfer curves**:
  brightness is an exact gamma law (`2^(-slider/50)`), contrast a pinned
  log-odds sigmoid, zone dials use measured weight functions, and every
  control pins pure black and pure white like the original
- 30 film response profiles; the 25 films Silver Efex Pro 3 carries install
  their **measured characteristic curves** (Tri-X's S-curve, Delta 3200's
  deep toe, PAN F's paper-white shoulder, …)
- Full finishing block: split toning with the 24-preset darkroom table
  (sepia, selenium, copper, cyan, split toners, ambrotype, …), aspect-true
  vignette with shape dial, per-edge burn edges
- Two-scale structure (local contrast) with zone dials and fine structure,
  soft-limited so edges don't halo
- Levels & curves: gamma, black/white points, and the film's installed
  curve surfaced in the UI with a one-tap reset

#### Sidebar UX (from a three-lens adversarial design review)
- B&W Film and Film Grain panels organized into captioned collapsible
  sections with persisted expansion state
- Honest preset provenance: hand-editing a profile-owned dial flips the
  film / toning / stock picker to "Custom" instead of claiming a profile
  the dials no longer match; double-click reset returns dials to the
  selected profile's values
- Out-of-range preset values widen sliders instead of being silently
  clamped; accessibility labels on hidden-label pickers and icon buttons

#### Tooling
- `tools/sep-measurement/`: the GUI-automation measurement kit (CGEvent
  driver, focus-guarded export scripts, curve extraction) and the measured
  datasets — 13 tonality curves and 25 per-film characteristic curves

### Fixed
- Tone-curve bake had halved boundary tangents, bending the default curve
  into a subtle S (up to 13/255 at the quarter-tones) — caught by ramp
  parity against Silver Efex, now locked by identity tests
- Enum fields decoded from presets now fall back tolerantly on unknown raw
  values instead of throwing (a throwing decode makes PresetStore delete
  the preset file)

## [2.0.0] - 2026-07-09

Complete rewrite from Go CLI to Swift, and everything built on top of it since.
This entry was first drafted on 2026-02-24 for the rewrite itself but v2.0.0 was
never tagged; this release finally ships it, covering all work since v1.2.0
(356 commits, PRs #2–#15).

### Added

#### Swift Rewrite (2026-02)
- **FramerCore library**: standalone image-processing library on CoreGraphics/CoreImage
- **FramerCLI** (`framer`): command-line interface using Swift Argument Parser, with
  `process`, `presets`, `fonts`, and `benchmark` subcommands and `--version`
- **Framer** (macOS app): SwiftUI application with photo library, live preview,
  filmstrip, export queue, and the "Darkroom Editorial" visual design (PR #2)
- **FramerMobile** (iOS app): in progress, shares FramerCore

#### Layer-Based Composition System (12 layer types)
- **Border / Padding / Canvas / Resize / Aspect Ratio**: framing and geometry, with
  solid, dominant-color, and gradient fills; Instagram and print (10x15) formats
- **Orientation**: force landscape/portrait via 90° rotation
- **Caption**: EXIF-based captions with `{{field}}` template tokens, positioning,
  color modes, and font styling (bold/italic, any installed family)
- **Overlay**: 168 bundled textures (dirt, film dust, light leaks, wet plate, frames)
  with per-kind blend modes, tracked via Git LFS
- **Dither**: 17 algorithms (Bayer, Floyd–Steinberg, Atkinson, Sierra family,
  Jarvis–Judice–Ninke, Burkes, Stucki, Riemersma, blue noise, IGN, white noise,
  artistic drip, halftone, CMYK halftone, …) with B&W, two-tone,
  dominant-two-tone, per-channel color, and vintage-palette color modes
- **LUT**: `.cube` LUT parsing with Metal-compute rendering and CPU reference,
  user-imported LUT library, staged `benchmark lut` CLI (PR #4)
- **Shader**: 9 stylized looks (ASCII, pixel sort, crimewave, narc, shiba,
  distant past, CRT, halftone, Kuwahara) (PR #5)
- **GPU Effects bucket**: 12 user-facing Metal effects across four families —
  textCell (dots, blockify, matrixRain), printSampling (threshold, crosshatch),
  edgeField (edgeDetection, contour, waveLines, voronoi, noiseField), glitch
  (pixelSort, vhs) — ported against Grainrad WGSL references (PRs #7, #10, #12)

#### Editor & App UX
- Sidebar "harmony" system: shared layout contract, reusable control primitives,
  SHA-256 snapshot tests locking every inspector surface (PR #8)
- Config-level undo, parameter reset buttons, user-defined dither palettes,
  preset thumbnails, photo deletion from the filmstrip, app icons (PRs #9, #12)
- Presets: JSON presets in `~/Library/Application Support/Framer/presets/`,
  YAML preset/config compatibility with the v1 Go CLI schema, config discovery
  chain (`--config` → `--preset` → `./.framer.yaml` → `~/.config/framer/default.yaml`)

#### Verification
- **Golden-reference effect tests**: GPU renders locked against committed
  reference PNGs with per-effect tolerances (`EffectGPUGoldenTests`), plus GPU
  invariant/behavior tests — the successor to CPU/GPU parity testing
- WYSIWYG contract: scale-sensitive layers honor `previewBaseDimension` so the
  preview provably matches the export
- 273 SPM tests + 63 app-tier test methods; AI-agent skill library documenting
  process and architecture (PRs #13, #14)

### Fixed
- CoreGraphics QoS priority inversion on preview/export render tasks (PR #11)
- GPU-effects parameter consistency: single source of truth for defaults, sRGB
  color round-tripping, dead-slider and encoder-wiring fixes (PRs #3, #10, #12)
- HEIC/PNG color correctness on Metal texture upload; stale-index crash on
  layer deletion; preset picker and palette-selection stickiness (PRs #3, #12)

### Changed
- **BREAKING — Metal is now a hard requirement for effect rendering.** The CPU
  effect path was retired (PR #15, ADR:
  `docs/adr/2026-07-09-retire-cpu-effect-path.md`): a Metal failure throws
  instead of silently rendering a visually different CPU fallback. Kept by
  design: Riemersma dither (sole implementation), legacy hidden bucket
  variants, and the LUT CPU reference (test oracle + benchmark baseline).
  Hosts without a Metal device can no longer render `.shader`/`.dither`/
  `.gpuEffect` layers.
- Architecture: single-file Go → multi-target Swift Package + XcodeGen;
  imaging → CoreGraphics/CoreImage; FreeType → CoreText; goexif → ImageIO;
  flag → Swift Argument Parser

### Removed
- Go source code, dependencies, CI/CD workflows, and embedded font binaries
- Legacy iOS companion app (Framer-iOS/)
- Cross-platform builds (now macOS 14+ / iOS 17+ only)
- The CPU effect implementations (~2,900 lines) superseded by the GPU path

---

## [1.2.0] - 2026-01-22 *(Go era)*

- Metadata tagging improvements and default background color fix.

## [1.1.0] - 2025-10-19 *(Go era)*

- print10x15 preset for Canon Selphy printers.

## [1.0.0] - 2025 *(Go era)*

Original Go CLI implementation.

### Core Features
- Two border styles: Solid and Instagram (4:5 ratio)
- EXIF date extraction for automatic captions
- Caption templates with `{{field}}` placeholders
- YAML configuration and preset system
- Batch processing with concurrent workers and progress bar
- Multiple embedded TrueType fonts
- PNG and JPEG output formats
- Post-processing hook for external tools (JPEGmini Pro, jpegoptim)
- Cross-platform builds (macOS, Linux, Windows)
- Homebrew installation support

---
