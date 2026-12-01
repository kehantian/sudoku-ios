# Icon probe (I1) — temporary

CI-only probe for the layered Icon Composer app icon (PLAN-icon §4 unknowns 1–6, batch I1). Nothing here is
part of the app build: `project.yml` does not reference this folder. It is removed or promoted into `App/` in I2.

- `AppIcon.icon/` — concept C1 "Nine Beads" (v2 geometry): background gradient in `icon.json`
  (light `#5290FB`→`#2861E2`, dark `#18213B`→`#080B16`), `fg1.svg` large r96 + medium r74 beads as glass
  (white with translucency in light, `#3B73E6` in dark), `fg2.svg` small r56 beads solid white.
  `fg1.svg` is drawn grey `#808080` on purpose: grey beads in an `ictool` render mean the icon.json layer fill
  was ignored. Every key name in `icon.json` is unverified recall; the probe's actool/ictool output is the truth.
- `AppIconMin.icon/` — one group, one layer, no fills (the smallest document actool should accept).
- `AppIconOrder.icon/` — group 1 red square over/under group 2 green circle, to learn which group is frontmost.
- `tools/` — the probe steps run by `.github/workflows/icon-probe.yml`; `make_variants.py` writes a ladder of
  `icon.json` variants (one key family per step) so a rejection points at the key that caused it.

The workflow uploads the `icon-probe` artifact (`summary.md`, `results.env`, `logs/`, `renders/`). It runs on
`workflow_dispatch` and on pushes to main that touch this folder or the workflow; `ci.yml` ignores such pushes.
