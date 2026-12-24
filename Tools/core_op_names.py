#!/usr/bin/env python3
"""The operation names the Android app sends to the shared core, and the names the core dispatches.

Kotlin reaches the core through `SwiftCore.call("<op>", json)` (`android/.../core/SwiftCore.kt`), and
`CoreCall.perform` (`Packages/NoopCoreJNI/Sources/NoopCore/CoreCall.swift`) answers an unknown name with
`{"error":"unknownOp"}`, which most wrappers turn into null. `Tools/test_core_op_names.py` uses this module to
check that every name Kotlin can send is a case in the core.

Kotlin side, read from source with comments removed:
- every `SwiftCore.call(E, …)` site; E is resolved to literal names, to a template over a parameter of the
  enclosing function (`"coach.drafts.$op"`, or a bare parameter), or through a local `val` initialiser;
- a function whose parameter reaches such a site is a forwarder, and every call of it (same file, or
  `Owner.name(` elsewhere when it is not private) is resolved the same way, positional or named, to a fixed
  point;
- whatever does not resolve to literal text is reported as an unresolved site (`file:function`), never
  dropped.

Swift side: every string literal without interpolation in a `case` pattern, and every `op == "…"`, in the
core's own files (symlinked app files are skipped).

Run it directly for the census: `python3 Tools/core_op_names.py`.
"""
from __future__ import annotations

import re
import sys
from dataclasses import dataclass, field
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ANDROID = ROOT / "android"
CORE = ROOT / "Packages" / "NoopCoreJNI" / "Sources" / "NoopCore"


# ---------------------------------------------------------------- lexing

def strip_comments(text: str, nested_blocks: bool = True) -> str:
    """The source with every comment blanked to spaces (newlines kept, so offsets and lines stay put).
    String literals, raw strings and Kotlin `${…}` templates are kept as they are."""
    out = list(text)
    i, n = 0, len(text)

    def blank(a: int, b: int) -> None:
        for k in range(a, b):
            if out[k] != "\n":
                out[k] = " "

    def skip_string(i: int) -> int:
        """`i` is at an opening quote; returns the index after the closing one."""
        if text.startswith('"""', i):
            end = text.find('"""', i + 3)
            return n if end < 0 else end + 3
        i += 1
        while i < n:
            c = text[i]
            if c == "\\":
                i += 2
                continue
            if c == '"' or c == "\n":
                return i + 1
            if c == "$" and i + 1 < n and text[i + 1] == "{":
                i = skip_braces(i + 1)
                continue
            i += 1
        return n

    def skip_braces(i: int) -> int:
        """`i` is at `{` inside a template; returns the index after the matching `}`."""
        depth = 0
        while i < n:
            c = text[i]
            if c == '"':
                i = skip_string(i)
                continue
            if c == "{":
                depth += 1
            elif c == "}":
                depth -= 1
                if depth == 0:
                    return i + 1
            i += 1
        return n

    special = re.compile(r"[\"'/]")
    while i < n:
        nxt = special.search(text, i)
        if nxt is None:
            break
        i = nxt.start()
        c = text[i]
        if c == '"':
            i = skip_string(i)
        elif c == "'" and i + 2 < n and (text[i + 2] == "'" or text[i + 1] == "\\"):
            end = text.find("'", i + 2)
            i = n if end < 0 else end + 1
        elif text.startswith("//", i):
            end = text.find("\n", i)
            end = n if end < 0 else end
            blank(i, end)
            i = end
        elif text.startswith("/*", i):
            depth, j = 1, i + 2
            while j < n and depth:
                if nested_blocks and text.startswith("/*", j):
                    depth, j = depth + 1, j + 2
                elif text.startswith("*/", j):
                    depth, j = depth - 1, j + 2
                else:
                    j += 1
            blank(i, j)
            i = j
        else:
            i += 1
    return "".join(out)


