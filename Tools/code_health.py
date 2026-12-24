#!/usr/bin/env python3
"""Measure the fork's code health the same way every time.

The code-health report (docs/fork/code-health/<date>.md) compares each run against the previous one.
That comparison is only worth something if both runs measured identically, so every number in the
report comes from this script rather than from an ad-hoc shell session. The judgement parts of the
report (what matters, what to do first) are written by hand; the tables are pasted in verbatim with
`--fill`.

What is measured, all against the committed tree of `--ref` (default `origin/main`), never the working
copy, so the same commit always yields the same numbers:

0. Areas. Every product file belongs to one: Core (the packages the Android library links, found by
   following `.package(path:)` from `Packages/NoopCoreJNI`, so both platforms run it), Apple (the Apple
   apps, widgets, watch and the Apple-only packages) or Android (Kotlin under `android/**/src/main`).
1. Largest product files (Swift and Kotlin) and largest types (every extension summed).
2. Hotspots: code lines x commits in the window (`git log <ref> --no-merges`).
3. SwiftUI fan-out: ObservableObject classes (@Published count, observing types) and @Observable
   classes (observed via @Environment / @Bindable / @State / plain stored property in a View).
4. Largest SwiftUI views (types whose inheritance clause names `View`) and largest @Composable
   functions.
5. Test gaps: files and types of at least 500 code lines whose type names no test file mentions.
6. Risk markers per file: `try!`, `as!`, `fatalError(` in Swift; `!!` and `TODO(` in Kotlin.
7. Doc drift: files and type names in backticks under docs/ that no longer exist in the code
   (CHANGELOG, release notes, these reports and decisions.md excluded: they are historical).
8. Android shell: Kotlin per package, Kotlin outside the UI, transport and service packages that
   never reaches the core (the fork's rule: logic lives in the core, never in Kotlin), and Kotlin files
   that no entry point reaches (followed from the manifest by name, see kotlin_reachability).
9. Dead code candidates: declarations whose name occurs nowhere else (see "Dead code" below), and the
    JNI pairing between Swift `@_cdecl` exports and Kotlin `external fun` declarations.

There is no upstream comparison any more (method version 3): ryanbr/noop is no longer developed and
this fork is where the code moves on, so merge friction with it measures nothing.

The window ends at the commit date of `--ref` (not at "now"), so re-running an old commit reproduces
its numbers.

Heuristics, stated once so nobody mistakes them for a compiler: Swift and Kotlin are scanned with small
lexers that blank comments and string literals (including interpolation, string templates, raw strings
and Kotlin character literals) and then match braces. Regex literals are not understood. A "code line"
is a line with at least one character outside a comment. Type identity is by name, so two same-named
nested types in different parents are kept apart only by their qualified parent path; Swift and Kotlin
types are kept apart. Test coverage is "the type name appears in a test file", which says a test exists,
not that it is any good. Symbolic links (the core's `Shared/` links to app files) are skipped, so a file
is counted once, under its real path.

Dead code: a declaration is a candidate when its name occurs only once, at the declaration. Occurrences
are counted on the source with comments removed but strings kept, per language: a Swift declaration
against every Swift, C and Objective-C file plus `project.yml` and property lists, a Kotlin one against
every Kotlin file plus the Android manifest and XML resources. Neither language can name the other's
declarations (the JNI symbols are paired separately), so a Kotlin twin is not kept alive by its Swift
namesake, while a name only a string or a manifest mentions is. A name that recurs
anywhere (an overload, a same-named method elsewhere) is not reported, which makes the list short of
the truth, never longer. Declarations written `private` or `fileprivate` (or inside a `private extension`)
are counted in their own file only, since nothing else can see them; a member that is only private
because its type is may still satisfy a protocol of this repository and is counted project-wide. Uses
in tests and in `Tools/` are told apart from uses in the shipped code. Framework entry points are never candidates:
`override`, `@objc`, `@_cdecl`, `@main`, `@IBAction`, `@Preview`, `operator`, `@Suppress("unused")`,
protocol requirements, names the frameworks call (`body`, `makeUIView`, ...), and every non-private
member of a type that conforms to a protocol declared outside this repository other than the passive
value protocols (`View`, `Codable`, `Hashable`, ...), since such a member may be a delegate or intent
witness that only the system calls. Stored properties of Codable or GRDB record types are skipped,
because their name lives in the stored data. Instance properties are only judged when private.

Changing any of these rules is a method change: bump METHOD_VERSION so the trend table marks the next
run as not comparable.

Usage:
    python3 Tools/code_health.py --json docs/fork/code-health/2026-12-08.json \
        --markdown <scratch>/appendix.md
    python3 Tools/code_health.py --json ... --fill docs/fork/code-health/2026-12-08.md

Standard library only. Needs git.
"""

from __future__ import annotations

import argparse
import bisect
import datetime as dt
import json
import posixpath
import re
import subprocess
import sys
from collections import Counter, defaultdict
from pathlib import Path, PurePosixPath

METHOD_VERSION = 3
WINDOW_DAYS = 60
BIG_LINES = 500
TOP_N = 25
DEAD_TOP_N = 40
TRIM_LINES = 100
SHELL_LOGIC_LINES = 100
APPENDIX_MARKER = "<!-- code-health:appendix -->"

AREAS = ("Core", "Apple", "Android")
CORE_ROOT_PACKAGE = "NoopCoreJNI"

# Top-level directories that are never product code. Test directories are recognised by name instead
# (see is_test_path) so a new test target does not need listing here.
NON_PRODUCT_ROOTS = {"Tools", "Vendor", "docs", "marketing", "Config", ".github", ".githooks"}
BUILD_PARTS = {"build", ".build", "DerivedData", "Vendor"}

# Kotlin packages under com.noop that AGENT_RULES.md allows to stay Kotlin ("Kotlin keeps Bluetooth
# transport, Android services, UI and presentation helpers only"), plus the bridge itself (`core`).
# Kotlin anywhere else that never touches the core is listed in section 9 for a human to judge.
SHELL_PACKAGES = {"ui", "widget", "notif", "ble", "testcentre", "alarm", "location", "push", "update",
                  "core", "(Wurzel)"}

DECISION_SIGNALS = ["reverted", "retired", "rejected", "deferred", "superseded", "supersedes",
                    "dropped", "replaced", "withdrawn", "revisit", "no longer", "instead of"]

TYPE_KINDS = ("class", "struct", "enum", "actor", "extension", "protocol")
NOT_A_NAME = {"func", "var", "let", "subscript", "init", "deinit", "override", "final", "static",
              "private", "fileprivate", "internal", "public", "open", "case", "where", "fun", "val"}


# ---------------------------------------------------------------------------------------------- git

def git(*args: str, cwd: Path) -> str:
    return subprocess.run(["git", *args], cwd=cwd, check=True, capture_output=True,
                          text=True, errors="replace").stdout


def ref_exists(ref: str, cwd: Path) -> bool:
    return subprocess.run(["git", "rev-parse", "--verify", "--quiet", ref + "^{commit}"], cwd=cwd,
                          capture_output=True).returncode == 0


def list_tree(ref: str, cwd: Path) -> tuple[list[str], set[str]]:
    """(every path, the paths that are symbolic links) of a commit."""
    raw = subprocess.run(["git", "ls-tree", "-r", "-z", ref], cwd=cwd, check=True,
                         capture_output=True).stdout.decode("utf-8", errors="replace")
    paths, links = [], set()
    for entry in raw.split("\x00"):
        if not entry:
            continue
        meta, path = entry.split("\t", 1)
        paths.append(path)
        if meta.startswith("120000"):
            links.add(path)
    return paths, links


def read_blobs(ref: str, paths: list[str], cwd: Path) -> dict[str, str]:
    """Read many files from a commit in one `git cat-file --batch` round trip."""
    if not paths:
        return {}
    request = "".join(f"{ref}:{p}\n" for p in paths).encode()
    raw = subprocess.run(["git", "cat-file", "--batch"], cwd=cwd, input=request, check=True,
                         capture_output=True).stdout
    out: dict[str, str] = {}
    pos = 0
    for path in paths:
        nl = raw.index(b"\n", pos)
        header = raw[pos:nl].decode()
        pos = nl + 1
        if header.endswith("missing"):
            continue
        size = int(header.rsplit(" ", 1)[1])
        out[path] = raw[pos:pos + size].decode("utf-8", errors="replace")
        pos += size + 1
    return out


def parse_name_only_log(text: str) -> Counter:
    """Count commits per path from `git log --format=%x00 --name-only` output."""
    counts: Counter = Counter()
    for chunk in text.split("\x00"):
        for path in {line.strip() for line in chunk.splitlines() if line.strip()}:
            counts[path] += 1
    return counts


# ------------------------------------------------------------------------------------- path classes

def is_test_path(path: str) -> bool:
    parts = PurePosixPath(path).parts
    if path.startswith("android/"):
        return "test" in parts or "androidTest" in parts
    return any(part == "Tests" or part.endswith("Tests") for part in parts[:-1])


def is_product_swift(path: str) -> bool:
    if not path.endswith(".swift") or is_test_path(path):
        return False
    parts = PurePosixPath(path).parts
    if len(parts) < 2 or parts[0] in NON_PRODUCT_ROOTS or any(p in BUILD_PARTS for p in parts):
        return False
    if parts[0] == "android":
        return False
    if parts[0] == "Packages":
        return len(parts) > 3 and parts[2] == "Sources"
    return True


def is_product_kotlin(path: str) -> bool:
    """Kotlin the shipped app compiles: android/<module>/src/main/**.kt (not debug-only sources)."""
    parts = PurePosixPath(path).parts
    return (path.endswith(".kt") and parts[0] == "android" and "main" in parts and "src" in parts
            and not any(p in BUILD_PARTS for p in parts))


def is_test_kotlin(path: str) -> bool:
    return path.endswith(".kt") and path.startswith("android/") and is_test_path(path)


PACKAGE_DEP_RE = re.compile(r'\.package\(\s*path:\s*"\.\./([^"/]+)"')


def core_packages(manifests: dict[str, str], root: str = CORE_ROOT_PACKAGE) -> set[str]:
    """The packages the Android library links: `root` and everything it reaches by `.package(path:)`.
    `manifests` maps `Packages/<name>/Package.swift` to its text. Comments do not count."""
    seen: set[str] = set()
    todo = [root]
    while todo:
        name = todo.pop()
        text = manifests.get(f"Packages/{name}/Package.swift")
        if name in seen or text is None:
            continue
        seen.add(name)
        todo += PACKAGE_DEP_RE.findall(scan_swift_full(text)[1])
    return seen


