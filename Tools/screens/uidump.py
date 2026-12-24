"""Pure logic of the Android capture: reading a `uiautomator dump`, finding what scrolls, deciding when a page
has been scrolled to its end. No adb here, so every decision is unit-tested with fixture XML
(Tools/test_screens_capture.py).

Compose builds a lazy list's items only while they are on screen, so a single dump never holds a whole page: the
capture dumps, swipes and dumps again, and the union of the viewports is the page. The end is the first dump
whose texts and positions inside the scrolling container equal the previous one's.
"""
from __future__ import annotations

import re
import xml.etree.ElementTree as ET
from dataclasses import dataclass

Bounds = tuple[int, int, int, int]
_BOUNDS = re.compile(r"\[(-?\d+),(-?\d+)\]\[(-?\d+),(-?\d+)\]")


@dataclass(frozen=True)
class Node:
    text: str
    desc: str
    cls: str
    rid: str
    pkg: str
    bounds: Bounds
    scrollable: bool

    @property
    def area(self) -> int:
        l, t, r, b = self.bounds
        return max(0, r - l) * max(0, b - t)


class DumpError(ValueError):
    """The device answered without a view hierarchy (an ANR, a window that never went idle)."""


def parse_bounds(raw: str | None) -> Bounds:
    m = _BOUNDS.search(raw or "")
    if not m:
        return (0, 0, 0, 0)
    return tuple(int(v) for v in m.groups())  # type: ignore[return-value]


def parse_dump(raw: str) -> tuple[list[Node], Bounds]:
    """Nodes of a `uiautomator dump` (file or `exec-out ... /dev/tty` form, whose trailing status line is
    dropped) and the screen bounds, taken from the widest node."""
    start, end = raw.find("<hierarchy"), raw.rfind("</hierarchy>")
    if start < 0 or end < 0:
        raise DumpError("no view hierarchy in the dump: " + " ".join(raw.split())[:160])
    root = ET.fromstring(raw[start:end + len("</hierarchy>")])
    nodes = [Node(text=(n.get("text") or "").strip(), desc=(n.get("content-desc") or "").strip(),
                  cls=n.get("class") or "", rid=n.get("resource-id") or "", pkg=n.get("package") or "",
                  bounds=parse_bounds(n.get("bounds")), scrollable=n.get("scrollable") == "true")
             for n in root.iter("node")]
    if not nodes:
        raise DumpError("the view hierarchy is empty")
    widest = max(nodes, key=lambda n: n.area)
    return nodes, widest.bounds


def intersects(a: Bounds, b: Bounds) -> bool:
    return min(a[2], b[2]) > max(a[0], b[0]) and min(a[3], b[3]) > max(a[1], b[1])


def inside(inner: Bounds, outer: Bounds) -> bool:
    """Whether the centre of `inner` lies within `outer`."""
    cx, cy = (inner[0] + inner[2]) / 2, (inner[1] + inner[3]) / 2
    return outer[0] <= cx <= outer[2] and outer[1] <= cy <= outer[3]


def visible_texts(nodes: list[Node], screen: Bounds, package: str | None = None) -> list[dict]:
    """Every text and content description a person can see: on screen, with an area, from the app's own window
    when `package` is given (the status bar and the launcher are not the page)."""
    out, seen = [], set()
    for n in nodes:
        if package and n.pkg and n.pkg != package:
            continue
        if n.area == 0 or not intersects(n.bounds, screen):
            continue
        for source, value in (("text", n.text), ("desc", n.desc)):
            if not value or (source == "desc" and value == n.text):
                continue
            key = (value, n.bounds)
            if key in seen:
                continue
            seen.add(key)
            out.append({"text": value, "source": source, "bounds": list(n.bounds), "cls": n.cls.rsplit(".", 1)[-1]})
    return out


def scroll_container(nodes: list[Node], screen: Bounds, package: str | None = None,
                     min_height_share: float = 0.25) -> Bounds | None:
    """The page's scrolling container: the largest scrollable node that is taller than wide-ish and at least a
    quarter of the screen high. None when the page does not scroll (a carousel alone does not count)."""
    height = max(1, screen[3] - screen[1])
    best = None
    for n in nodes:
        if not n.scrollable or (package and n.pkg and n.pkg != package):
            continue
        l, t, r, b = n.bounds
        if (b - t) < height * min_height_share or (b - t) < (r - l) * 0.5:
            continue
        if best is None or n.area > best.area:
            best = n
    return best.bounds if best else None


def swipe_for(container: Bounds, share: float = 0.55) -> tuple[int, int, int, int]:
    """A vertical swipe that moves the content up by about `share` of the container, staying inside it, so
    successive viewports overlap and no line is skipped."""
    l, t, r, b = container
    x = (l + r) // 2
    h = b - t
    y1 = t + int(h * (0.5 + share / 2))
    y2 = t + int(h * (0.5 - share / 2))
    return x, min(y1, b - 2), x, max(y2, t + 2)


def signature(texts: list[dict], container: Bounds | None) -> tuple:
    """What a viewport shows inside the scrolling container: equal signatures mean the swipe moved nothing."""
    return tuple(sorted((t["text"], tuple(t["bounds"])) for t in texts
                        if container is None or inside(tuple(t["bounds"]), container)))


def stop_reason(previous: tuple | None, current: tuple, count: int, cap: int, container: Bounds | None) -> str | None:
    """Why scrolling ends after viewport number `count`, or None to swipe again.

    no-scroll: nothing scrolls; stable: the last swipe changed nothing (the end, or a page shorter than the
    screen); cap: the viewport limit, which the manifest records so a very long page is visible as cut."""
    if container is None:
        return "no-scroll"
    if previous is not None and previous == current:
        return "stable"
    if count >= cap:
        return "cap"
    return None
