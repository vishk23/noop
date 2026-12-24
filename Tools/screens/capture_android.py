#!/usr/bin/env python3
"""Open every registered page of the Android demo app, in every language, scroll through it and keep what it showed.

For each page x language x appearance: stop the app, set its language (the app's own setting, or the en-XA
per-app locale for the pseudo run), cold-start it on the page's start route, then dump the view hierarchy, take
a screenshot and swipe up until a swipe changes nothing inside the scrolling container (or the viewport cap).
Each page's viewports and the union of their texts, with bounds, land in
artifacts/screens/<run>/android/<lang>/<page folder>/ (see layout.py); manifest.json lists the run.

Needs one running emulator or device (adb devices) with the demo debug APK installed
(`./gradlew assembleDemoDebug`); installs nothing itself. Screenshots come from the demo seed only.

    python3 Tools/screens/capture_android.py --tier core --langs all --pseudo
    python3 Tools/screens/capture_android.py --pages "tab:today goals" --langs "de ru" --appearance both
    python3 Tools/screens/capture_android.py --list --tier core          # the plan, without a device

Screenshots are taken for the languages in --shots (default: en de ru pl zh, the visual review's set); the
other languages are captured as text only, which is what the scan needs and is about twice as fast.
"""
from __future__ import annotations

import argparse
import datetime as _dt
import subprocess
import sys
import time
from pathlib import Path

if __package__ in (None, ""):
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
    __package__ = "screens"

from . import android_prefs, languages, layout, registry, routes, uidump  # noqa: E402

DEFAULT_SHOTS = "en de ru pl zh en-XA"
PERMISSIONS = ["BLUETOOTH_SCAN", "BLUETOOTH_CONNECT", "ACCESS_FINE_LOCATION", "POST_NOTIFICATIONS"]


class Adb:
    def __init__(self, serial: str | None = None, adb: str = "adb", verbose: bool = False):
        self.base = [adb] + (["-s", serial] if serial else [])
        self.verbose = verbose

    def run(self, *args: str, text: bool = True, stdin: bytes | None = None, timeout: float = 60) -> subprocess.CompletedProcess:
        cmd = self.base + list(args)
        if self.verbose:
            print("  $", " ".join(cmd), file=sys.stderr)
        return subprocess.run(cmd, capture_output=True, text=text and stdin is None, input=stdin, timeout=timeout)

    def shell(self, *args: str, timeout: float = 60) -> str:
        return self.run("shell", *args, timeout=timeout).stdout

    def sdk(self) -> int:
        try:
            return int(self.shell("getprop", "ro.build.version.sdk").strip())
        except ValueError:
            return 0