def area_of(path: str, core: set[str]) -> str:
    if path.startswith("android/"):
        return "Android"
    parts = PurePosixPath(path).parts
    if parts[0] == "Packages" and len(parts) > 1 and parts[1] in core:
        return "Core"
    return "Apple"


def android_package(path: str) -> str:
    """`android/app/src/main/java/com/noop/ui/forge/X.kt` -> `ui`."""
    parts = PurePosixPath(path).parts[:-1]
    for root in ("java", "kotlin"):
        if root in parts:
            pkg = list(parts[parts.index(root) + 1:])
            if pkg[:2] == ["com", "noop"]:
                pkg = pkg[2:]
            return pkg[0] if pkg else "(Wurzel)"
    return "(Wurzel)"


# --------------------------------------------------------------------------------------- lexers

STRING_OPEN_RE = re.compile(r'(#*)("""|")')


def comment_end(src: str, i: int) -> int | None:
    """Where a `//` line comment or a (nested) `/* */` block comment starting at `i` ends, or None when
    none starts there. Swift and Kotlin share both forms. A line comment ends before its newline."""
    if src.startswith("//", i):
        j = src.find("\n", i)
        return len(src) if j < 0 else j
    if not src.startswith("/*", i):
        return None
    depth, j = 0, i
    while j < len(src):
        if src.startswith("/*", j):
            depth += 1
            j += 2
        elif src.startswith("*/", j):
            depth -= 1
            j += 2
            if depth == 0:
                break
        else:
            j += 1
    return j


def scan_swift(src: str) -> tuple[str, set[int]]:
    """Blank comments and string literals; return (masked source, 1-based code line numbers)."""
    masked, _, lines = scan_swift_full(src)
    return masked, lines


def scan_swift_full(src: str) -> tuple[str, str, set[int]]:
    """Return (masked, refs, code lines). `masked` has comments, string literals and interpolations
    blanked; `refs` only comments. Both keep every newline and every character position, so offsets and
    line numbers computed on them are valid for the original file. String contents count as code (a
    multi-line literal is part of an expression), comments do not."""
    out = list(src)
    ref = list(src)
    code_lines: set[int] = set()
    n = len(src)
    i = 0
    line = 1
    # Stack of contexts. ("code", paren_depth) is ordinary code; the bottom one never closes. A string
    # context is ("str", hashes, multiline). Interpolation pushes a fresh code context whose paren depth
    # tells us which ")" ends it.
    stack: list[tuple] = [("code", 0)]

    def blank(a: int, b: int, comment: bool = False) -> None:
        for k in range(a, b):
            if out[k] != "\n":
                out[k] = " "
                if comment:
                    ref[k] = " "

    while i < n:
        ch = src[i]
        top = stack[-1]
        if ch == "\n":
            if top[0] == "str" and not top[2]:  # unterminated single-line literal: drop it
                stack.pop()
            line += 1
            i += 1
            continue
        if top[0] == "code":
            interpolated = len(stack) > 1
            end = comment_end(src, i)
            if end is not None:
                line += src.count("\n", i, end)
                blank(i, end, comment=True)
                i = end
                continue
            m = STRING_OPEN_RE.match(src, i)
            if m:
                hashes = len(m.group(1))
                multiline = m.group(2) == '"""'
                code_lines.add(line)
                blank(i, m.end())
                stack.append(("str", hashes, multiline))
                i = m.end()
                continue
            if not ch.isspace():
                code_lines.add(line)
            if interpolated:
                if ch == "(":
                    stack[-1] = ("code", top[1] + 1)
                elif ch == ")":
                    if top[1] == 0:
                        stack.pop()
                        out[i] = " "
                        i += 1
                        continue
                    stack[-1] = ("code", top[1] - 1)
                out[i] = " "
            i += 1
            continue
        # inside a string literal
        _, hashes, multiline = top
        if not ch.isspace():
            code_lines.add(line)
        escape = "\\" + "#" * hashes
        if src.startswith(escape, i):
            k = i + len(escape)
            if k < n and src[k] == "(":
                blank(i, k + 1)
                stack.append(("code", 0))
                i = k + 1
                continue
            blank(i, min(k + 1, n))
            i = k + 1 if k < n and src[k] != "\n" else k
            continue
        closer = ('"""' if multiline else '"') + "#" * hashes
        if src.startswith(closer, i):
            blank(i, i + len(closer))
            stack.pop()
            i += len(closer)
            continue
        out[i] = " "
        i += 1
    return "".join(out), "".join(ref), code_lines


def scan_kotlin(src: str) -> tuple[str, str, set[int]]:
    """The Kotlin counterpart of scan_swift_full: (masked, refs, code lines). Knows nested block
    comments, "..." and raw \"\"\"...\"\"\" strings with `${...}` templates, character literals and
    backtick identifiers (test names like `it's fine` must not open a character literal)."""
    out = list(src)
    ref = list(src)
    code_lines: set[int] = set()
    n = len(src)
    i = 0
    line = 1
    # ("code", brace_depth) or ("str", raw). A template pushes a code context closed by its own "}".
    stack: list[tuple] = [("code", 0)]

    def blank(a: int, b: int, comment: bool = False) -> None:
        for k in range(a, min(b, n)):
            if out[k] != "\n":
                out[k] = " "
                if comment:
                    ref[k] = " "

    while i < n:
        ch = src[i]
        top = stack[-1]
        if ch == "\n":
            if top[0] == "str" and not top[1]:
                stack.pop()
            line += 1
            i += 1
            continue
        if top[0] == "code":
            templated = len(stack) > 1
            end = comment_end(src, i)
            if end is not None:
                line += src.count("\n", i, end)
                blank(i, end, comment=True)
                i = end
                continue
            if src.startswith('"""', i):
                code_lines.add(line)
                blank(i, i + 3)
                stack.append(("str", True))
                i += 3
                continue
            if ch == '"':
                code_lines.add(line)
                blank(i, i + 1)
                stack.append(("str", False))
                i += 1
                continue
            if ch == "'":
                j = i + 1
                if j < n and src[j] == "\\":
                    j += 2
                    while j < n and src[j] not in "'\n":
                        j += 1
                else:
                    j += 1
                if j < n and src[j] == "'":
                    code_lines.add(line)
                    blank(i, j + 1)
                    i = j + 1
                    continue
            if ch == "`":
                j = src.find("`", i + 1)
                eol = src.find("\n", i + 1)
                if j != -1 and (eol == -1 or j < eol):
                    code_lines.add(line)
                    i = j + 1
                    continue
            if not ch.isspace():
                code_lines.add(line)
            if templated:
                if ch == "{":
                    stack[-1] = ("code", top[1] + 1)
                elif ch == "}":
                    if top[1] == 0:
                        stack.pop()
                        out[i] = " "
                        i += 1
                        continue
                    stack[-1] = ("code", top[1] - 1)
                out[i] = " "
            i += 1
            continue
        # inside a string literal
        raw = top[1]
        if not ch.isspace():
            code_lines.add(line)
        if not raw and ch == "\\":
            step = 2 if i + 1 < n and src[i + 1] != "\n" else 1
            blank(i, i + step)
            i += step
            continue
        if src.startswith("${", i):
            blank(i, i + 2)
            stack.append(("code", 0))
            i += 2
            continue
        if raw and src.startswith('"""', i):
            while src.startswith('""""', i):  # quotes just before the closing delimiter are content
                blank(i, i + 1)
                i += 1
            blank(i, i + 3)
            stack.pop()
            i += 3
            continue
        if not raw and ch == '"':
            blank(i, i + 1)
            stack.pop()
            i += 1
            continue
        out[i] = " "
        i += 1
    return "".join(out), "".join(ref), code_lines


# ------------------------------------------------------------------------------- type declarations

DECL_RE = re.compile(r"\b(class|struct|enum|actor|extension|protocol)\s+([A-Za-z_][\w.]*)")
OBSERVABLE_RE = re.compile(
    r"@Observable\b(?:\s*@\w+(?:\([^)]*\))?|\s+(?:final|public|internal|private|fileprivate|open|"
    r"nonisolated|package))*\s+class\s+([A-Za-z_]\w*)")
KT_DECL_RE = re.compile(r"(?<!::)\b(class|interface|object)\s+([A-Za-z_]\w*)")
KT_COMPANION_RE = re.compile(r"\bcompanion\s+object\b(?:\s+([A-Za-z_]\w*))?")


def line_of(offsets: list[int], pos: int) -> int:
    return bisect.bisect_right(offsets, pos)  # 1-based


def line_offsets(text: str) -> list[int]:
    offs = [0]
    for m in re.finditer("\n", text):
        offs.append(m.end())
    return offs


def match_brace(masked: str, open_pos: int) -> int:
    depth, k = 0, open_pos
    while k < len(masked):
        if masked[k] == "{":
            depth += 1
        elif masked[k] == "}":
            depth -= 1
            if depth == 0:
                return k
        k += 1
    return len(masked) - 1


def qualify(raw: list[dict]) -> list[dict]:
    raw.sort(key=lambda d: d["start"])
    for d in raw:
        parents = [p for p in raw if p is not d and p["open"] < d["start"] and d["end"] <= p["end"]
                   and p["kind"] not in ("protocol", "interface")]
        d["parent"] = max(parents, key=lambda p: p["open"], default=None)
    for d in raw:
        chain, p = [d["name"]], d["parent"]
        while p is not None:
            chain.append(p["name"])
            p = p["parent"]
        d["qualified"] = ".".join(reversed(chain))
    return raw


def find_decls(masked: str) -> list[dict]:
    """Every Swift type-like declaration with its brace span, nested ones qualified by their parent."""
    raw = []
    for m in DECL_RE.finditer(masked):
        kind, name = m.group(1), m.group(2)
        if name in NOT_A_NAME:
            continue
        line_start = masked.rfind("\n", 0, m.start()) + 1
        if re.search(r"\bimport\b", masked[line_start:m.start()]):
            continue
        j = m.end()
        open_pos = None
        while j < len(masked):
            c = masked[j]
            if c == "{":
                open_pos = j
                break
            if c in "};=":
                break
            j += 1
        if open_pos is None:
            continue
        raw.append({"kind": kind, "name": name, "start": m.start(), "name_pos": m.start(2),
                    "open": open_pos, "end": match_brace(masked, open_pos),
                    "inherits": inheritance(masked[m.end():open_pos])})
    return qualify(raw)


