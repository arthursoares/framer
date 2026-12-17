# Framer App Store readiness

Start with the Mac app, and decide the bundle-ID structure before touching Apple's side. Mac first is a recommendation, not an assumption: its sandbox entitlements are already in place (`Framer.entitlements:5-8`, `project.yml:47-48`), while the iOS app has an open iPad-orientation risk. The audit baseline is HEAD `197e6da`, 2026-12-12. Labels below: **Required** (Apple), **Recommended**, **Unverified**.

## Current status as of 2026-12-12

The website and listing assets are ready for publisher review.

- [x] Draft public pages: `docs/privacy/index.html`, `docs/support/index.html`, `docs/licenses/index.html`, and an updated `docs/index.html`.
- [x] Draft listing material: `marketing/README.md`, 10 images in `marketing/app-store/` (six Mac JPEGs at 2880 × 1800, two iPhone PNGs at 1206 × 2622, two iPad PNGs at 2064 × 2752) and `marketing/app-store/metadata/en-US.md`.
- [ ] After GitHub Pages deploys the updated site from `main`, verify the marketing, support and privacy URLs in `marketing/app-store/metadata/en-US.md:11-13`.
- [ ] **Required, still open:** an in-app privacy-policy link. A grep of `Sources` found no privacy link in either app.
- [ ] Distinguish the non-sandboxed GitHub download from the sandboxed Mac App Store build in support instructions. Update availability claims when the store listing goes live.
- [ ] **Not done:** no sandbox trial, no archive, no Validate App run, and no App Store Connect or developer account access. The account, App ID and record status are **unverified**.
- **Screenshot provenance:** the Mac images come from a scratch rendering harness around the real Mac `ContentView`, not from a Store archive. The iOS images are iOS 26.5 simulator captures of `197e6da`. They show no iPad multitasking, orientation support or upload validation. **Recommended:** retake any screenshot from the build you submit.

The existing release ZIP is ad-hoc signed and unsandboxed (`tools/release/package-macos-app.sh:272-282`), so it is not the App Store artifact. Use an Xcode archive; no new script is required.

## 1. Account, IDs and record structure (decide first)