class Capture:
    def __init__(self, args: argparse.Namespace, reg: dict):
        self.args = args
        self.reg = reg
        self.adb = Adb(args.serial, args.adb, args.verbose)
        defaults = reg.get("defaults", {}).get("android", {})
        self.package = args.package or defaults.get("package", "io.github.dx23876.noop.demo.debug")
        self.activity = args.activity or defaults.get("activity", "com.noop.ui.MainActivity")
        self.app_locale_set = False

    # --- device --------------------------------------------------------------------------------------------

    def check_device(self) -> None:
        devices = [l for l in self.adb.run("devices").stdout.splitlines()[1:] if l.strip().endswith("device")]
        if not devices:
            sys.exit("no running emulator or device (adb devices lists none)")
        if f"package:{self.package}" not in self.adb.shell("pm", "list", "packages", self.package):
            sys.exit(f"{self.package} is not installed (build and install the demo debug APK first)")

    def prepare(self) -> None:
        # Animations off: an endless animation keeps the window from going idle, and uiautomator then
        # returns no hierarchy at all.
        for key in ("window_animation_scale", "transition_animation_scale", "animator_duration_scale"):
            self.adb.shell("settings", "put", "global", key, "0")
        for perm in PERMISSIONS:
            self.adb.shell("pm", "grant", self.package, f"android.permission.{perm}")

    def set_language(self, lang: str) -> None:
        self.adb.shell("am", "force-stop", self.package)
        existing = self.adb.shell("run-as", self.package, "cat", android_prefs.PREFS_FILE)
        if "No such file" in existing or "<map" not in existing:
            existing = ""
        pseudo = lang == languages.PSEUDO_ANDROID
        xml = android_prefs.capture_prefs(existing, None if pseudo else lang)
        # run-as starts in the app's data folder; the app is stopped, so nothing writes the file back over this.
        res = self.adb.run("shell", f"run-as {self.package} sh -c 'mkdir -p shared_prefs && cat > {android_prefs.PREFS_FILE}'",
                           stdin=xml.encode("utf-8"))
        if res.returncode != 0:
            sys.exit(f"could not write the app's preferences with run-as (debuggable build?): {res.stderr!r}")
        if pseudo:
            self.set_app_locale(languages.PSEUDO_ANDROID)
        elif self.app_locale_set:
            self.set_app_locale("")

    def set_app_locale(self, tag: str) -> None:
        """Put the app in `tag` while its own language setting is "follow the phone". The pseudo run needs this
        because en-XA is no app language; the run after it clears it again.

        app (default): the per-app locale of Android 13+ (`cmd locale set-app-locales`), which touches nothing
        else on the device. system: the device language itself, through `adb root` (an emulator image without
        Play Store), for an image where the per-app locale does not reach the app."""
        if self.args.pseudo_method == "system":
            self.set_system_locale(tag or "en-US")
            self.app_locale_set = bool(tag)
            return
        if self.adb.sdk() < 33:
            sys.exit("the en-XA run needs Android 13 or later (cmd locale set-app-locales), or --pseudo-method system")
        res = self.adb.run("shell", "cmd", "locale", "set-app-locales", self.package, "--locales", tag or "''")
        if res.returncode != 0:
            sys.exit(f"cmd locale set-app-locales failed: {res.stdout} {res.stderr}")
        self.app_locale_set = bool(tag)

    def set_system_locale(self, tag: str) -> None:
        self.adb.run("root", timeout=30)
        self.adb.run("wait-for-device", timeout=60)
        self.adb.shell("setprop", "persist.sys.locale", tag)
        # A soft restart of the framework applies the new device language; the device then boots again.
        self.adb.shell("stop")
        self.adb.shell("start")
        deadline = time.monotonic() + 180
        while time.monotonic() < deadline:
            if self.adb.shell("getprop", "sys.boot_completed").strip() == "1":
                break
            time.sleep(3)
        else:
            sys.exit("the device did not come back after the language change")
        time.sleep(5)
        self.prepare()

    def set_appearance(self, appearance: str) -> None:
        self.adb.shell("cmd", "uimode", "night", "yes" if appearance == "dark" else "no")

    def start(self, page: dict) -> None:
        self.adb.run("logcat", "-c")
        self.adb.shell("am", "start", "-S", "-W", "-n", f"{self.package}/{self.activity}", *registry.android_extras(page),
                       timeout=90)
        time.sleep(self.args.start_wait)

    def dump(self) -> str:
        last = ""
        for attempt in range(3):
            out = self.adb.run("exec-out", "uiautomator", "dump", "/dev/tty", timeout=40).stdout
            if "<hierarchy" in out:
                return out
            self.adb.shell("uiautomator", "dump", "/sdcard/noop-ui.xml", timeout=40)
            out = self.adb.run("exec-out", "cat", "/sdcard/noop-ui.xml").stdout
            if "<hierarchy" in out:
                return out
            last = out
            time.sleep(1 + attempt)
        return last

    def screenshot(self, path: Path) -> None:
        data = self.adb.run("exec-out", "screencap", "-p", text=False).stdout
        # A foldable has two displays and screencap prefixes a warning; the PNG of the first display follows it.
        data = data[data.find(b"\x89PNG"):] if b"\x89PNG" in data else data
        path.write_bytes(data)

    def swipe(self, x1: int, y1: int, x2: int, y2: int) -> None:
        # Slow, so the list moves by the drag and barely flings: the next viewport overlaps this one.
        self.adb.shell("input", "swipe", str(x1), str(y1), str(x2), str(y2), str(self.args.swipe_ms))
        time.sleep(self.args.settle)

    def crashed(self) -> bool:
        log = self.adb.run("logcat", "-d", "-s", "AndroidRuntime:E").stdout
        return "FATAL EXCEPTION" in log and self.package in log

    # --- one page --------------------------------------------------------------------------------------------

    def capture_page(self, page: dict, out_dir: Path, appearance: str, shots: bool) -> dict:
        record = {"appearance": appearance, "status": "ok", "error": None, "end": None, "viewports": []}
        self.start(page)
        previous, container = None, None
        cap = self.args.max_viewports if page.get("scrolls", True) else 1
        for index in range(1, cap + 1):
            raw = self.dump()
            try:
                nodes, screen = uidump.parse_dump(raw)
            except (uidump.DumpError, SyntaxError) as exc:  # ParseError is a SyntaxError; a broken dump is a finding
                record.update(status="error", error=f"viewport {index}: {exc}")
                if shots:
                    png = layout.viewport_png(appearance, index)
                    self.screenshot(out_dir / png)
                    record["viewports"].append({"index": index, "png": png, "texts": []})
                break
            texts = uidump.visible_texts(nodes, screen, self.package)
            if index == 1:
                container = uidump.scroll_container(nodes, screen, self.package)
            current = uidump.signature(texts, container)
            reason = uidump.stop_reason(previous, current, index, cap, container if page.get("scrolls", True) else None)
            if reason == "stable":
                # This viewport repeats the last one: the end was already captured.
                record["end"] = reason
                break
            viewport = {"index": index, "png": None, "texts": texts}
            if shots:
                viewport["png"] = layout.viewport_png(appearance, index)
                self.screenshot(out_dir / viewport["png"])
            record["viewports"].append(viewport)
            if reason:
                record["end"] = reason
                break
            previous = current
            self.swipe(*uidump.swipe_for(container))
        if self.crashed():
            record.update(status="crash", error="FATAL EXCEPTION in logcat")
        if not record["viewports"]:
            record["status"] = "error" if record["status"] == "ok" else record["status"]
        return record