def header_body_open(masked: str, j: int) -> int | None:
    """The `{` that opens the body of a declaration whose header continues at `j`, or None when the
    header ends without one (`data class X(val a: Int)`, `fun f() = 1`, `let x = 1`). A header may span
    lines while a parenthesis is open, while a line ends in `:`, `,` or `(`, or while the next line
    starts with `:`, `,`, `{`, `.`, `->` or `where`."""
    n = len(masked)
    depth = 0
    last = ""
    while j < n:
        c = masked[j]
        if c in "([":
            depth += 1
        elif c in ")]":
            depth = max(0, depth - 1)
        elif depth == 0:
            if c == "{":
                return j
            if c in "};=":
                return None
            if c == "\n":
                k = j + 1
                while k < n and masked[k] in " \t\r\n":
                    k += 1
                nxt = masked[k:k + 6]
                if not (last in (":", ",", "(") or nxt[:1] in (":", ",", "{", ".")
                        or nxt.startswith(("->", "where", "throws", "async", "rethrows"))):
                    return None
                j = k
                continue
        if not c.isspace():
            last = c
        j += 1
    return None


def find_kotlin_decls(masked: str) -> list[dict]:
    """Kotlin classes, interfaces and objects (named companions included) with their body span. A
    class without a body has no span and is left out, as Swift types without braces are."""
    raw = []
    hits = [(m.start(), m.group(1), m.group(2), m.start(2), m.end()) for m in KT_DECL_RE.finditer(masked)]
    hits += [(m.start(), "object", m.group(1) or "Companion", m.start(), m.end())
             for m in KT_COMPANION_RE.finditer(masked)]
    seen_starts = set()
    for start, kind, name, name_pos, end in sorted(hits):
        if name in NOT_A_NAME:
            continue
        if kind == "object" and re.search(r"\bcompanion\s+$", masked[max(0, start - 20):start]):
            continue  # `companion object Foo`: the companion hit already has it
        line_start = masked.rfind("\n", 0, start) + 1
        if re.search(r"\bimport\b", masked[line_start:start]) or start in seen_starts:
            continue
        seen_starts.add(start)
        open_pos = header_body_open(masked, end)
        if open_pos is None:
            continue
        raw.append({"kind": kind, "name": name, "start": start, "name_pos": name_pos, "open": open_pos,
                    "end": match_brace(masked, open_pos), "inherits": []})
    return qualify(raw)


def inheritance(clause: str) -> list[str]:
    """`<T: P>: A, B where T: Q` -> ["A", "B"]."""
    clause = clause.strip()
    if clause.startswith("<"):
        depth = 0
        for idx, c in enumerate(clause):
            depth += (c == "<") - (c == ">")
            if depth == 0:
                clause = clause[idx + 1:].strip()
                break
    if not clause.startswith(":"):
        return []
    clause = re.split(r"\bwhere\b", clause[1:], maxsplit=1)[0]
    return [t.strip() for t in re.split(r"[,&]", clause) if t.strip()]


def inherits_name(decl: dict, name: str) -> bool:
    return any(re.fullmatch(rf"(?:\w+\.)?{name}", t.split("<")[0].strip()) for t in decl["inherits"])


def protocol_name(entry: str) -> str:
    """`@unchecked Sendable` -> `Sendable`, `SwiftUI.View` -> `View`, `Foo<Bar>` -> `Foo`."""
    entry = re.sub(r"@\w+\s*", "", entry).replace("any ", "").split("<")[0].strip()
    return entry.rsplit(".", 1)[-1]


# --------------------------------------------------------------------------------------- analysis

class SourceFile:
    lang = ""

    def span_lines(self, a: int, b: int) -> tuple[int, int]:
        la, lb = line_of(self.offsets, a), line_of(self.offsets, b)
        return sum(1 for ln in range(la, lb + 1) if ln in self.code_line_set), lb - la + 1

    def enclosing(self, pos: int) -> dict | None:
        best = None
        for d in self.decls:
            if d["open"] < pos <= d["end"] and (best is None or d["open"] > best["open"]):
                best = d
        return best


class SwiftFile(SourceFile):
    lang = "swift"

    def __init__(self, path: str, src: str):
        self.path = path
        self.masked, self.refs, self.code_line_set = scan_swift_full(src)
        self.offsets = line_offsets(self.masked)
        self.physical = src.count("\n") + (0 if src.endswith("\n") or not src else 1)
        self.code = len(self.code_line_set)
        self.decls = find_decls(self.masked)


class KotlinFile(SourceFile):
    lang = "kotlin"

    def __init__(self, path: str, src: str):
        self.path = path
        self.masked, self.refs, self.code_line_set = scan_kotlin(src)
        self.offsets = line_offsets(self.masked)
        self.physical = src.count("\n") + (0 if src.endswith("\n") or not src else 1)
        self.code = len(self.code_line_set)
        self.decls = find_kotlin_decls(self.masked)


def analyse_types(files: list[SourceFile]) -> dict[str, dict]:
    types: dict[str, dict] = {}
    for f in files:
        for d in f.decls:
            code, phys = f.span_lines(d["start"], d["end"])
            t = types.setdefault(d["qualified"], {"name": d["qualified"], "kind": None, "code": 0,
                                                  "physical": 0, "blocks": 0, "files": set(),
                                                  "main_file": None, "is_view": False,
                                                  "observable_object": False, "lang": f.lang})
            t["code"] += code
            t["physical"] += phys
            t["blocks"] += 1
            t["files"].add(f.path)
            if d["kind"] != "extension":
                t["kind"] = d["kind"]
                t["main_file"] = f.path
            if inherits_name(d, "View"):
                t["is_view"] = True
            if inherits_name(d, "ObservableObject"):
                t["observable_object"] = True
    for t in types.values():
        t["kind"] = t["kind"] or "extension-only"
        t["main_file"] = t["main_file"] or sorted(t["files"])[0]
        t["files"] = sorted(t["files"])
    return types


def word_set(texts) -> set[str]:
    words: set[str] = set()
    for t in texts:
        words.update(re.findall(r"[A-Za-z_]\w*", t))
    return words


OBSERVER_RE = re.compile(
    r"@(ObservedObject|StateObject|EnvironmentObject)\b[^\n;]*?\bvar\s+\w+\s*"
    r"(?::\s*([\w.]+)|=\s*([\w.]+)\s*\()")
ENV_TYPE_RE = re.compile(r"@Environment\(\s*([\w.]+)\.self\s*\)")
BINDABLE_RE = re.compile(r"@Bindable\b[^\n;]*?\bvar\s+\w+\s*:\s*([\w.]+)")
STATE_RE = re.compile(r"@State\b[^\n;]*?\bvar\s+\w+\s*(?::\s*([\w.]+)\??|=\s*([\w.]+)\s*\()")
PLAIN_PROP_RE = re.compile(r"(?<![@\w])(?:let|var)\s+\w+\s*:\s*([\w.]+)\??\s*(?=[\n=;{]|$)")


def analyse_fanout(files: list[SwiftFile], types: dict[str, dict]) -> tuple[list, list]:
    simple = lambda q: q.rsplit(".", 1)[-1]
    oo = {simple(n): t for n, t in types.items() if t["observable_object"] and t["kind"] == "class"}
    observable: dict[str, dict] = {}
    for f in files:
        for m in OBSERVABLE_RE.finditer(f.masked):
            observable[m.group(1)] = {"name": m.group(1), "file": f.path}

    published = Counter()
    observable_vars = Counter()
    for f in files:
        for d in f.decls:
            name = d["name"]
            body = f.masked[d["open"] + 1:d["end"]]
            if name in oo and d["kind"] in ("class", "extension"):
                published[name] += len(re.findall(r"@Published\b", body))
            if name in observable and d["kind"] == "class":
                observable_vars[name] += stored_vars(body)

    oo_obs: dict[str, dict] = defaultdict(lambda: {"observers": set(), "sites": 0})
    ob_obs: dict[str, dict] = defaultdict(lambda: {"env": 0, "bindable": 0, "state": 0, "property": 0,
                                                   "observers": set()})
    for f in files:
        for m in OBSERVER_RE.finditer(f.masked):
            target = simple(m.group(2) or m.group(3))
            if target in oo:
                enc = f.enclosing(m.start())
                oo_obs[target]["observers"].add(enc["qualified"] if enc else f.path)
                oo_obs[target]["sites"] += 1
        for regex, key in ((ENV_TYPE_RE, "env"), (BINDABLE_RE, "bindable"), (STATE_RE, "state")):
            for m in regex.finditer(f.masked):
                target = simple(next(g for g in m.groups() if g))
                if target in observable:
                    enc = f.enclosing(m.start())
                    ob_obs[target][key] += 1
                    ob_obs[target]["observers"].add(enc["qualified"] if enc else f.path)
        for d in f.decls:
            if not types.get(d["qualified"], {}).get("is_view"):
                continue
            body = f.masked[d["open"] + 1:d["end"]]
            for m in PLAIN_PROP_RE.finditer(body):
                target = simple(m.group(1))
                prefix = body[max(0, m.start() - 40):m.start()]
                if target in observable and not re.search(r"@(Bindable|State|Environment)\b[^\n]*$", prefix):
                    ob_obs[target]["property"] += 1
                    ob_obs[target]["observers"].add(d["qualified"])

    oo_rows = []
    for name, t in oo.items():
        oo_rows.append({"name": name, "file": t["main_file"], "published": published[name],
                        "observers": len(oo_obs[name]["observers"]), "sites": oo_obs[name]["sites"],
                        "code": t["code"]})
    oo_rows.sort(key=lambda r: (-r["observers"] * max(r["published"], 1), -r["published"], r["name"]))
    ob_rows = []
    for name, info in observable.items():
        o = ob_obs[name]
        ob_rows.append({"name": name, "file": info["file"], "vars_estimate": observable_vars[name],
                        "observers": len(o["observers"]), "env": o["env"], "bindable": o["bindable"],
                        "state": o["state"], "property": o["property"]})
    ob_rows.sort(key=lambda r: (-r["observers"], r["name"]))
    return oo_rows, ob_rows


