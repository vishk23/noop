# Calm chrome round (2026-12-14)

The owner asked why Today looks dated. Audit with every Today widget, light and dark, card transparency 0, 78
and 100, then a walk through Training, Food, Sleep and Health in light and dark (demo data, iPhone simulator).
The owner agreed the direction below on 2026-12-14. It applies to the whole app, on iOS and Android alike,
through the shared components first.

## Direction

- **Product:** an offline companion to the strap that says each morning where the body stands.
- **Character:** awake, honest, outdoors.
- **World:** a mountain morning. Today's day scene stays (owner rule) but calmer: less saturated, lower, a quiet
  sky for the type.
- **Moments:** the three score rings and the "Your day" curve. Strong colour lives there and in charts whose
  colours mean a series.
- **Signature:** the three ring colour dots, used the same way everywhere, in place of coloured icon squares.

The rings keep their glow (owner rule). Everything else stops glowing.

## Why it reads as dated

1. Today's scene is a saturated photograph with a chalet across half the first screen; Food has a second one.
2. Frosted cards over the photo (iOS 7). At transparency 0 the ring labels sit on grass and barely read.
3. Coloured icon squares before rows (Settings-app pattern): Today's advice and sleep rows, Momentum, the
   last workout, what works, Training's week goals, Health's areas.
4. A colour wash per tile (Today's measure tiles, Health's areas and report tiles), and tinted circles in tile
   heads.
5. Uppercase tracked labels: RECOVERY, STRAIN, SLEEP, SCHLÄGE PRO MINUTE.
6. Glow on bars, the energy ring, the food ring, Momentum, AgeLess and the bell; stronger in dark mode.
7. Same-width cards stacked with no rhythm; bold headlines ending in a period; hyphenated or cut words
   ("Kohlenhy-drate", "Vergangenes Trai-ning", "Strap nicht verbun…"); explanatory lines repeated
   ("Nach links wischen …" twice on Today, the hold-to-move hint on Training and Health).

Not dated, keep as they are: the rings, the "Your day" curve, "What changed", the AgeLess bar, the Sleep tab's
night card and week bars, Training's body figures.

## Findings by shared component

| Component (iOS / Android) | Today | Other pages | Change |
|---|---|---|---|
| `ForgeGlow` (`ForgeTileKit.swift`) / `ForgeGlow*` composables | bars, areas, energy ring | food ring, AgeLess | opacity 0 everywhere but the score rings |
| Measure tile wash (`TodayMetricTile` wash, `ForgeMeasureWidget`) / `ForgeTodayTile` | every small tile | | neutral surface, tint only on the line and the symbol |
| Tile head symbol in a tinted circle | measure tiles | | plain symbol in the secondary text colour |
| Coloured icon squares (rows with a filled rounded square) | advice, sleep line, Momentum, last workout, what works | Training week goals, Health areas | symbol in the secondary colour, no square; a ring dot where the row is about a score |
| Health area and report tiles (`ForgeHealthView.swift` 569, 619) | | Health | neutral surface with hairline, area colour on the symbol only |
| `ForgeHeaderIcon` glow and pulse, amber bell | header | every tab header | bell neutral with a small dot for unread; no glow, no pulse |
| Uppercase tracked labels (`.tracking(1…)`, 12 sites in 8 files) | ring labels, live HR | detail pages | sentence case, no tracking |
| Momentum card stroke gradient and wash | Momentum | | hairline, no wash |
| Food ring glow | | Food | no glow |
| Tab bar selection tint | blue on Today, green on Training | | one accent, or the area colour that the page itself uses (Training is orange on its page, green in the bar) |
| Today scene | top of Today | Food photo header | desaturated, shorter fade; in dark mode the dusk picture as the diet card already does |

## Smaller fixes found on the walk

- Today: three spellings of one night ("7 h 15 Min.", "7:15 h", "7 h 15 min"); "1.945 kcal" twice in the energy
  card; the strap status four times; short headlines with periods; "Noch keine Notiz." on the coach tile.
- Training: "Vergangenes Training protokollieren" hyphenates on the button.
- Health: "Außerhalb deines üblichen Bereichs" stands twice in one card; the Live values row is pure white
  while every other card is the raised surface.
- Sleep: the heart rate lane under "Phasen in Spuren" is empty with demo data (check whether real nights fill it).

## Build order

1. Shared components on iOS (glow, tile wash, head symbol, icon squares, header icon, tracked labels).
2. Today's own pieces (scene, Momentum card, copy fixes), then the other tabs' own pieces.
3. Android mirrors each step (`ForgeTileKit`/`ForgeTodayTile`/`ForgeHeader` composables, `screen-map.json`).
4. One photo round, iOS and Android side by side, light and dark; one difference list, one fix pass.

## Decisions this supersedes

- 2026-12-07 "graphics that glow the way the rings above them do" (tile kit): only the rings glow now.
- 2026-11-28 header controls: the bell no longer glows or pulses for unread; a dot says it.
- 2026-11-03 colourful by default stays: the colour per area moves from surfaces to symbols, charts and
  the tab, not out of the app.
