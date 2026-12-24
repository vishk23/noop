# Kit group: the Studio's shared pieces

iOS: `StrandiOS/Forge/Studio/StudioKit.swift`, `StrandiOS/Forge/Studio/StudioVisuals.swift`.
Android: `ui/forge/studio/ForgeStudioKit.kt`. Core: `CoreStudioKit.swift` (view models, no ops of its own).

| iOS | Android | Core view model |
|---|---|---|
| `StudioStepProfile` (intensity bars by step, highlight) | `StudioStepProfile(bars, tint, highlight)` | `profileBars` |
| `StudioSessionCard` (compact and full: symbol tile, title, minutes, key mark, content line, exercises with sets, drills, profile foot) | `StudioSessionCard(card, compact)` | `sessionCard`, `setsLine` |
| `StudioWeekMix` (total and one bar per kind) | `StudioWeekMix(mix)` | `weekMix` |
| `StudioProminentText` | `studioProminentText(enabled, on)` | |
| `StudioPressStyle` (0.97 spring, dim with reduced motion) | `Modifier.studioPressStyle(interaction)` | |
| `StudioTileBackground` | `StudioTileBackground(tint, radius)` | |
| `StudioMeterBar` | `StudioMeterBar(value, tint, height)` | |
| `StudioPlanHero` (photo, title, subtitle, figures) | `StudioPlanHero(hero, height, topInset)` | `planHero` |
| `StudioPhotoFigure` | `StudioPhotoFigure(value, label)` | |
| `StudioPhotoPageChrome`, `studioPhotoPage` | `StudioPhotoPage(title, photoGone, onClose, content)` (exception file says why) | |
| `studioPhotoGone` (header bottom above 110 pt) | `Modifier.studioPhotoGone(onChange)` | |
| `StudioPhotoHeader` | `StudioPhotoHeader(photo, title, eyebrow, ...)` | |
| `StudioDeepSymbol` | `StudioDeepSymbol(symbol, tint, size)` | |
| `StudioSmoothPath.line`, `.area` (Catmull-Rom) | smooth path helpers in the kit | |
| `StudioSeasonCurve`, `levelY`, `scaleLabel` | `StudioSeasonCurve`, `studioSeasonLevelY`, `StudioSeasonScaleLabel` | `seasonWeeks` |
| `StudioKind.tint`, `.symbol`, `.photo` (shared `StudioTexts.swift`) | `studioTint(token)`, `studioSymbol(name)`, `studioPhoto(name)` | tokens in every view model |
| Accessibility: reduced motion | `studioReduceMotion()` over the app's `rememberReduceMotion` | |