def stored_vars(body: str) -> int:
    """Top-level `var`s of a class body that are stored (no accessor block) and not ignored by
    Observation. Nested bodies collapse to a marker first, so a `var` inside a method is not counted
    and a computed `var x: T { ... }` is recognised by the marker on its line."""
    flat = body
    while True:
        nxt = re.sub(r"\{[^{}]*\}", "§", flat)
        if nxt == flat:
            break
        flat = nxt
    return sum(1 for ln in flat.splitlines()
               if re.search(r"(?<![\w.])var\s+\w+", ln) and "§" not in ln
               and "@ObservationIgnored" not in ln)


KT_FUN_RE = re.compile(r"\bfun\s+(?:<[^{}()=]*?>\s*)?([^(={}\n]*?)\s*\(")


def kotlin_functions(f: KotlinFile) -> list[dict]:
    """Every Kotlin `fun` with its name; `open`/`end` only for a brace body."""
    funs = []
    for m in KT_FUN_RE.finditer(f.masked):
        names = re.findall(r"[A-Za-z_]\w*", m.group(1))
        if not names:
            continue
        open_pos = header_body_open(f.masked, m.end() - 1)
        funs.append({"name": names[-1], "start": m.start(), "name_pos": m.start(1) + m.group(1).rfind(names[-1]),
                     "open": open_pos, "end": match_brace(f.masked, open_pos) if open_pos is not None else None})
    return funs


def analyse_composables(files: list[KotlinFile]) -> list[dict]:
    rows = []
    for f in files:
        for fn in kotlin_functions(f):
            if fn["open"] is None or "@Composable" not in decl_prefix(f.masked, fn["start"]):
                continue
            code, phys = f.span_lines(fn["start"], fn["end"])
            rows.append({"name": fn["name"], "file": f.path, "code": code, "physical": phys})
    rows.sort(key=lambda r: (-r["code"], r["name"], r["file"]))
    return rows


RISK_PATTERNS = {
    "swift": {"try!": re.compile(r"\btry!"), "as!": re.compile(r"\bas!"),
              "fatalError": re.compile(r"\bfatalError\s*\(")},
    "kotlin": {"!!": re.compile(r"!!(?!=)"), "TODO()": re.compile(r"\bTODO\s*\(")},
}
RISK_KEYS = ["try!", "as!", "fatalError", "!!", "TODO()"]


def analyse_risk(files: list[SourceFile]) -> list[dict]:
    rows = []
    for f in files:
        counts = {k: 0 for k in RISK_KEYS}
        for k, p in RISK_PATTERNS[f.lang].items():
            counts[k] = len(p.findall(f.masked))
        if sum(counts.values()):
            rows.append({"file": f.path, **counts, "total": sum(counts.values())})
    rows.sort(key=lambda r: (-r["total"], r["file"]))
    return rows


# ------------------------------------------------------------------------------------- android shell

def analyse_android_shell(files: list[KotlinFile]) -> dict:
    """Kotlin per package, and the Kotlin outside SHELL_PACKAGES that never reaches the core."""
    per_pkg: dict[str, dict] = {}
    suspects = []
    for f in files:
        pkg = android_package(f.path)
        uses_core = bool(re.search(r"\bcom\.noop\.core\b", f.masked)) or pkg == "core"
        row = per_pkg.setdefault(pkg, {"package": pkg, "files": 0, "code": 0, "core_files": 0,
                                       "shell": pkg in SHELL_PACKAGES})
        row["files"] += 1
        row["code"] += f.code
        row["core_files"] += uses_core
        if pkg not in SHELL_PACKAGES and not uses_core and f.code >= SHELL_LOGIC_LINES:
            suspects.append({"path": f.path, "package": pkg, "code": f.code})
    suspects.sort(key=lambda r: (-r["code"], r["path"]))
    packages = sorted(per_pkg.values(), key=lambda r: (-r["code"], r["package"]))
    return {"packages": packages, "logic_without_core": suspects}


# ------------------------------------------------------------------------------------------ dead code

# Names the frameworks or the language call without the code ever naming them.
FRAMEWORK_NAMES = {
    "body", "main", "previews", "makeBody", "encode", "hash", "description", "debugDescription", "id",
    "errorDescription", "failureReason", "recoverySuggestion", "helpAnchor", "callAsFunction",
    "buildBlock", "buildExpression", "buildOptional", "buildEither", "buildArray", "buildFinalResult",
    "buildLimitedAvailability", "buildPartialBlock", "makeIterator", "sizeThatFits", "placeSubviews",
    "makeCoordinator", "makeUIView", "updateUIView", "makeNSView", "updateNSView", "dismantleUIView",
    "makeUIViewController", "updateUIViewController", "makeNSViewController", "updateNSViewController",
    "path", "animatableData", "reduce", "defaultValue", "CodingKeys", "allCases", "rawValue",
    "unownedExecutor", "transferRepresentation", "typeDisplayRepresentation", "caseDisplayRepresentations",
    "displayRepresentation", "perform", "title", "parameterSummary", "appShortcuts", "entities",
    "suggestedEntities", "defaultQuery", "placeholder", "getSnapshot", "getTimeline", "snapshot", "timeline",
    "recommendations", "invoke", "getValue", "setValue", "provideDelegate", "equals", "hashCode", "toString",
    "values", "valueOf", "entries", "onCreate", "doWork",
}
# Protocols a type adopts for value semantics; adopting one does not make the type's other members
# framework callbacks, so they are still judged.
PASSIVE_PROTOCOLS = {
    "View", "Identifiable", "Hashable", "Equatable", "Codable", "Decodable", "Encodable", "Sendable",
    "Comparable", "CaseIterable", "Error", "LocalizedError", "CustomStringConvertible",
    "CustomDebugStringConvertible", "ObservableObject", "RawRepresentable", "AnyObject", "Actor",
    "String", "Int", "Int8", "Int16", "Int32", "Int64", "UInt", "UInt8", "UInt16", "UInt32", "UInt64",
    "Double", "Float", "Character", "Bool", "Strideable", "ExpressibleByStringLiteral",
    "ExpressibleByIntegerLiteral", "ExpressibleByArrayLiteral", "ExpressibleByDictionaryLiteral",
    "OptionSet", "SetAlgebra", "Sequence", "Collection", "BidirectionalCollection",
    "RandomAccessCollection", "Hasher", "ShapeStyle",
}
STORED_DATA_RE = re.compile(r"Codable|Decodable|Encodable|Record$")
ENTRY_ATTRS_SWIFT = {"override", "@objc", "@objcMembers", "@IBAction", "@IBOutlet", "@IBInspectable",
                     "@NSManaged", "@_cdecl", "@_silgen_name", "@main", "@UIApplicationMain",
                     "@NSApplicationMain", "dynamic", "@_dynamicReplacement", "@Test"}
ENTRY_ATTRS_KOTLIN = {"override", "operator", "@Preview", "@JvmName", "@JvmField", "@Keep",
                      "@JavascriptInterface", "@Test", "actual", "expect", "@BindingAdapter"}
# SwiftUI property wrappers whose mere presence subscribes a view to changes. Unused, such a property
# can still be a deliberate refresh trigger, so the report marks it for a closer look.
PROPERTY_WRAPPERS = {"@AppStorage", "@SceneStorage", "@EnvironmentObject", "@ObservedObject", "@StateObject",
                     "@Environment", "@State", "@Binding", "@Bindable", "@FocusState", "@Query"}
SWIFT_FUNC_RE = re.compile(r"\bfunc\s+([A-Za-z_]\w*)")
SWIFT_PROP_RE = re.compile(r"\b(?:let|var)\s+([A-Za-z_]\w*)")
SWIFT_ALIAS_RE = re.compile(r"\btypealias\s+([A-Za-z_]\w*)")
KT_PROP_RE = re.compile(r"\b(?:val|var)\s+((?:[A-Za-z_][\w<>?, ]*\.)?[A-Za-z_]\w*)")
WORD_RE = re.compile(r"[A-Za-z_]\w*")
JNI_EXPORT_RE = re.compile(r'@_cdecl\(\s*"Java_([A-Za-z0-9_]+)"\s*\)')
KT_EXTERNAL_RE = re.compile(r"\bexternal\s+fun\s+([A-Za-z_]\w*)")


def decl_prefix(text: str, pos: int) -> str:
    """The modifiers and attributes in front of a declaration: its own line up to `pos` plus the
    attribute-only lines right above it."""
    line_start = text.rfind("\n", 0, pos) + 1
    prefix = text[line_start:pos]
    while line_start > 0:
        prev_start = text.rfind("\n", 0, line_start - 1) + 1
        prev = text[prev_start:line_start - 1].strip()
        if not prev.startswith("@") and not re.fullmatch(r"(?:@\w+(?:\([^()]*\))?\s*)+", prev):
            break
        prefix = text[prev_start:line_start] + prefix
        line_start = prev_start
    return prefix


def modifiers(prefix: str) -> set[str]:
    return set(re.findall(r"@?\w+", re.sub(r"\([^()]*\)", " ", prefix)))


def scope_index(masked: str, positions: list[int]) -> dict[int, tuple[int | None, bool]]:
    """For each position: (the innermost open `{`, or None at file level; whether a `(` or `[` opened
    after that brace is still open). One pass over the file."""
    want = sorted(set(positions))
    result: dict[int, tuple[int | None, bool]] = {}
    stack: list[tuple[str, int]] = []
    w = 0
    for i, c in enumerate(masked):
        while w < len(want) and want[w] == i:
            brace = next((p for k, p in reversed(stack) if k == "{"), None)
            in_paren = bool(stack) and stack[-1][0] in "(["
            result[i] = (brace, in_paren)
            w += 1
        if c in "{([":
            stack.append((c, i))
        elif c in "})]" and stack:
            opener = {"}": "{", ")": "(", "]": "["}[c]
            while stack and stack[-1][0] != opener:
                stack.pop()
            if stack:
                stack.pop()
    for p in want[w:]:
        result[p] = (None, False)
    return result


def file_words(text: str) -> Counter:
    return Counter(WORD_RE.findall(text))