def plan(args: argparse.Namespace, reg: dict) -> tuple[list[dict], dict[str, str]]:
    ids = args.pages.split() if args.pages else None
    chosen = registry.select(reg, "android", args.tier, ids)
    if args.no_dedupe:
        return chosen, {}
    return registry.dedupe_by_destination(chosen, "android", routes.android_items())


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--run", default=_dt.datetime.now().strftime("%Y%m%d-%H%M%S"), help="run name (folder)")
    ap.add_argument("--out", type=Path, default=layout.ARTIFACTS, help="artifacts root (default artifacts/screens)")
    ap.add_argument("--tier", choices=registry.TIERS + ("all",), default="core")
    ap.add_argument("--pages", default="", help="space-separated page ids (overrides --tier)")
    ap.add_argument("--langs", default="all", help="'all' or tags, e.g. 'en de ru'")
    ap.add_argument("--pseudo", action="store_true", help="add the en-XA pseudo-locale run")
    ap.add_argument("--pseudo-method", choices=("app", "system"), default="app",
                    help="how the en-XA run sets the language: per-app locale (API 33+) or device language (adb root)")
    ap.add_argument("--appearance", choices=("light", "dark", "both"), default="light")
    ap.add_argument("--shots", default=DEFAULT_SHOTS, help="languages that get screenshots: tags, 'all' or 'none'")
    ap.add_argument("--max-viewports", type=int, default=10)
    ap.add_argument("--start-wait", type=float, default=5.0, help="seconds after a cold start before the first dump")
    ap.add_argument("--settle", type=float, default=0.8, help="seconds after a swipe")
    ap.add_argument("--swipe-ms", type=int, default=700)
    ap.add_argument("--package", default="")
    ap.add_argument("--activity", default="")
    ap.add_argument("--serial", default=None)
    ap.add_argument("--adb", default="adb")
    ap.add_argument("--no-dedupe", action="store_true", help="capture pages that open the same Android page twice")
    ap.add_argument("--strict", action="store_true", help="exit 1 when any capture is not ok (crash, broken dump)")
    ap.add_argument("--list", action="store_true", help="print the plan and exit; needs no device")
    ap.add_argument("--registry", type=Path, default=registry.REGISTRY)
    ap.add_argument("-v", "--verbose", action="store_true")
    args = ap.parse_args(argv)

    reg = registry.load(args.registry)
    pages, same_as = plan(args, reg)
    langs = languages.resolve(args.langs, "android", args.pseudo)
    shot_langs = set(langs) if args.shots == "all" else set() if args.shots == "none" else set(args.shots.split())
    appearances = ["light", "dark"] if args.appearance == "both" else [args.appearance]
    if args.list:
        for p in pages:
            print(p["id"], " ".join(registry.android_extras(p)))
        for dropped, kept in same_as.items():
            print(f"{dropped} -> same page as {kept}")
        print(f"{len(pages)} pages x {len(langs)} languages ({' '.join(langs)}) x {len(appearances)} appearances")
        return 0

    run_dir = args.out / args.run
    cap = Capture(args, reg)
    cap.check_device()
    cap.prepare()
    # The pseudo-locale last: it is the one run that changes the per-app locale.
    ordered = sorted(langs, key=lambda l: l == languages.PSEUDO_ANDROID)
    failures = 0
    started = time.monotonic()
    for lang in ordered:
        cap.set_language(lang)
        records: dict[str, list[dict]] = {}
        for appearance in appearances:
            cap.set_appearance(appearance)
            for page in pages:
                out_dir = layout.page_dir(run_dir, "android", lang, page["id"])
                out_dir.mkdir(parents=True, exist_ok=True)
                t0 = time.monotonic()
                rec = cap.capture_page(page, out_dir, appearance, lang in shot_langs)
                records.setdefault(page["id"], []).append(rec)
                failures += rec["status"] != "ok"
                print(f"[{lang} {appearance}] {page['id']}: {rec['status']}, {len(rec['viewports'])} viewports, "
                      f"end {rec['end']}, {time.monotonic() - t0:.0f}s", flush=True)
        for page in pages:
            layout.write_page(run_dir, layout.page_record(page, "android", lang, records[page["id"]]))
        for dropped, kept in same_as.items():
            page = registry.by_id(reg)[dropped]
            layout.write_page(run_dir, layout.page_record(page, "android", lang, [], same_as=kept))
    if cap.app_locale_set:
        cap.set_app_locale("")
    layout.write_manifest(run_dir)
    print(f"{run_dir}: {len(pages)} pages x {len(ordered)} languages in {(time.monotonic() - started) / 60:.1f} min, "
          f"{failures} captures not ok")
    return 1 if failures and args.strict else 0


if __name__ == "__main__":
    sys.exit(main())
