# Agent runs, 2026-12-08

Fourteen read-mostly agent runs from one cloud session, written against `origin/main` at `e808f5b1b`.
Nothing here was compiled or tested: the container had no Swift toolchain and no Android SDK.
Every finding needs a check on the owner's local 13.1 tree before it is acted on.

| File | What |
|---|---|
| `bughunt-StrandAnalytics.md` | 6 findings (3 confirmed): journal weekday time zone, zone-time gap cap, cycle run split |
| `bughunt-WhoopStore.md` | 4 findings: sibling adoption calendar and re-run, Room cut-off day east of UTC, provenance re-key |
| `bughunt-Import-JNI.md` | Imported sleep efficiency scale, Swift nutrition CSV vs Kotlin, per-row slash dates; JNI clean |
| `bughunt-Training-Core.md` | 20 findings: assisted exercises, block deload compounding, volume readouts, race planner, AI-41 numbering |
| `core-migration-candidates.md` | 23 pieces of logic to move into the core, 5 work packages; #993 bare-sleep rule first |
| `maintenance-audit.md` | Dead code, catalogues, oversized files, duplication, swallowed errors, test triggers; 14 clean-up packages |
| `android-parity-plan.md` | Package 4: what is done, what is open, core/JNI ops first |
| `decision-briefs.md` | The open owner decisions with options and recommendations |
| `release-notes-13.1-draft.md` | Draft notes for 13.1.0 with TODO(owner) markers |
| `issue-drafts.md` | Draft replies to the open issues; nothing posted |
| `docs-layout-proposal.md` | Docs inventory and target layout; stage 1 (links, banners) applied, stage 2 (archive moves) on hold |
| `forks-scan.md` | Active ryanbr/noop forks since 2026-10-25: 21 adoption candidates |
| `website-report.md` | Website audit; fixes on branch `claude/site-polish-2026-12-08` of the site repository |