def match_close(text: str, i: int, open_: str, close: str) -> int:
    """`text[i]` is `open_`; the index of its matching `close`, skipping strings. len(text) when unmatched."""
    depth, n = 0, len(text)
    while i < n:
        c = text[i]
        if c == '"':
            if text.startswith('"""', i):
                end = text.find('"""', i + 3)
                i = n if end < 0 else end + 3
                continue
            i += 1
            while i < n and text[i] != '"':
                if text[i] == "\\":
                    i += 1
                elif text[i] == "$" and i + 1 < n and text[i + 1] == "{":
                    i = match_close(text, i + 1, "{", "}")
                i += 1
            i += 1
            continue
        if c == open_:
            depth += 1
        elif c == close:
            depth -= 1
            if depth == 0:
                return i
        i += 1
    return n


def split_top(text: str, sep: str = ",") -> list[str]:
    """Splits at `sep` outside brackets and strings."""
    parts, depth, start, i, n = [], 0, 0, 0, len(text)
    while i < n:
        c = text[i]
        if c == '"':
            j = i + 1
            while j < n and text[j] != '"':
                if text[j] == "\\":
                    j += 1
                elif text[j] == "$" and j + 1 < n and text[j + 1] == "{":
                    j = match_close(text, j + 1, "{", "}")
                j += 1
            i = j + 1
            continue
        if c in "([{<" and not (c == "<" and not re.match(r"<[\w\s,.?<>*]*>", text[i:])):
            depth += 1
        elif c in ")]}>" and not (c == ">" and (depth == 0 or text[i - 1] in "-=")):
            depth -= 1
        elif c == sep and depth == 0:
            parts.append(text[start:i])
            start = i + 1
        i += 1
    parts.append(text[start:])
    return [p for p in parts if p.strip()]


KOTLIN_STRING = re.compile(r'"((?:[^"\\$]|\\.|\$\{[^}]*\}|\$\w+|\$(?![\w{]))*)"')
TEMPLATE_PART = re.compile(r"\$\{\s*(\w+)\s*\}|\$(\w+)")


# ---------------------------------------------------------------- Kotlin

@dataclass
class Function:
    file: str
    owner: str | None
    name: str
    private: bool
    params: list[tuple[str, str | None]]   # (name, default expression)
    start: int                             # offset of `fun`
    body_start: int
    body_end: int

    @property
    def key(self) -> str:
        return f"{self.file}:{self.name}"


@dataclass
class Site:
    file: str
    line: int
    function: str | None
    expression: str

    @property
    def key(self) -> str:
        return f"{self.file}:{self.function or '<top level>'}"

    def __str__(self) -> str:
        return f"{self.file}:{self.line} ({self.function or 'top level'}) `{' '.join(self.expression.split())}`"


@dataclass
class Census:
    names: dict[str, list[Site]] = field(default_factory=dict)
    unresolved: list[Site] = field(default_factory=list)
    forwarders: list[str] = field(default_factory=list)
    direct_sites: int = 0

    def add(self, name: str, site: Site) -> None:
        self.names.setdefault(name, []).append(site)


FUN = re.compile(r"\bfun\s+(?:<[^>]*>\s*)?(?:[\w.<>?, ]+?\.)?(\w+)\s*\(")
OWNER = re.compile(r"^([ \t]*)(?:[\w@]+\s+)*?(?:object|class|interface)\s+(\w+)")


