# Training Studio: design direction (S62)

Owner brief, 2026-12-11: the Studio looked old; "big photos, bold" (S34, S60), then "ein 10.000 Mal besseres
Design". This note is the contract every Studio page is built and checked against. It changes how the Studio
looks, never what the planner decides.

## Thesis

The Studio is the plan you can see: one photo that says what you train for, one season drawn in hours, one week
of rich tiles in the colours of their kinds. It refuses the category default of grey cards with small symbols
and sentences under every number.

## The world

- **Ground:** the system's grouped canvas, light and dark, as everywhere in Forge. Colour lives in photos and in
  data, never in washes behind whole pages.
- **Photos lead.** Every page opens on one: the plan, the reveal, the way to the goal, a session, the plan check,
  the forecast, what the training shows, quick start. Only photos already in the app (no drawn scenes, no AI
  look); new ones come from the owner.
- **One colour to press:** Training's orange (`ForgeColor.trainingAccent`, text `onTrainingAccent`) for every
  button, toggle, link, selected chip and progress bar, as on the Training page. The kinds' colours
  (`StudioKind.tint`) belong to data: tiles, bars, the season's areas, deep symbol tiles.
- **Type:** SF Rounded bold for titles and figures, the system face for reading. Figures put their name small
  above a large value (scoreboard style), so "Sessions" over a 1 is right in every language. Lengths under
  ninety minutes are minutes ("20 min"), longer ones hours.
- **Tiles:** a session is a deep tile in its kind's colour. An endurance session with steps wears its step shape
  along the tile's foot, white on the colour: intervals read as teeth. A steady session keeps its kind's symbol
  instead, because one even band along the foot read as a progress bar. A free day is a quiet line (a rest day is
  a non-event, so it stays uncoloured); today carries a filled orange mark.
- **Charts:** real values on labelled axes. The season band draws the busiest week's time and half of it as
  labelled lines; their words stand at the band's visible right edge, outside the scrolling season, so they stay
  on screen at every text size.
- **Photo pages:** the plan, its check, its outlook and the profile open on an edge-to-edge photo under a clear
  bar (`studioPhotoPage`); the bar takes its material and the page's name back once the photo has scrolled away.
- **No card in a card:** on the Training tab the plan is one card (photo edge to edge, season, today), and "Your
  week" and any offer stand beside it as cards of their own.
- **One filled button per screen.** Removing is a red symbol beside the start, or a red word on a plain capsule,
  never a filled pill. Back in the builder is a neutral circle.
- **Motion:** a week change springs the board in from below; the plan's bar takes its material and the plan's
  name once the photo has scrolled away; presses give a slight give. Under Reduce Motion, crossfades only.
- **Words:** one idea per line, no number said twice on one screen, plain words (no "goal 1", say the goal).
  A heading never has a small line above it: the plan's name, the weekday or the step stand under the title.
- **Rings stay:** the app's glowing rings are its identity (owner rule), so "Your week" draws done of planned as
  one ring in Charge's colour, the one place a non-orange colour marks progress.

## Signature move

The season band with its hour lines: the whole plan at a glance, tap a week and the board below springs to it.

## Kept on purpose

Offers instead of orders, no streaks, no planning by cycle phase, no "optimal", the comeback after illness, the
glowing rings and the app's identity elsewhere.

## Seed

seed: none (unavailable). The direction is owner-pinned ("big photos, bold", S34 and S60), so no concept roll ran.

## Checks

Each page is photographed light, dark and at a large text size on demo data and scored with the impeccable
critique (Nielsen's ten heuristics, 0 to 4 each); a page counts as done at 32 of 40 or more.