def declarations(f: SourceFile, own_types: set[str]) -> list[dict]:
    """The declarations of one product file that dead-code analysis may judge, each with why it is
    eligible ("private" or "global") or left out."""
    text = f.refs  # strings kept so an annotation argument such as @Suppress("unused") is visible
    by_open = {d["open"]: d for d in f.decls}
    private_type: dict[int, bool] = {}
    for d in f.decls:
        mods = modifiers(decl_prefix(text, d["start"]))
        private_type[d["open"]] = bool(mods & {"private", "fileprivate"})

    def enclosing_chain(d: dict | None):
        while d is not None:
            yield d
            d = d["parent"]

    conformances: dict[str, set[str]] = defaultdict(set)
    for d in f.decls:
        conformances[d["qualified"]] |= {protocol_name(e) for e in d["inherits"]}

    raw: list[tuple[str, str, int, int]] = []  # (kind, name, decl_start, name_pos)
    if f.lang == "swift":
        for m in SWIFT_FUNC_RE.finditer(f.masked):
            raw.append(("func", m.group(1), m.start(), m.start(1)))
        for m in SWIFT_PROP_RE.finditer(f.masked):
            raw.append(("prop", m.group(1), m.start(), m.start(1)))
        for m in SWIFT_ALIAS_RE.finditer(f.masked):
            raw.append(("type", m.group(1), m.start(), m.start(1)))
        for d in f.decls:
            if d["kind"] != "extension":
                raw.append(("type", d["name"], d["start"], d["name_pos"]))
    else:
        for fn in kotlin_functions(f):
            raw.append(("func", fn["name"], fn["start"], fn["name_pos"]))
        for m in KT_PROP_RE.finditer(f.masked):
            name = WORD_RE.findall(m.group(1))[-1]
            raw.append(("prop", name, m.start(), m.start(1) + m.group(1).rfind(name)))
        for d in f.decls:
            if d["name"] != "Companion":
                raw.append(("type", d["name"], d["start"], d["name_pos"]))

    scopes = scope_index(f.masked, [r[2] for r in raw])
    out = []
    for kind, name, start, name_pos in raw:
        brace, in_paren = scopes[start]
        if in_paren or name in NOT_A_NAME:
            continue
        owner = None
        if brace is not None:
            owner = by_open.get(brace)
            if owner is None:
                continue  # local to a function, closure or accessor
        if owner is not None and owner["kind"] in ("protocol", "interface"):
            continue  # a requirement, not an implementation
        prefix = decl_prefix(text, start)
        mods = modifiers(prefix)
        explicit_private = bool(mods & {"private", "fileprivate"}) and "private(set)" not in prefix.replace(" ", "")
        chain = list(enclosing_chain(owner))
        effective_private = explicit_private or any(private_type.get(d["open"]) for d in chain)
        # Only what nothing outside the file can see is counted in the file: written private, or in a
        # `private extension`. A member that is private only through its type may still satisfy a
        # protocol of this repository, so it is counted project-wide.
        file_local = explicit_private or any(private_type.get(d["open"]) and d["kind"] == "extension"
                                             for d in chain)
        entry = ENTRY_ATTRS_SWIFT if f.lang == "swift" else ENTRY_ATTRS_KOTLIN
        reason = None
        if mods & entry or any("@objcMembers" in decl_prefix(text, d["start"]) for d in chain):
            reason = "Einstiegspunkt"
        elif "@Suppress" in prefix and "unused" in prefix:
            reason = "als ungenutzt markiert"
        elif name in FRAMEWORK_NAMES:
            reason = "Framework-Name"
        elif f.lang == "swift" and not file_local:
            external = {p for d in chain for p in conformances.get(d["qualified"], set())
                        if p not in own_types and p not in PASSIVE_PROTOCOLS}
            own_conf = set()
            if kind == "type":
                decl = next((d for d in f.decls if d["start"] == start), None)
                own_conf = {protocol_name(e) for e in (decl or {}).get("inherits", [])}
                own_conf = {p for p in own_conf if p not in own_types and p not in PASSIVE_PROTOCOLS}
            if external or own_conf:
                reason = "externes Protokoll"
        if kind == "prop" and reason is None:
            stored_data = any(STORED_DATA_RE.search(p) for d in chain for p in conformances.get(d["qualified"], ()))
            static = bool(mods & {"static", "class", "const"}) or (
                f.lang == "kotlin" and any(d["kind"] == "object" for d in chain[:1]))
            if stored_data:
                reason = "gespeicherte Daten"
            elif not (owner is None or static or effective_private):
                reason = "Instanz-Property"
        if f.lang == "kotlin" and kind == "func" and "external" in mods:
            reason = None  # a binding nobody calls is dead even though the JVM resolves it by name
        wrapper = next((w for w in re.findall(r"@\w+", prefix) if w in PROPERTY_WRAPPERS), None)
        out.append({"kind": kind, "name": name, "start": start, "name_pos": name_pos, "wrapper": wrapper,
                    "scope": "private" if file_local else "global", "excluded": reason,
                    "external": f.lang == "kotlin" and kind == "func" and "external" in mods})
    return out


def decl_size(f: SourceFile, start: int, kind: str) -> int:
    """Code lines of a declaration with a brace body (estimate); 1 for one without."""
    if kind == "type":
        d = next((d for d in f.decls if d["start"] == start), None)
        if d:
            return f.span_lines(start, d["end"])[0]
    m = re.compile(r"[A-Za-z_]\w*").search(f.masked, start)
    open_pos = header_body_open(f.masked, m.end() if m else start)
    if open_pos is None:
        return 1
    return f.span_lines(start, match_brace(f.masked, open_pos))[0]


def analyse_dead_code(product: list[SourceFile], areas: dict[str, str], corpus: dict[str, dict[str, Counter]],
                      own_types: set[str]) -> dict:
    """`corpus[lang][role]` counts every name a Swift or Kotlin side ("swift", "kotlin") can see, per
    role ("product", "tests", "tools"); product files are in "product", so a declaration counts itself
    once there."""
    rows = []
    excluded = Counter()
    for f in product:
        local = file_words(f.refs)
        for d in declarations(f, own_types):
            if d["excluded"]:
                excluded[d["excluded"]] += 1
                continue
            name = d["name"]
            if d["scope"] == "private":
                if local[name] != 1:
                    continue
                verdict = "privat"
            else:
                seen = corpus[f.lang]
                if seen["product"][name] != 1:
                    continue
                verdict = "nur-tests" if seen["tests"][name] + seen["tools"][name] else "projektweit"
            rows.append({"name": name, "kind": d["kind"], "verdict": verdict, "file": f.path,
                         "line": line_of(f.offsets, d["name_pos"]), "area": areas[f.path],
                         "code": decl_size(f, d["start"], d["kind"]), "jni": d["external"],
                         "wrapper": d["wrapper"]})
    order = {"privat": 0, "projektweit": 1, "nur-tests": 2}
    rows.sort(key=lambda r: (order[r["verdict"]], -r["code"], r["file"], r["line"]))
    return {"candidates": rows, "excluded": dict(sorted(excluded.items()))}


def kotlin_file_names(f: KotlinFile) -> set[str]:
    """What other Kotlin can name in this file: its types and its file-level functions and properties.
    Members are reached through their type."""
    names = {d["name"] for d in f.decls}
    hits = [(fn["name"], fn["start"]) for fn in kotlin_functions(f)]
    hits += [(WORD_RE.findall(m.group(1))[-1], m.start()) for m in KT_PROP_RE.finditer(f.masked)]
    hits += [(m.group(2), m.start()) for m in KT_DECL_RE.finditer(f.masked)]  # body-less classes too
    scopes = scope_index(f.masked, [pos for _, pos in hits])
    return names | {name for name, pos in hits if scopes[pos] == (None, False)}


def kotlin_reachability(files: list[KotlinFile], roots_text: list[str]) -> list[dict]:
    """Kotlin files no entry point reaches. The roots are the files declaring a name the Android
    manifest or an XML resource mentions (activities, services, receivers, widget providers); from
    there every name a reached file uses pulls in every file that declares it. Same-named declarations
    all count as reached, so the list errs towards too short."""
    declared_in: dict[str, set[str]] = defaultdict(set)
    words = {}
    for f in files:
        for name in kotlin_file_names(f):
            declared_in[name].add(f.path)
        words[f.path] = set(WORD_RE.findall(f.refs))
    root_words = word_set(roots_text)
    todo = sorted({p for name in root_words for p in declared_in.get(name, ())})
    reached = set(todo)
    while todo:
        path = todo.pop()
        for name in words[path]:
            for other in declared_in.get(name, ()):
                if other not in reached:
                    reached.add(other)
                    todo.append(other)
    if not reached:
        return []  # no manifest in this tree: nothing to say
    rows = [{"path": f.path, "package": android_package(f.path), "code": f.code}
            for f in files if f.path not in reached]
    return sorted(rows, key=lambda r: (-r["code"], r["path"]))


def jni_demangle(symbol: str) -> tuple[str, str]:
    """`com_noop_core_SwiftCore_open_1store` -> ("SwiftCore", "open_store")."""
    parts = symbol.replace("_1", "\x01").split("_")
    return parts[-2].replace("\x01", "_"), parts[-1].replace("\x01", "_")


def analyse_jni(swift_files: list[SwiftFile], kotlin_files: list[KotlinFile]) -> dict:
    exports = {}
    for f in swift_files:
        for m in JNI_EXPORT_RE.finditer(f.refs):
            exports[jni_demangle(m.group(1))] = {"file": f.path, "line": line_of(f.offsets, m.start())}
    externals = {}
    for f in kotlin_files:
        for m in KT_EXTERNAL_RE.finditer(f.masked):
            owner = f.enclosing(m.start())
            externals[(owner["name"] if owner else PurePosixPath(f.path).stem + "Kt", m.group(1))] = {
                "file": f.path, "line": line_of(f.offsets, m.start())}
    row = lambda k, v: {"class": k[0], "method": k[1], "file": v["file"], "line": v["line"]}
    return {"exports": len(exports), "externals": len(externals),
            "export_without_external": [row(k, v) for k, v in sorted(exports.items()) if k not in externals],
            "external_without_export": [row(k, v) for k, v in sorted(externals.items()) if k not in exports]}


# ------------------------------------------------------------------------------------- doc drift

FILE_REF_RE = re.compile(r"^[\w./@+-]*[\w-]\.(swift|kt|kts|md|py|yml|yaml|json|sh|xcstrings|plist|gradle|"
                         r"xcconfig|entitlements|txt|html|js|css)$")
