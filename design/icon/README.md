# App icon — C1 "Nine Beads" (九珠), v2

Source of truth for the app icon artwork. The icon that ships is the Icon Composer document
`App/AppIcon.icon/` (`icon.json` + `Assets/fg1.svg`, `Assets/fg2.svg`). Xcode 26's `actool` compiles it into
`Assets.car` as a layered Liquid Glass icon (default, dark and tinted/clear renditions). There is no flat
`AppIcon.appiconset` any more; the deployment target is iOS 26.0, so no legacy PNGs are needed.
Platforms: iOS and iPadOS only (`"supported-platforms": {"squares": "shared"}`).

## Concept

Nine round beads in three sizes on a 3×3 lattice, with one bead of each size in every row and column. That is a
Latin square, the Sudoku rule, drawn without digits or grid lines.

| Layer | Beads (centre, radius in the 1024 canvas) | Role |
|---|---|---|
| `fg1.svg` | large r96 at (512,282) (742,512) (282,742); medium r74 at (282,282) (512,512) (742,742) | glass, translucent |
| `fg2.svg` | small r56 at (742,282) (282,512) (512,742) | solid (translucency off) |
| background | no image: a vertical two-stop gradient in `icon.json` | |

`bg.svg` here is only a reference picture of the light background; it is not part of the bundle.

## Colours (all in `App/AppIcon.icon/icon.json`)

The SVGs carry a single white fill. Every per-appearance colour is a `fill-specializations` entry in
`icon.json`, so the colours are edited there, not in the SVGs.

| Part | Default (light) | Dark | Tinted / Clear (mono) |
|---|---|---|---|
| Background gradient (top → bottom) | `#5290FB` → `#2861E2` | `#18213B` → `#080B16` (navy) | system supplied |
| `fg1` glass beads (group `fg1-glass-beads`) | `#FFFFFF`, translucency 0.5 | `#3B73E6` (blue glass), translucency 0.5 | `#A6A6A6`, translucency 0.5 |
| `fg2` small beads (group `fg2-small-beads`) | `#FFFFFF`, solid | `#F2F6FF`, solid | `#FFFFFF`, solid |

- Light: white glass on the app's accent blue.
- Dark: the background turns navy and the colour moves into the glass, so the icon stays blue.
- Tinted and clear are luminance based: `fg2` is pure white so the small beads stay the brightest marks, and
  `fg1` is a mid grey so the glass beads stay distinct from both the small beads and the dark background.
- Groups: `fg2` is listed first because the first group is expected to be frontmost. The I1 order test gave
  no result, so this is not confirmed; the beads do not overlap, so order only affects shadows. Check the renders.
  Both groups have specular on;
  `fg2` casts a neutral shadow, `fg1` a layer-colour shadow (opacity 0.5).
- Colour strings use the `srgb:r,g,b,a` form (0–1 components), as the I1 probe compiled.

Large and medium beads share one layer and one tone. If they should differ again (the I0 drafts used two
blues), split `fg1` into two layers in the same group, each with its own fill.

## Editing and regenerating

1. Edit the geometry in `design/icon/fg1.svg` / `fg2.svg`. Keep the 1024×1024 canvas, keep opaque single-colour
   fills, outline any strokes, and use no text or gradients inside the SVGs.
2. Copy them into the bundle: `cp design/icon/fg1.svg design/icon/fg2.svg App/AppIcon.icon/Assets/`. CI's
   `scripts/verify-icon.sh` warns when the two copies differ.
3. Edit colours, translucency, shadow and specular in `App/AppIcon.icon/icon.json` and update the table above.
   You can also open `App/AppIcon.icon` in Icon Composer (inside Xcode 26) on a Mac and save from there.
4. Push. The CI `app` job builds the app and then:
   - **Verify app icon** (`scripts/verify-icon.sh`) fails the job unless the project has exactly one
     `AppIcon.icon` reference (`wrapper.icon`), the built `Sudoku.app` has `Assets.car` with the layered
     `AppIcon` (IconImageStack plus 1024 renditions for any, dark and tintable appearances), no stray
     `icon.json` or `.icon` is copied, and `CFBundleIconName` is `AppIcon`.
   - **Render app icon (ictool)** (`scripts/render-icon.sh`) writes Apple's own renders of the document
     (Default, Dark, Tinted light/dark, Clear light/dark at 1024) to the `icon-renders` artifact. It never
     fails the job; `README.txt` in the artifact lists which renditions worked.
   - The UI test `HomeScreenIconTests` saves `light-20-home-screen.png` and `light-21-home-icon.png` per device
     in the `screenshots` artifact (the installed icon on the simulator home screen, light appearance).

Locally on a Mac, after a build:

```sh
scripts/verify-icon.sh build/DerivedData/Build/Products/Debug-iphonesimulator/Sudoku.app Sudoku.xcodeproj/project.pbxproj
scripts/render-icon.sh App/AppIcon.icon icon-renders
```

## Previews

Any preview made on Linux (flattening the SVGs with fixed opacity) is only an approximation: it shows
composition and proportion but not the refraction, specular edge, shadows or the real clear and tinted looks.
The reference is the `ictool` renders in the CI `icon-renders` artifact (or Icon Composer on a Mac), and the
home-screen screenshots from the UI test.
