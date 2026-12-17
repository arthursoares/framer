# Framer launch assets

Prepared 2026-12-12 from `197e6da`. These are **drafts**, not an App Store submission. The source checkout is ahead of the public v3.0.0 download. Compare captures with the build you intend to submit.

- [English listing and review notes](app-store/metadata/en-US.md)
- [App Store readiness checklist](../reports/Framer%20App%20Store%20readiness.md)
- [Website and demo photography](../docs/media/README.md) · [social sharing image](../docs/media/social.jpg) (1200 × 630)
- [Apple screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/) · [App Review Guidelines §2.3](https://developer.apple.com/app-store/review/guidelines/#accurate-metadata)

## Mac gallery

Use the six numbered JPEGs in order. Each is a 2880 × 1800 opaque RGB image. Headlines sit outside the editor. The interface is the real Mac `ContentView`, rendered at 2× with an isolated preset library and sample selections. No personal library, customer data or reconstructed controls are shown.

| 01 · Editor | 02 · Framing |
| --- | --- |
| [![Color coast with preset thumbnails](app-store/macos/01-editor.jpg)](app-store/macos/01-editor.jpg) | [![Warm border and a caption around the architecture study](app-store/macos/02-framing.jpg)](app-store/macos/02-framing.jpg) |
| **03 · Film** | **04 · ASCII** |
| [![Black-and-white coast with the grain controls open](app-store/macos/03-film.jpg)](app-store/macos/03-film.jpg) | [![Architecture rendered in ASCII characters](app-store/macos/04-ascii.jpg)](app-store/macos/04-ascii.jpg) |
| **05 · Presets** | **06 · Batch export** |
| [![A saved look applied to the architecture photo](app-store/macos/05-presets.jpg)](app-store/macos/05-presets.jpg) | [![Six photos selected after a batch export](app-store/macos/06-batch.jpg)](app-store/macos/06-batch.jpg) |

### Photography and capture notes

Use the two [demo originals](../docs/media/README.md#demo-photography) as a pair: cool cliffs for grain and tonal detail; warm geometric architecture for prints and type. For comparable retakes:

1. **Coast:** use a 58 px warm-white border. Expand the preset grid.
2. **Gallery:** use a 5 px dark border, 94 px cream padding and a bottom caption, “STUDY 02 / LIGHT AND FORM”. Open Padding.
3. **Silver:** apply the B&W Film, Film Grain and Rough Border layers from [coast-film](../docs/media/recipes/coast-film.yaml), then a 40 px border. Open Film Grain.
4. **Ink:** start from [architecture-ascii](../docs/media/recipes/architecture-ascii.yaml). Use 13 px cells, 0.88 intensity, 1.45 exposure, a `#E97940` to `#FFE6C0` gradient and a 25 px navy border.
5. **Memory:** apply the [Distant Past](../docs/media/recipes/coast-color.yaml) shader at 0.43 intensity with a 34 px border. Show the preset grid. These are sample user presets, not a promise of bundled presets.
6. **Collection:** select six images, including a crop of the cliffs and example finishes. Use a fine white line inside a dark border, enable Strip EXIF metadata and export the selection. Capture the completed export.

## Mobile gallery

These are real iOS 26.5 simulator captures from the same commit, with demo photos loaded on launch. Use the coast first to introduce the editor, then the building to show the output controls. The `film` preset adds framing and a caption template; the generated coast photograph has no camera metadata to populate that template.

| Device | Layers · Film | Output · Minimal |
| --- | --- | --- |
| iPhone 17 Pro · 1206 × 2622 | [Coast](app-store/iphone/framer-ios-iphone-17-pro-coast-film-layers.png) | [Architecture](app-store/iphone/framer-ios-iphone-17-pro-architecture-minimal-output.png) |
| iPad Pro 13-inch · 2064 × 2752 | [Coast](app-store/ipad/framer-ios-ipad-pro-13-coast-film-layers.png) | [Architecture](app-store/ipad/framer-ios-ipad-pro-13-architecture-minimal-output.png) |

These images do not verify iPad multitasking, orientation support or upload validation. Check the required device slots in App Store Connect when submitting the mobile build.

## Before publishing

1. Verify photo, texture, font and dependency rights. Confirm the contact details and privacy text with the publisher. Public issues are not a private support address.
2. Preview the GitHub Pages site with `python3 -m http.server 8000 --bind 127.0.0.1 --directory docs`. Check [the homepage](http://127.0.0.1:8000/), comparison slider, support, privacy and credits pages.
3. After publishing, test the public URLs from the listing, add the privacy link inside each shipping app and verify actual data practices and dependencies before completing the privacy questionnaire.
4. Review the first three screenshots at small sizes, then check every screenshot against its platform build. Keep the GitHub download separate from the store listing. Only add an App Store badge once there is a real product URL.