# Two humps at least (`TodayView`, not `Settings`): a single capitalised word in backticks is far more
# often a UI label or a value than a type.
TYPE_REF_RE = re.compile(r"^[A-Z][a-z0-9]+[A-Z][A-Za-z0-9]*(?:\.[A-Za-z_]\w*)*(?:\(\))?$")


def doc_spans(text: str) -> list[tuple[int, str]]:
    spans = []
    in_fence = False
    for ln, line in enumerate(text.splitlines(), 1):
        if line.lstrip().startswith("```"):
            in_fence = not in_fence
            continue
        if in_fence:
            continue
        for m in re.finditer(r"(?<!`)`([^`\n]+)`(?!`)", line):
            spans.append((ln, m.group(1).strip()))
    return spans


# Historical by design, like a CHANGELOG: its rows name what was removed, so every such mention would
# read as drift. Excluded from method version 2 on.
HISTORICAL_DOCS = {"docs/fork/decisions.md"}


def is_doc_in_scope(path: str) -> bool:
    if not path.startswith("docs/") or not path.endswith(".md") or path in HISTORICAL_DOCS:
        return False
    parts = PurePosixPath(path).parts
    name = parts[-1].upper()
    return not (name.startswith("CHANGELOG") or "releases" in parts or "code-health" in parts)


def classify_file_ref(ref: str, doc_path: str, main_paths: set[str], main_basenames: set[str],
                      is_ignored=lambda path: False) -> str | None:
    """None if the file exists or is not a repository path; else 'missing'. Not repository paths:
    placeholders (`vX.Y.Z.md`, `<name>.md`), paths whose first directory does not exist
    (`groue/GRDB.swift` is a GitHub repo), and git-ignored files that are local on purpose
    (`Config/BundleIdSecrets.xcconfig`)."""
    ref = re.sub(r":\d+(-\d+)?$", "", ref)
    if "X.Y.Z" in ref or "<" in ref:
        return None
    if "/" in ref and not ref.startswith("."):
        top = ref.split("/", 1)[0]
        if not any(p.startswith(top + "/") for p in main_paths):
            return None
    if "/" in ref:
        candidates = {ref.removeprefix("./"), posixpath.normpath(posixpath.join(posixpath.dirname(doc_path), ref))}
        if candidates & main_paths or any(p.endswith("/" + ref) for p in main_paths):
            return None
    elif ref in main_basenames:
        return None
    return None if is_ignored(ref) else "missing"


def analyse_doc_drift(docs: dict[str, str], code_words: set[str], declared: set[str],
                      main_paths: set[str], is_ignored=lambda path: False) -> list[dict]:
    """`code_words` and `declared` come from every Swift and Kotlin file of the measured commit."""
    main_basenames = {PurePosixPath(p).name for p in main_paths}
    # Directory names and file stems (`StrandiOS`, `NOOPWatch`, `LiquidTodayView`) exist even when no
    # identifier carries them.
    path_names = {part for p in main_paths for part in PurePosixPath(p).parts[:-1]}
    path_names |= {PurePosixPath(p).stem for p in main_paths}
    findings = []
    for doc_path in sorted(docs):
        seen = set()
        for ln, span in doc_spans(docs[doc_path]):
            if span in seen:
                continue
            if FILE_REF_RE.match(re.sub(r":\d+(-\d+)?$", "", span)) and " " not in span:
                if classify_file_ref(span, doc_path, main_paths, main_basenames, is_ignored):
                    seen.add(span)
                    findings.append({"doc": doc_path, "line": ln, "ref": span, "kind": "file"})
                continue
            if not TYPE_REF_RE.match(span):
                continue
            name = span.split(".")[0].removesuffix("()")
            if name in declared or name in code_words or name in path_names:
                continue
            seen.add(span)
            findings.append({"doc": doc_path, "line": ln, "ref": span, "kind": "type"})
    return findings


# ------------------------------------------------------------------------------------- decisions

def parse_decisions(text: str) -> list[dict]:
    entries = []
    for ln, line in enumerate(text.splitlines(), 1):
        row = re.match(r"^\|\s*(\d{4}-\d{2}-\d{2})\s*\|(.*)\|\s*$", line)
        head = re.match(r"^#{2,3}\s+(?:.*?\()?(\d{4}-\d{2}-\d{2})\)?\s*[—–-]*\s*(.*)$", line)
        if row:
            cells = [c.strip() for c in row.group(2).split("|")]
            text_ = cells[0]
            why = " | ".join(cells[1:])
            entries.append({"line": ln, "date": row.group(1), "kind": "row", "decision": text_, "why": why})
        elif head:
            entries.append({"line": ln, "date": head.group(1), "kind": "section",
                            "decision": head.group(2) or line.lstrip("# ").strip(), "why": ""})
    for e in entries:
        blob = (e["decision"] + " " + e["why"]).lower()
        e["signals"] = [s for s in DECISION_SIGNALS if s in blob]
    return entries


# ----------------------------------------------------------------------------------------- trend

def headline(result: dict) -> dict[str, int]:
    """The trend metrics. Computed once from the full measurement and stored in the JSON, so the
    trimmed lists in the file never have to reproduce them."""
    files = result["files"]
    dead = result["dead_code"]["candidates"]
    jni = result["jni"]
    out = {
        "Produktdateien": len(files),
        "Codezeilen gesamt": sum(f["code"] for f in files),
    }
    for area in AREAS:
        mine = [f for f in files if f["area"] == area]
        out[f"{area}: Dateien"] = len(mine)
        out[f"{area}: Codezeilen"] = sum(f["code"] for f in mine)
    out |= {
        f"Dateien ab {BIG_LINES} Codezeilen": sum(1 for f in files if f["code"] >= BIG_LINES),
        "Dateien ab 1000 Codezeilen": sum(1 for f in files if f["code"] >= 1000),
        "Größte Datei (Codezeilen)": max((f["code"] for f in files), default=0),
        f"Typen ab {BIG_LINES} Codezeilen": sum(1 for t in result["types"] if t["code"] >= BIG_LINES),
        "Größter Typ (Codezeilen)": max((t["code"] for t in result["types"]), default=0),
        "Größte Composable (Codezeilen)": max((c["code"] for c in result["composables"]), default=0),
        "Commits im Fenster": result["commits"],
        "Hotspot-Score Top 10 (Summe)": sum(h["score"] for h in result["hotspots"][:10]),
        "ObservableObject-Klassen": len(result["observable_objects"]),
        "@Published gesamt": sum(r["published"] for r in result["observable_objects"]),
        "@Observable-Klassen": len(result["observable_classes"]),
        "Max. Beobachter eines ObservableObject": max((r["observers"] for r in result["observable_objects"]),
                                                      default=0),
        "Testlücken (Dateien)": len(result["test_gaps"]["files"]),
        "Testlücken (Typen)": len(result["test_gaps"]["types"]),
    }
    for key in RISK_KEYS:
        out[key] = sum(r[key] for r in result["risk"])
    out |= {
        "Android: Kotlin-Logik ohne Core-Bezug (Dateien)": len(result["android_shell"]["logic_without_core"]),
        "Android: Kotlin-Logik ohne Core-Bezug (Codezeilen)": sum(
            r["code"] for r in result["android_shell"]["logic_without_core"]),
        "Android: unerreichbare Kotlin-Dateien": len(result["android_shell"].get("unreachable", [])),
        "Android: unerreichbare Kotlin-Codezeilen": sum(r["code"] for r in result["android_shell"].get("unreachable", [])),
        "Toter Code: privat": sum(1 for d in dead if d["verdict"] == "privat"),
        "Toter Code: projektweit": sum(1 for d in dead if d["verdict"] == "projektweit"),
        "Toter Code: nur Tests oder Tools": sum(1 for d in dead if d["verdict"] == "nur-tests"),
        "Toter Code: Codezeilen (Schätzung)": sum(d["code"] for d in dead if d["verdict"] != "nur-tests"),
        "JNI: Export ohne Kotlin-Deklaration": len(jni["export_without_external"]),
        "JNI: Kotlin-Deklaration ohne Export": len(jni["external_without_export"]),
        "Doku-Drift (Verweise)": len(result["doc_drift"]),
    }
    return out


def find_previous(out_json: Path) -> Path | None:
    if not out_json.parent.is_dir():
        return None
    older = sorted(p for p in out_json.parent.glob("*.json")
                   if re.fullmatch(r"\d{4}-\d{2}-\d{2}", p.stem) and p.stem < out_json.stem)
    return older[-1] if older else None


# -------------------------------------------------------------------------------------- markdown

def md_table(headers: list[str], rows: list[list]) -> str:
    def cell(v):
        return str(v).replace("|", "\\|")
    lines = ["| " + " | ".join(headers) + " |", "|" + "|".join("---" for _ in headers) + "|"]
    lines += ["| " + " | ".join(cell(v) for v in r) + " |" for r in rows]
    return "\n".join(lines)