def kotlin_functions(file: str, code: str) -> list[Function]:
    functions: list[Function] = []
    owners = [(m.start(), len(m.group(1)), m.group(2)) for m in re.finditer(OWNER.pattern, code, re.MULTILINE)]
    for m in FUN.finditer(code):
        open_paren = m.end() - 1
        close_paren = match_close(code, open_paren, "(", ")")
        params = []
        for raw in split_top(code[open_paren + 1:close_paren]):
            raw = re.sub(r"@\w+(\([^)]*\))?\s*", "", raw).strip()
            pm = re.match(r"(?:(?:vararg|crossinline|noinline|val|var)\s+)*(\w+)\s*:", raw)
            if not pm:
                continue
            default = None
            eq = re.search(r"(?<![=!<>])=(?!=)", raw)
            if eq:
                default = raw[eq.end():].strip()
            params.append((pm.group(1), default))
        line_start = code.rfind("\n", 0, m.start()) + 1
        indent = len(code[line_start:m.start()]) - len(code[line_start:m.start()].lstrip())
        head = code[line_start:m.start()]
        # Body: the block, or the expression up to the next line at the declaration's indent.
        i, n = close_paren + 1, len(code)
        depth = 0
        while i < n:
            c = code[i]
            if c in "(<":
                depth += 1
            elif c in ")>" and code[i - 1] != "-":
                depth -= 1
            elif depth <= 0 and c in "{=":
                break
            elif depth <= 0 and c == "\n":
                # An abstract or interface function: no body.
                nxt = code[i + 1:].lstrip(" \t")
                if not nxt.startswith(("{", "=", ":", ".", "where")):
                    break
            i += 1
        if i >= n or code[i] not in "{=":
            body_start = body_end = i
        elif code[i] == "{":
            body_start, body_end = i, match_close(code, i, "{", "}") + 1
        else:
            body_start = i + 1
            body_end = n
            pos = code.find("\n", body_start)
            while pos != -1:
                line = code[pos + 1:code.find("\n", pos + 1) if code.find("\n", pos + 1) != -1 else n]
                stripped = line.lstrip()
                if stripped and len(line) - len(stripped) <= indent and not stripped.startswith(
                        (".", "?", ":", "+", "-", "*", "/", "&", "|", ")", "]")):
                    body_end = pos
                    break
                pos = code.find("\n", pos + 1)
        owner = None
        for o_start, o_indent, o_name in reversed(owners):
            if o_start < m.start() and o_indent < indent:
                owner = o_name
                break
        functions.append(Function(file, owner, m.group(1), "private" in head.split(), params,
                                  m.start(), body_start, body_end))
    return functions


def enclosing(functions: list[Function], offset: int) -> Function | None:
    best = None
    for f in functions:
        if f.body_start <= offset < f.body_end and (best is None or f.body_start > best.body_start):
            best = f
    return best


def line_of(code: str, offset: int) -> int:
    return code.count("\n", 0, offset) + 1


@dataclass(frozen=True)
class Form:
    """A name an expression can produce: literal text, or prefix + (the value of `param`) + suffix."""
    prefix: str
    param: str | None = None
    suffix: str = ""


def resolve(expr: str, function: Function | None, code: str, at: int, depth: int = 0) -> list[Form] | None:
    """The names `expr` can produce, or None when some of it is not literal text."""
    expr = expr.strip()
    params = {p for p, _ in function.params} if function else set()
    if re.fullmatch(r"\w+", expr):
        if expr in params:
            return [Form("", expr)]
        if function and depth < 3:
            # A local `val`: its initialiser, the last one before the use.
            body = code[function.body_start:at]
            found = list(re.finditer(rf"\b(?:val|var)\s+{expr}\b(?:\s*:\s*[\w?<>]+)?\s*=", body))
            if found:
                start = function.body_start + found[-1].end()
                rest = code[start:at]
                lead = rest.lstrip()
                if lead.startswith(("when", "if")):
                    brace = code.find("{", start)
                    end = match_close(code, brace, "{", "}") + 1
                    if lead.startswith("if"):
                        # `if (…) "a" else "b"` may carry no braces: read to the end of the line.
                        end = max(end if brace != -1 and brace < at else start, code.find("\n", start))
                else:
                    end = code.find("\n", start)
                return resolve(code[start:end], function, code, start, depth + 1)
        return None
    literals = list(KOTLIN_STRING.finditer(expr))
    if not literals:
        return None
    forms: list[Form] = []
    for lit in literals:
        text = lit.group(1)
        parts = list(TEMPLATE_PART.finditer(text))
        if not parts:
            forms.append(Form(text))
            continue
        if len(parts) != 1 or (parts[0].group(1) or parts[0].group(2)) not in params:
            return None
        p = parts[0]
        forms.append(Form(text[:p.start()], p.group(1) or p.group(2), text[p.end():]))
    return forms


def argument_for(args: list[str], function: Function, param: str) -> str | None:
    """The argument expression a call passes for `param`; None when it is left at its default."""
    names = [p for p, _ in function.params]
    index = names.index(param)
    positional = []
    for a in args:
        nm = re.match(r"\s*(\w+)\s*=(?!=)", a)
        if nm and nm.group(1) in names:
            if nm.group(1) == param:
                return a[nm.end():]
        else:
            positional.append(a)
    if index < len(positional) and not positional[index].lstrip().startswith("{"):
        return positional[index]
    return None