- [ ] **Required:** active Apple Developer Program membership, an Apple Account with two-factor authentication, and a seller type (individual or organization). An organization needs a D-U-N-S Number ([enrollment](https://developer.apple.com/help/account/membership/program-enrollment)).
- [ ] **Required:** accept current agreements. The Paid Apps Agreement, bank and tax setup apply only if the app is paid or has in-app purchases ([agreements](https://developer.apple.com/help/app-store-connect/manage-agreements/sign-and-update-agreements)).
- [ ] **Required:** declare EU Digital Services Act trader status, even outside the EU ([DSA](https://developer.apple.com/help/app-store-connect/manage-compliance-information/manage-european-union-digital-services-act-trader-requirements/)).
- [ ] **Required:** check the app name is available. Names are unique per localization ([Add a new app](https://developer.apple.com/help/app-store-connect/create-an-app-record/add-a-new-app)).
- [ ] **Decide:** the repo's actual IDs are `com.arthursoares.Framer` (macOS, `project.yml:37`) and `com.arthursoares.FramerMobile` (iOS, `project.yml:87`).
  - **Universal purchase:** one record and one shared bundle ID, so the iOS ID would change to match. Separate Xcode targets are still used, and versions can differ by platform ([Add platforms](https://developer.apple.com/help/app-store-connect/create-an-app-record/add-platforms)).
  - **Independent apps:** two records and two IDs, as the repo is configured today. This works for free or paid apps.
  - Separate records cannot be merged, and a universal app cannot later drop a platform once two versions are approved.
- [ ] After deciding: check existing App Store Connect records, register the App ID, and create the matching App Store Connect record.

## 2. Build path and version floors

Working sequence, all **Recommended** except where Apple's flow requires it:

- [ ] Xcode **Product > Archive** with the `Framer` scheme (archive config is Release, `project.yml:126-150`).
- [ ] Organizer > **Validate App**, then **Distribute App > App Store Connect**.
- [ ] Optional: TestFlight as a dry run. It does not replace any App Review requirement ([TestFlight](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/)).
- [ ] **Required:** select the build, **Add for Review**, then **Submit for Review** ([Submit an app](https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/submit-an-app)).

**Version floors:** the current rule requires iOS uploads built with Xcode 26 and the iOS 26 SDK. A **future** rule from April 2027 requires Xcode 27, the iOS 27 SDK and an iOS 15 deployment target ([upcoming requirements](https://developer.apple.com/news/upcoming-requirements/), [Submitting](https://developer.apple.com/ios/submit/)). The iOS 17 deployment target (`project.yml:72,109`) and the installed Xcode 26.6 with SDK 26.5 meet the current floor. I found no macOS-specific floor. No archive has been run, so no claim is made that one passes. Both apps are 3.0.0 build 1 (`project.yml:40-41,90-91`), and the build number must increase on every upload.

## 3. Listing checklist (Required unless marked)

Drafted fields are in `marketing/app-store/metadata/en-US.md`. Each still needs confirmation by the publisher.

- [ ] Description, keywords and screenshots for each supported platform ([platform version information](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information)). **Drafted.**
- [ ] Support URL leading to real contact information, and copyright. **Drafted** as a GitHub-issues page; the contact path and copyright holder need the publisher's confirmation.
- [ ] Category. **Drafted** (Photography on Mac, Photo & Video on iOS); `project.yml:43` sets photography for macOS.
- [ ] Age-rating questionnaire ([age rating](https://developer.apple.com/help/app-store-connect/manage-app-information/set-an-app-age-rating)). **Not drafted.**
- [ ] Content-rights answer, and privacy answers. **Not drafted.**
- [ ] Price and availability ([Set a price](https://developer.apple.com/help/app-store-connect/manage-app-pricing/set-a-price)). **Not decided.**
- [ ] Reviewer contact and import → edit → export steps. Review notes are **drafted** (`marketing/app-store/metadata/en-US.md:46-50`); the contact is not. Metadata must be final, with no placeholders ([guideline 2.1](https://developer.apple.com/app-store/review/guidelines/)).

## 4. Privacy and content rights

- [ ] **Required:** a privacy-policy link in the app and in metadata ([5.1.1(i)](https://developer.apple.com/app-store/review/guidelines/)). A policy page is drafted; the in-app link is open (see status).
- [ ] No obvious networking or analytics in app or core source. On-device-only processing is not collection ([app privacy details](https://developer.apple.com/app-store/app-privacy-details/)). **Recommended:** confirm the final binary and dependencies before answering "Data Not Collected".
- [ ] Exports **can retain GPS if present** by default (`Sources/FramerCore/EXIF/MetadataWriter.swift:29-58`, `Sources/FramerCore/Models/ProcessingConfig.swift:227`, `Sources/FramerCore/Processing/FrameProcessor.swift:127`). A "Strip EXIF metadata" option exists on both platforms (`Sources/FramerApp/Inspector/InspectorView.swift:171`, `Sources/FramerMobile/Editor/OutputControls.swift:60-64`). The draft policy and listing text disclose this; it is not developer collection.
- [ ] iOS uses `PhotosPicker` (`Sources/FramerMobile/Editor/EditorView.swift:119,167`) and no broad PhotoKit calls were found, so don't add permissions unnecessarily.
- [ ] No tracked `PrivacyInfo.xcprivacy` was found. Apple's [required-reason API page](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api) lists iOS and iPadOS, not native macOS. Mac use of `UserDefaults` (for example `Sources/FramerApp/App/PreferencesView.swift:24-42`) does not establish an iOS manifest requirement. `Sources/FramerCore/Processing/LUTMetalRenderer.swift:133-198` uses `DispatchTime.now().uptimeNanoseconds` for timing, which Apple doesn't name explicitly. Check the iOS archive and dependencies, including Yams (`Package.swift:17-20`), and declare listed APIs where needed.
- [ ] Export-compliance questions are answered in App Store Connect. `Sources/FramerCore/Presets/PresetStore.swift:162` uses CryptoKit MD5 for IDs, not photo encryption. The absent `ITSAppUsesNonExemptEncryption` key is not a blocker ([export compliance](https://developer.apple.com/help/app-store-connect/manage-app-information/overview-of-export-compliance)).
- [ ] **Recommended:** finish the rights audit ([5.2.1](https://developer.apple.com/app-store/review/guidelines/)). `docs/licenses/index.html` now credits Atkinson, Source Code Pro, Yams and the demo images. It says that sources and licenses for the 168 texture overlays "aren't currently listed". That gap is still open.

## 5. What validation will not prove

Organizer validation **does not prove sandbox runtime behavior or iOS privacy-manifest completeness**. The sandbox trial has not been done. Test these separately, **Recommended**:

- [ ] Mac, sandboxed Release build, with Git LFS hydrated: file import and drag-drop. Drop access stops right after `addPhotos` (`Sources/FramerApp/Canvas/CanvasView.swift:177-179`), so test preview and a late batch export.
- [ ] Presets, LUT import, and overlays/Metal. The Xcode project has no guard against LFS pointer-file textures.
- [ ] iOS review as a separate pass. iPad plus portrait-only (`project.yml:95`) is a **risk only**, not reproduced.