def render_markdown(result: dict, previous: dict | None) -> str:
    meta = result["meta"]
    out = ["## Anhang: Rohzahlen", "",
           f"Gemessen mit `Tools/code_health.py`, Methodenversion {meta['method_version']}, auf "
           f"`{meta['ref']}` @ `{meta['ref_sha'][:9]}` (Commit-Datum {meta['ref_date']}). Fenster: "
           f"{meta['window_days']} Tage bis zu diesem Datum. Codezeilen = Zeilen mit Code außerhalb von "
           f"Kommentaren; die Zuordnung zu Typen ist eine Heuristik (siehe Skriptkopf). Bereiche: Core = "
           f"{', '.join(f'`{p}`' for p in meta.get('core_packages', [])) or 'keiner'}; Apple = Apps und "
           f"Apple-Pakete; Android = Kotlin unter `android/**/src/main`.", ""]

    out += ["### Trend", ""]
    now = result["headline"]
    if previous is None:
        out += ["Kein früherer Bericht in diesem Ordner. Dieser Lauf ist die Baseline.", ""]
    elif previous["meta"]["method_version"] != meta["method_version"]:
        out += [f"Vorheriger Lauf ({previous['meta']['run_date']}) nutzte Methodenversion "
                f"{previous['meta']['method_version']}. Nicht vergleichbar, daher kein Trend.", ""]
    else:
        before = previous["headline"]
        rows = []
        for k, v in now.items():
            b = before.get(k)
            delta = "neu" if b is None else (f"{v - b:+d}" if v != b else "±0")
            rows.append([k, "k. A." if b is None else b, v, delta])
        out += [f"Vergleich mit {previous['meta']['run_date']} (`{previous['meta']['ref_sha'][:9]}`).", "",
                md_table(["Kennzahl", "vorher", "jetzt", "Δ"], rows), ""]
    if previous is None or previous["meta"]["method_version"] != meta["method_version"]:
        out += [md_table(["Kennzahl", "Wert"], [[k, v] for k, v in now.items()]), ""]

    out += ["### 1a. Größte Dateien", "",
            md_table(["Datei", "Bereich", "Codezeilen", "Zeilen"],
                     [[f"`{f['path']}`", f["area"], f["code"], f["physical"]]
                      for f in result["files"][:TOP_N]]), ""]
    out += ["### 1b. Größte Typen (alle Extensions summiert)", "",
            md_table(["Typ", "Art", "Sprache", "Codezeilen", "Zeilen", "Blöcke", "Dateien", "Hauptdatei"],
                     [[f"`{t['name']}`", t["kind"], t["lang"], t["code"], t["physical"], t["blocks"],
                       len(t["files"]), f"`{t['main_file']}`"] for t in result["types"][:TOP_N]]), ""]
    out += [f"### 2. Hotspots (Codezeilen × Commits in {meta['window_days']} Tagen)", "",
            md_table(["Datei", "Bereich", "Codezeilen", "Commits", "Score"],
                     [[f"`{h['path']}`", h["area"], h["code"], h["commits"], h["score"]]
                      for h in result["hotspots"][:TOP_N]]), ""]
    out += ["### 3a. ObservableObject: Fan-out", "",
            "Beobachter = verschiedene Typen mit `@ObservedObject`, `@StateObject` oder `@EnvironmentObject` "
            "auf diese Klasse. Sortiert nach Beobachter × @Published.", "",
            md_table(["Klasse", "@Published", "Beobachter", "Stellen", "Codezeilen", "Datei"],
                     [[f"`{r['name']}`", r["published"], r["observers"], r["sites"], r["code"], f"`{r['file']}`"]
                      for r in result["observable_objects"]]), ""]
    out += ["### 3b. @Observable-Klassen", "",
            "`var` = gespeicherte `var`-Properties auf oberster Ebene (Schätzung der beobachtbaren Fläche). "
            "Spalten zählen `@Environment(T.self)`, `@Bindable`, `@State` und einfache Properties in Views.", "",
            md_table(["Klasse", "var (Schätzung)", "Beobachter", "Environment", "Bindable", "State", "Property",
                      "Datei"],
                     [[f"`{r['name']}`", r["vars_estimate"], r["observers"], r["env"], r["bindable"], r["state"],
                       r["property"], f"`{r['file']}`"] for r in result["observable_classes"]]), ""]
    out += ["### 4a. Größte SwiftUI-Views", "",
            md_table(["View", "Codezeilen", "Zeilen", "Dateien", "Hauptdatei"],
                     [[f"`{v['name']}`", v["code"], v["physical"], len(v["files"]), f"`{v['main_file']}`"]
                      for v in result["views"][:TOP_N]]), ""]
    out += ["### 4b. Größte @Composable-Funktionen", "",
            md_table(["Funktion", "Codezeilen", "Zeilen", "Datei"],
                     [[f"`{c['name']}`", c["code"], c["physical"], f"`{c['file']}`"]
                      for c in result["composables"][:TOP_N]]) if result["composables"] else "Keine.", ""]

    gaps = result["test_gaps"]
    out += [f"### 5. Testlücken (ab {BIG_LINES} Codezeilen, Name in keiner Testdatei)", "",
            "**Typen**", "",
            md_table(["Typ", "Art", "Sprache", "Codezeilen", "Hauptdatei"],
                     [[f"`{t['name']}`", t["kind"], t["lang"], t["code"], f"`{t['main_file']}`"]
                      for t in gaps["types"]])
            if gaps["types"] else "Keine.", "",
            "**Dateien** (keiner der dort deklarierten Typnamen kommt in Tests vor)", "",
            md_table(["Datei", "Bereich", "Codezeilen"],
                     [[f"`{f['path']}`", f["area"], f["code"]] for f in gaps["files"]])
            if gaps["files"] else "Keine.", ""]
    out += ["### 6. Risikomarker", "",
            md_table(["Datei", *RISK_KEYS, "Summe"],
                     [[f"`{r['file']}`", *(r[k] for k in RISK_KEYS), r["total"]]
                      for r in result["risk"][:TOP_N]]) if result["risk"] else "Keine.", ""]
    if len(result["risk"]) > TOP_N:
        out += [f"Weitere {len(result['risk']) - TOP_N} Dateien in der JSON.", ""]
    drift = result["doc_drift"]
    out += ["### 7. Doku-Drift (Backticks in `docs/`, ohne CHANGELOG, releases, code-health und decisions.md)", "",
            "Datei- und Typnamen, die es im gemessenen Stand nicht gibt.", "",
            md_table(["Fundstelle", "Verweis", "Art"],
                     [[f"`{d['doc']}:{d['line']}`", f"`{d['ref']}`", d["kind"]] for d in drift])
            if drift else "Keine.", ""]

    shell = result["android_shell"]
    out += ["### 8. Android als Hülle um den Core", "",
            "Kotlin je Paket unter `com.noop`. Core-Bezug = die Datei liegt in `com.noop.core` oder nennt "
            "`com.noop.core`. Hülle = Paket, das Kotlin bleiben darf (Oberfläche, Transport, Dienste).", "",
            md_table(["Paket", "Hülle", "Dateien", "Codezeilen", "mit Core-Bezug"],
                     [[f"`{p['package']}`", "ja" if p["shell"] else "nein", p["files"], p["code"], p["core_files"]]
                      for p in shell["packages"]]) if shell["packages"] else "Kein Kotlin.", "",
            f"**Kotlin außerhalb der Hülle ohne Core-Bezug** (ab {SHELL_LOGIC_LINES} Codezeilen; "
            "Kandidaten für den Umzug in den Core, Urteil von Hand)", "",
            md_table(["Datei", "Paket", "Codezeilen"],
                     [[f"`{r['path']}`", f"`{r['package']}`", r["code"]]
                      for r in shell["logic_without_core"][:TOP_N]]) if shell["logic_without_core"] else "Keine.", ""]
    if len(shell["logic_without_core"]) > TOP_N:
        out += [f"Weitere {len(shell['logic_without_core']) - TOP_N} in der JSON.", ""]

    unreachable = shell.get("unreachable", [])
    out += ["**Kotlin, das kein Einstiegspunkt erreicht** (tote Inseln: vom Manifest und den XML-Ressourcen "
            "aus allen Namensverweisen gefolgt; was sich nur gegenseitig aufruft, bleibt hier hängen)", "",
            md_table(["Datei", "Paket", "Codezeilen"],
                     [[f"`{r['path']}`", f"`{r['package']}`", r["code"]] for r in unreachable[:TOP_N]])
            if unreachable else "Keine.", ""]
    if len(unreachable) > TOP_N:
        out += [f"Weitere {len(unreachable) - TOP_N} in der JSON (`android_shell.unreachable`).", ""]

    dead = result["dead_code"]
    jni = result["jni"]
    out += ["### 9. Toter Code (Kandidaten)", "",
            "Ein Name, der nur an seiner Deklaration vorkommt. `privat` = im eigenen File gezählt (sicherster "
            "Fall); `projektweit` = in keiner Swift-, Kotlin-, C-, XML- oder plist-Datei sonst; `nur Tests "
            "oder Tools` = im Produkt unbenutzt, aber Tests oder `Tools/` nennen ihn. Codezeilen sind eine "
            "Schätzung. Kandidaten sind vor dem Löschen zu prüfen (Skriptkopf: was nie Kandidat ist).", ""]
    for verdict, title in (("privat", "Privat"), ("projektweit", "Projektweit"),
                           ("nur-tests", "Nur von Tests oder Tools benutzt")):
        rows = [d for d in dead["candidates"] if d["verdict"] == verdict]
        out += [f"**{title}** ({len(rows)})", "",
                md_table(["Name", "Art", "Bereich", "Codezeilen", "Fundstelle"],
                         [[f"`{d['name']}`" + (" (JNI)" if d["jni"] else "")
                           + (f" (`{d['wrapper']}`, prüfen)" if d["wrapper"] else ""), d["kind"], d["area"], d["code"],
                           f"`{d['file']}:{d['line']}`"] for d in rows[:DEAD_TOP_N]]) if rows else "Keine.", ""]
        if len(rows) > DEAD_TOP_N:
            out += [f"Weitere {len(rows) - DEAD_TOP_N} in der JSON (`dead_code.candidates`).", ""]
    if dead["excluded"]:
        out += ["Nie Kandidat (Anzahl Deklarationen): " +
                ", ".join(f"{k} {v}" for k, v in dead["excluded"].items()) + ".", ""]
    out += [f"**JNI-Abgleich**: {jni['exports']} `@_cdecl`-Exporte, {jni['externals']} `external fun`.", ""]
    for key, title in (("export_without_external", "Export ohne Kotlin-Deklaration (toter Swift-Einstieg)"),
                       ("external_without_export", "Kotlin-Deklaration ohne Export (Absturz beim Aufruf)")):
        rows = jni[key]
        out += [f"{title}: " + (", ".join(f"`{r['class']}.{r['method']}` (`{r['file']}:{r['line']}`)"
                                          for r in rows) if rows else "keine") + ".", ""]
    return "\n".join(out).rstrip() + "\n"


# ------------------------------------------------------------------------------------------- main

CORPUS_EXTENSIONS = (".swift", ".kt", ".kts", ".java", ".h", ".c", ".m", ".mm", ".cpp")


def is_corpus_extra(path: str) -> bool:
    """Non-code files that name code: the Android manifest and XML resources, project.yml, plists."""
    return (path == "project.yml" or path.endswith(".plist")
            or (path.startswith("android/") and path.endswith(".xml")))


