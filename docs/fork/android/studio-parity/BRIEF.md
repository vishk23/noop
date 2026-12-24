# Training Studio on Android: brief for each page group

Owner order 2026-12-11: port the iPhone's Training Studio to Android **1:1, with nothing missing**. Earlier Android
ports left things out; this one may not. Branch `feature/training-studio`.

Read first: `docs/fork/android/STUDIO-PARITY.md` (section "How Android is built" is binding) and
`docs/fork/AGENT_RULES.md`.

## What you do, per iOS view in your group

1. Read the iOS file **completely, line by line**. List in your inventory file
   (`docs/fork/android/studio-parity/<group>.md`) every section, row, control, sheet, action, animation, empty and
   error state, accessibility label and rule the view has, as `- [ ]` lines. Tick `[x]` only when it is on Android.
2. Core op(s) in your `Packages/NoopCoreJNI/Sources/NoopCore/CoreStudio<Group>.swift` (prefix `studio.<group>.`):
   a JSON view model with every text, number, flag and `StudioTint` token the iOS view shows, computed by calling the
   **same shared functions** the iOS view calls (the `Studio*Text` enums in `Strand/Screens/StudioTexts.swift`, the
   shared `StudioController` in `Strand/Data/StudioController.swift`, `StrandTraining` types). Actions are ops too.
   Plans and sessions travel as the shared Codable (`CoreStudio.encode`, `CoreStudio.decode`, `CoreStudio.plan(args)`,
   `CoreStudio.object(dict)` to answer). The controller and its data host come in as `studio` and `host`.
3. If the iOS view holds **logic** (rules, request building, validation, formatting beyond drawing), move that logic
   into a shared Swift type in a new file `Strand/Screens/Studio<Something>Logic.swift`, symlink it into NoopCore
   (`cd Packages/NoopCoreJNI/Sources/NoopCore/Shared && ln -s ../../../../../Strand/Screens/<File>.swift <File>.swift`),
   make the iOS view call it with **no behaviour change**, and call it from your op. Guard SwiftUI-only parts with
   `#if os(iOS)`. Never write that logic a second time in Kotlin.
4. Kotlin composable with the **same name as the iOS view** (`struct X: View` → `@Composable fun X(`) in your
   `android/app/src/main/java/com/noop/ui/forge/studio/ForgeStudio<Group>*.kt` (package `com.noop.ui.forge.studio`).
   Same order, structure, spacing (iOS points as dp), corner radii, sizes, photos, symbols and states as iOS. Load the
   view model off the main thread (`withContext(Dispatchers.IO) { CoreStudio.call(context, "studio.<group>.<view>", args) }`).
5. Inline iOS literals (`Text("Next")`, `Button("Save draft")`, `String(localized: "...")`, accessibility labels)
   come through `StudioText.t("<catalogue key>", values...)` (`com.noop.core.StudioText`). The key is exactly the
   catalogue key in `Strand/Resources/Localizable.xcstrings` (`Text("\(n) weeks")` → `t("%lld weeks", n)`), written
   as one string literal in Kotlin so the gate finds it. Never an Android string resource for a Studio text.

## Shared pieces (do not edit unless you are the kit group)

- Kotlin `ForgeStudioKit.kt`: `studioTint(token)`, `studioSymbol(sfName)`, `studioPhoto(assetName)`,
  `StudioStepProfile`, `StudioSessionCard`, `StudioWeekMix`, `StudioTileBackground`, `StudioMeterBar`,
  `StudioPlanHero`, `StudioPhotoFigure`, `StudioPhotoPage`, `StudioPhotoHeader`, `StudioDeepSymbol`,
  `StudioSeasonCurve`. Swift `CoreStudioKit.swift`: `sessionCard`, `weekMix`, `profileBars`, `planHero`,
  `seasonWeeks` build their view models; embed them in your page JSON. Signatures are fixed; the kit group fills in
  the bodies at the same time as you write your pages.
- `com.noop.core.CoreStudio` (Kotlin bridge, `state`, `load`, `saveDraft`, `activate`, `update`, `rest`, `discard`,
  JSON helpers) and Swift `CoreStudio.swift` (routing, Host, JSON helpers). Do not edit them; if you need something
  there, put the exact code in your final report.
- Design: Forge tokens only (`Forge.colors`, `Forge.type`, `ForgeTokens`); see `ui/forge/ForgeTrainingFlagship.kt`,
  `ForgeComponents.kt`, `ForgeDesign.kt` for the idioms in use. No hard-coded colours or font sizes.

## Rules

- Edit only your own files (listed in your prompt) plus new shared logic files you create. Never another group's
  files, `StudioController.swift`, `StudioTexts.swift`, `CoreStudio.swift`, `CoreCall.swift`, `CoreStudio.kt`.
- No commits, no `git stash`, `reset`, `checkout`, `clean`, no push. Other agents write in this folder at the same
  time.
- Never run `xcodebuild` or `xcodegen`. Checks you may run:
  `cd Packages/NoopCoreJNI && swift build 2>&1 | grep -E "error:|Build complete"`;
  `cd android && ./gradlew compileFullDebugKotlin -q 2>&1 | grep -E "^e: "` (Gradle may wait for another agent's
  build; that is fine; never `clean`, never `--stop`);
  `python3 Tools/check_studio_parity.py` (your iOS files must show nothing missing).
  Errors in files that are not yours are other agents' work in progress: ignore them, fix yours.
- Offers, never commands; no streaks; no planning by cycle phase; no "optimal"; German UI says "Strap".
- Final report (short): files written, ops added, shared logic moved, what is not on Android yet and why, and any
  change you need in a shared file (exact code).
