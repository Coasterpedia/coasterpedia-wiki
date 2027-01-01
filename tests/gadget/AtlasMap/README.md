# AtlasMap harness

## tier_tests.js

    node Gadgets/AtlasMap-harness/tier_tests.js

## lifecycle_tests.js

    node Gadgets/AtlasMap-harness/lifecycle_tests.js

The infobox map's Operating/Everything vs Current/Everything axis — which
question a scope asks (Module:Maps `spec.lifecycle`) and that the gadget
divides the pins the way the infobox above it divides its counts.

Covers the pure decisions in `atlas-map-tiers.js` (tier boundaries, radius
scale, label placement, bbox snapping) and the payload reader plus status→page
map in `atlas-map-api.js`. No browser needed. 23 checks.

## bar-layout.html

    node Gadgets/AtlasMap-harness/build-bar-layout.js

**Generated — edit `build-bar-layout.js`, never the HTML.** It inlines the real
stylesheets, in the cascade order the wiki uses them:

1. `Design/tokens/*.css` then `Citizen.css` — a stand-in for the site-wide
   tokens. AtlasMap now leans on these entirely, so without them the page has
   no colours at all. `Design/tokens/` is a prototyping recreation and must
   never be deployed; `Citizen.css` is the mirror of the real page and is where
   `--background-color-progressive-subtle` and the pure-white light surfaces
   actually come from.
2. `Gadgets/cp-primitives/cp-primitives.css` — the real primitives gadget. The
   control row is `.t-facet` and `.t-segmented`, so the mock exercises the
   shared classes rather than a copy of them.
3. `Gadgets/AtlasMap/atlas-map-styles.css` — the real gadget stylesheet.

The markup is `atlas-map-main.vue`'s template with the directives resolved by
hand; keep the two in step. It exists because the `<script>`-only harness
cannot render a `.vue` template and Vue modules do not execute outside
MediaWiki, so this is the only way to eyeball the bar's layout, wrapping and
theming without deploying.

Samples cover desktop / tablet / mobile widths, one type filtered off (the chip
drops its count, because at the attraction tier the query never fetches the
hidden types) and the error state.

Two things it taught the hard way, both worth preserving if you regenerate it:

- **It needs `<meta name="viewport" content="width=device-width,initial-scale=1">`.**
  Without it a mobile emulator uses its 980px default layout viewport and the
  `max-width: 720px` media query never fires — so the "mobile" sample silently
  shows desktop CSS.
- **Narrowing a container does not test the media query.** The query keys off
  the viewport, so resize the browser/emulator, not the wrapper. The width
  samples in the file only show how the layout degrades in a narrow column.

The **Toggle theme** button top-right swaps both theme classes at once —
`theme-dark` for the prototyping tokens and `skin-theme-clientpref-night` for
Citizen's and the primitives'. Removing only one leaves the page half-themed.

One caution: some headless screenshot pipelines render `oklch()` from the wrong
theme even when the computed values are right. If a capture looks dark on a
light page, check `getComputedStyle` before believing it.