def corpus_language(path: str) -> str:
    """Which side a reference can come from. Kotlin cannot name a Swift declaration and Swift cannot
    name a Kotlin one (the JNI symbols are checked on their own), so a Kotlin twin of a Swift type is
    not kept alive by its Swift namesake."""
    return "kotlin" if path.endswith((".kt", ".kts", ".java", ".xml")) else "swift"


def corpus_role(path: str, test_set: set[str]) -> str:
    """Who a non-product file speaks for when it names something: "tests", "tools" (Tools/, docs,
    marketing and the other NON_PRODUCT_ROOTS) or "product" (manifests, resources, project.yml, plists,
    package manifests: what the shipped app is built from)."""
    if path in test_set:
        return "tests"
    return "tools" if PurePosixPath(path).parts[0] in NON_PRODUCT_ROOTS else "product"


def measure(repo: Path, ref: str, window_days: int, run_date: str) -> dict:
    ref_sha = git("rev-parse", ref, cwd=repo).strip()
    ref_date = git("log", "-1", "--format=%cI", ref, cwd=repo).strip()
    since = (dt.datetime.fromisoformat(ref_date) - dt.timedelta(days=window_days)).isoformat()
    all_paths, links = list_tree(ref, repo)
    main_paths = set(all_paths)
    real = [p for p in all_paths if p not in links]

    swift_product = sorted(p for p in real if is_product_swift(p))
    kotlin_product = sorted(p for p in real if is_product_kotlin(p))
    swift_tests = sorted(p for p in real if p.endswith(".swift") and is_test_path(p))
    kotlin_tests = sorted(p for p in real if is_test_kotlin(p))
    product_set = set(swift_product) | set(kotlin_product)
    test_set = set(swift_tests) | set(kotlin_tests)
    corpus_paths = sorted(p for p in real if (p.endswith(CORPUS_EXTENSIONS) or is_corpus_extra(p))
                          and not any(part in BUILD_PARTS for part in PurePosixPath(p).parts))
    manifests = [p for p in real if re.fullmatch(r"Packages/[^/]+/Package\.swift", p)]
    blobs = read_blobs(ref, sorted(set(corpus_paths) | set(manifests)), repo)

    core = core_packages({p: blobs.get(p, "") for p in manifests})
    swift_files = [SwiftFile(p, blobs.get(p, "")) for p in swift_product]
    kotlin_files = [KotlinFile(p, blobs.get(p, "")) for p in kotlin_product]
    files = swift_files + kotlin_files
    areas = {f.path: area_of(f.path, core) for f in files}
    swift_types = analyse_types(swift_files)
    kotlin_types = analyse_types(kotlin_files)

    # Masked and reference text of everything that is not a product file.
    other_masked: dict[str, str] = {}
    other_refs: dict[str, str] = {}
    for p in corpus_paths:
        if p in product_set:
            continue
        src = blobs.get(p, "")
        if p.endswith(".swift"):
            other_masked[p], other_refs[p], _ = scan_swift_full(src)
        elif p.endswith((".kt", ".kts", ".java")):
            other_masked[p], other_refs[p], _ = scan_kotlin(src)
        else:
            other_refs[p] = src
    test_words = word_set(other_masked[p] for p in sorted(test_set) if p in other_masked)
    code_words = word_set([f.masked for f in files] + list(other_masked.values()))
    all_masked = [f.masked for f in files] + [t for p, t in other_masked.items() if p.endswith((".swift", ".kt"))]
    declared = {m.group(2).split(".")[-1] for t in all_masked for m in DECL_RE.finditer(t)}
    declared |= {m.group(2) for t in all_masked for m in KT_DECL_RE.finditer(t)}
    declared |= {m.group(1) for t in all_masked for m in SWIFT_ALIAS_RE.finditer(t)}

    corpus = {lang: {"product": Counter(), "tests": Counter(), "tools": Counter()} for lang in ("swift", "kotlin")}
    for f in files:
        corpus[f.lang]["product"].update(WORD_RE.findall(f.refs))
    for p, text in other_refs.items():
        corpus[corpus_language(p)][corpus_role(p, test_set)].update(WORD_RE.findall(text))
    own_swift_types = {d["name"] for f in swift_files for d in f.decls} | {
        m.group(1) for f in swift_files for m in SWIFT_ALIAS_RE.finditer(f.masked)}

    commits = parse_name_only_log(git("log", ref, "--no-merges", f"--since={since}", "--format=%x00",
                                      "--name-only", cwd=repo))
    commit_total = int(git("rev-list", "--count", ref, "--no-merges", f"--since={since}", cwd=repo).strip())

    hotspots = sorted(({"path": f.path, "area": areas[f.path], "code": f.code, "commits": commits.get(f.path, 0),
                        "score": f.code * commits.get(f.path, 0)} for f in files),
                      key=lambda h: (-h["score"], h["path"]))
    hotspots = [h for h in hotspots if h["score"] > 0]

    type_rows = sorted(list(swift_types.values()) + list(kotlin_types.values()),
                       key=lambda t: (-t["code"], t["name"], t["lang"]))
    views = [t for t in type_rows if t["is_view"]]
    oo_rows, ob_rows = analyse_fanout(swift_files, swift_types)

    gap_types = [t for t in type_rows if t["code"] >= BIG_LINES and t["kind"] != "extension-only"
                 and t["name"].rsplit(".", 1)[-1] not in test_words]
    gap_files = []
    for f in sorted(files, key=lambda f: (-f.code, f.path)):
        if f.code < BIG_LINES:
            continue
        names = {d["name"] for d in f.decls} | {PurePosixPath(f.path).stem}
        if not names & test_words:
            gap_files.append({"path": f.path, "area": areas[f.path], "code": f.code})

    doc_paths = [p for p in all_paths if is_doc_in_scope(p)]
    docs = read_blobs(ref, doc_paths, repo)

    def is_ignored(path: str) -> bool:
        return subprocess.run(["git", "check-ignore", "-q", "--no-index", path], cwd=repo,
                              capture_output=True).returncode == 0

    drift = analyse_doc_drift(docs, code_words, declared, main_paths, is_ignored)
    decisions_text = read_blobs(ref, ["docs/fork/decisions.md"], repo).get("docs/fork/decisions.md", "")

    def type_json(t):
        return {k: t[k] for k in ("name", "kind", "lang", "code", "physical", "blocks", "files", "main_file",
                                  "is_view")}

    result = {
        "meta": {"method_version": METHOD_VERSION, "run_date": run_date, "ref": ref, "ref_sha": ref_sha,
                 "ref_date": ref_date, "window_days": window_days, "window_since": since,
                 "core_packages": sorted(core),
                 "product_roots": sorted({PurePosixPath(p).parts[0] if not p.startswith("Packages/")
                                          else "/".join(PurePosixPath(p).parts[:3]) for p in swift_product}
                                         | ({"android"} if kotlin_product else set())),
                 "test_files": len(test_set), "skipped_links": len(links)},
        "files": [{"path": f.path, "area": areas[f.path], "lang": f.lang, "code": f.code, "physical": f.physical}
                  for f in sorted(files, key=lambda f: (-f.code, f.path))],
        "types": [type_json(t) for t in type_rows],
        "views": [type_json(t) for t in views],
        "composables": analyse_composables(kotlin_files),
        "commits": commit_total,
        "hotspots": hotspots,
        "observable_objects": oo_rows,
        "observable_classes": ob_rows,
        "test_gaps": {"types": [type_json(t) for t in gap_types], "files": gap_files},
        "risk": analyse_risk(files),
        "doc_drift": drift,
        "android_shell": analyse_android_shell(kotlin_files)
        | {"unreachable": kotlin_reachability(kotlin_files, [t for p, t in other_refs.items()
                                                                 if p.startswith("android/") and p.endswith(".xml")])},
        "dead_code": analyse_dead_code(files, areas, corpus, own_swift_types),
        "jni": analyse_jni(swift_files, kotlin_files),
        "decisions": parse_decisions(decisions_text),
    }
    result["headline"] = headline(result)
    return trim(result)


def trim(result: dict) -> dict:
    """Keep the committed JSON small. The headline already holds every trend number; the lists only
    need what the appendix shows plus some headroom for a later look."""
    keep = lambda rows: [r for r in rows if r["code"] >= TRIM_LINES]
    result["files"] = keep(result["files"])
    result["types"] = keep(result["types"])
    result["views"] = keep(result["views"])
    result["composables"] = keep(result["composables"])
    result["hotspots"] = result["hotspots"][:100]
    result["risk"] = result["risk"][:100]
    result["decisions"] = [{k: d[k] for k in ("line", "date", "kind", "signals")}
                           | {"decision": d["decision"][:160]} for d in result["decisions"]]
    return result


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--repo", default=str(Path(__file__).resolve().parent.parent))
    ap.add_argument("--ref", default="origin/main")
    ap.add_argument("--date", default=dt.date.today().isoformat(), help="run date, names the output files")
    ap.add_argument("--json", required=True, help="where to write the full measurement")
    ap.add_argument("--markdown", help="write the appendix tables here")
    ap.add_argument("--fill", help=f"replace the line {APPENDIX_MARKER} in this report with the appendix")
    ap.add_argument("--previous", help="earlier JSON to compare against (default: newest older one)")
    args = ap.parse_args(argv)

    repo = Path(args.repo)
    result = measure(repo, args.ref, WINDOW_DAYS, args.date)
    out_json = Path(args.json)
    prev_path = Path(args.previous) if args.previous else find_previous(out_json)
    previous = json.loads(prev_path.read_text()) if prev_path and prev_path.exists() else None
    result["meta"]["previous"] = str(prev_path) if previous else None

    out_json.parent.mkdir(parents=True, exist_ok=True)
    out_json.write_text(json.dumps(result, indent=1, ensure_ascii=False, sort_keys=False) + "\n")
    appendix = render_markdown(result, previous)
    if args.markdown:
        Path(args.markdown).write_text(appendix)
    if args.fill:
        report = Path(args.fill)
        text = report.read_text()
        if APPENDIX_MARKER not in text:
            print(f"error: {report} has no line {APPENDIX_MARKER}", file=sys.stderr)
            return 1
        report.write_text(text.replace(APPENDIX_MARKER, appendix.rstrip("\n"), 1))
    print(json.dumps({"json": str(out_json), "previous": result["meta"]["previous"],
                      "headline": result["headline"]}, ensure_ascii=False, indent=1))
    return 0


if __name__ == "__main__":
    sys.exit(main())