class LazyMap(dict):
    """file → value, computed on first use (most Kotlin files never need parsing)."""

    def __init__(self, make):
        super().__init__()
        self.make = make

    def __missing__(self, file: str):
        value = self[file] = self.make(file)
        return value


def kotlin_census(files: dict[str, str]) -> Census:
    census = Census()
    codes = LazyMap(lambda file: strip_comments(files[file]))
    functions = LazyMap(lambda file: kotlin_functions(file, codes[file]))

    # (function, param) → templates applied to whatever the callers pass.
    pending: list[tuple[Function, str, str, str]] = []
    seen: set[tuple[str, int, str, str, str]] = set()

    def take(forms: list[Form] | None, site: Site, function: Function | None, wrap: tuple[str, str]) -> None:
        if forms is None:
            census.unresolved.append(site)
            return
        for form in forms:
            prefix, suffix = wrap[0] + form.prefix, form.suffix + wrap[1]
            if form.param is None:
                census.add(prefix + suffix, site)
            else:
                key = (function.file, function.start, form.param, prefix, suffix)
                if key not in seen:
                    seen.add(key)
                    pending.append((function, form.param, prefix, suffix))

    for file, raw in files.items():
        if "SwiftCore" not in raw:
            continue
        code = codes[file]
        starts = [m for m in re.finditer(r"\bSwiftCore\s*\.\s*call\s*\(", code)]
        # `SwiftCore::call` handed in as a parameter's default (a seam for tests): inside that function,
        # every call of the parameter is a call of the core. Held anywhere else, it is listed, not followed.
        for ref in re.finditer(r"\bSwiftCore\s*::\s*call\b", code):
            owner = next((f for f in functions[file] if f.start < ref.start() < f.body_start), None)
            param = next((p for p, d in owner.params if d and re.fullmatch(r"SwiftCore\s*::\s*call", d.strip())),
                         None) if owner else None
            if param is None:
                function = enclosing(functions[file], ref.start())
                census.unresolved.append(Site(file, line_of(code, ref.start()),
                                              function.name if function else None, "SwiftCore::call"))
                continue
            starts += [m for m in re.finditer(rf"(?<![\w.]){param}\s*\(", code[:owner.body_end])
                       if m.start() >= owner.body_start]
        for m in starts:
            close = match_close(code, m.end() - 1, "(", ")")
            args = split_top(code[m.end():close])
            function = enclosing(functions[file], m.start())
            census.direct_sites += 1
            site = Site(file, line_of(code, m.start()), function.name if function else None, args[0] if args else "")
            take(resolve(args[0], function, code, m.start()) if args else None, site, function, ("", ""))

    while pending:
        target, param, prefix, suffix = pending.pop()
        census.forwarders.append(f"{target.key}({param})")
        pattern_local = re.compile(rf"(?<![\w.]){target.name}\s*\(")
        pattern_owner = re.compile(rf"\b{target.owner}\s*\.\s*{target.name}\s*\(") if target.owner else None
        for file, raw in files.items():
            if target.name not in raw or (file != target.file and (target.private or not target.owner
                                                                     or target.owner not in raw)):
                continue
            code = codes[file]
            hits = []
            if file == target.file:
                hits += [m for m in pattern_local.finditer(code)
                         if not re.search(r"\bfun\s+(?:[\w.<>?]+\.)?$", code[max(0, m.start() - 40):m.start()])]
            if pattern_owner and not target.private:
                hits += list(pattern_owner.finditer(code))
            for m in hits:
                close = match_close(code, m.end() - 1, "(", ")")
                args = split_top(code[m.end():close])
                caller = enclosing(functions[file], m.start())
                if caller is target:
                    continue
                expr = argument_for(args, target, param)
                site = Site(file, line_of(code, m.start()), caller.name if caller else None,
                            expr if expr is not None else f"{target.name}(…)")
                if expr is None:
                    default = dict(target.params)[param]
                    if default is None or default.strip() == "null":
                        continue   # Left at null: the fixed branch at the site already counted.
                    expr = default
                take(resolve(expr, caller, code, m.start()), site, caller, (prefix, suffix))
    return census


# ---------------------------------------------------------------- Swift

SWIFT_STRING = re.compile(r'(?<![#\\])"((?:[^"\\\n]|\\.)*)"')


def core_cases(files: dict[str, str]) -> set[str]:
    names: set[str] = set()
    for text in files.values():
        code = strip_comments(text)
        for m in re.finditer(r"\bcase\b", code):
            i, depth, n = m.end(), 0, len(code)
            while i < n:
                c = code[i]
                if c == '"':
                    end = SWIFT_STRING.match(code, i)
                    i = end.end() if end else i + 1
                    continue
                if c in "([":
                    depth += 1
                elif c in ")]":
                    depth -= 1
                elif depth == 0 and c in ":{}=":
                    break
                elif depth == 0 and c == "\n" and not code[m.end():i].rstrip().endswith(","):
                    break
                i += 1
            for lit in SWIFT_STRING.finditer(code[m.end():i]):
                if "\\(" not in lit.group(1):
                    names.add(lit.group(1))
        for m in re.finditer(r'\bop\s*==\s*"([^"\\]*)"|"([^"\\]*)"\s*==\s*op\b', code):
            names.add(m.group(1) or m.group(2))
    return names


# ---------------------------------------------------------------- the check

def check(kotlin: dict[str, str], swift: dict[str, str], dynamic_sites: dict[str, str],
          prefix_handled: dict[str, str]) -> list[str]:
    census = kotlin_census(kotlin)
    known = core_cases(swift)
    problems = []
    for name in sorted(census.names):
        if name not in known and name not in prefix_handled:
            sites = ", ".join(f"{s.file}:{s.line}" for s in census.names[name])
            problems.append(f"no core case for `{name}` (called at {sites})")
    for name in sorted(prefix_handled):
        if name not in census.names:
            problems.append(f"PREFIX_HANDLED lists `{name}`, which no Kotlin site sends any more")
        elif name in known:
            problems.append(f"PREFIX_HANDLED lists `{name}`, which now has a case of its own; remove the entry")
    unresolved = {s.key: s for s in census.unresolved}
    for key in sorted(set(unresolved) - set(dynamic_sites)):
        problems.append(f"operation name not literal at {unresolved[key]}: spell the name out, or list "
                        f"`{key}` in DYNAMIC_SITES with why every name it can send is covered")
    for key in sorted(set(dynamic_sites) - set(unresolved)):
        problems.append(f"DYNAMIC_SITES lists `{key}`, which no longer sends a computed name; remove the entry")
    return problems


def unused_cases(kotlin: dict[str, str], swift: dict[str, str]) -> list[str]:
    """Dotted case names in the core that no Kotlin site sends (information only)."""
    sent = set(kotlin_census(kotlin).names)
    return sorted(n for n in core_cases(swift) if "." in n and " " not in n and n not in sent)


def repository_sources() -> tuple[dict[str, str], dict[str, str]]:
    kotlin = {str(p.relative_to(ROOT)): p.read_text(encoding="utf-8")
              for p in sorted(ANDROID.rglob("*.kt"))
              if "/build/" not in str(p) and "/src/" in str(p)}
    swift = {str(p.relative_to(ROOT)): p.read_text(encoding="utf-8")
             for p in sorted(CORE.glob("*.swift")) if not p.is_symlink()}
    return kotlin, swift


def main() -> int:
    kotlin, swift = repository_sources()
    census = kotlin_census(kotlin)
    known = core_cases(swift)
    sites = sum(len(v) for v in census.names.values())
    print(f"Kotlin: {census.direct_sites} SwiftCore.call sites, {len(census.forwarders)} forwarders, "
          f"{len(census.names)} distinct names at {sites} resolved sites, {len(census.unresolved)} unresolved sites")
    for s in census.unresolved:
        print(f"  unresolved: {s}")
    print(f"Core: {len(known)} case/comparison literals in {len(swift)} files")
    missing = sorted(n for n in census.names if n not in known)
    print(f"Kotlin names without a core case: {len(missing)}")
    for n in missing:
        print(f"  {n}: " + ", ".join(f"{s.file}:{s.line}" for s in census.names[n]))
    unused = unused_cases(kotlin, swift)
    print(f"Dotted core cases no Kotlin site sends (information only): {len(unused)}")
    for n in unused:
        print(f"  {n}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
