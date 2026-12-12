#!/usr/bin/env python3
"""Generates Sources/Kore/CharacterArt.swift: the one-stroke character, as SVG.

Run: python3 scripts/character-art.py
"""
import math
import pathlib
import random
import re

INK = "#141210"


def spline(pts, n=10):
    p = [pts[0]] + pts + [pts[-1]]
    out = []
    for i in range(1, len(p) - 2):
        p0, p1, p2, p3 = p[i - 1], p[i], p[i + 1], p[i + 2]
        for s in range(n):
            t = s / n
            out.append(tuple(0.5 * ((2 * p1[k]) + (-p0[k] + p2[k]) * t
                                    + (2 * p0[k] - 5 * p1[k] + 4 * p2[k] - p3[k]) * t * t
                                    + (-p0[k] + 3 * p1[k] - 3 * p2[k] + p3[k]) * t * t * t) for k in (0, 1)))
    out.append(p[-2])
    return out


def pen(segments, width=9, seed=1, amp=0.8):
    """Segments joined into one path; a break between segments is a sharp corner."""
    pts = []
    for seg in segments:
        s = spline(seg)
        pts += s if not pts else s[1:]
    r = random.Random(seed)
    a, b, c, e = (r.uniform(0, 6.28) for _ in range(4))
    dist, prev, out = 0.0, pts[0], []
    for x, y in pts:
        dist += math.hypot(x - prev[0], y - prev[1])
        prev = (x, y)
        out.append(f"{x + amp * (math.sin(dist / 11 + a) * .7 + math.sin(dist / 4.3 + b) * .3):.1f} "
                   f"{y + amp * (math.sin(dist / 13 + c) * .7 + math.sin(dist / 5.1 + e) * .3):.1f}")
    return ("path", "M" + "L".join(out), width)


def mark(pts):
    return pen([pts], 9, 7, 0.4)


def dot(x, y, r=8):
    return ("circle", (x, y, r), 0)


def arc(x, y, up=True):
    return mark([(x - 10, y), (x, y - 10 if up else y + 9), (x + 10, y)])


def face(kind, cx, cy):
    left, right, m = cx - 30, cx + 30, cy + 26
    if kind == "wait":
        return [dot(left, cy), dot(right, cy)]
    if kind == "point":
        return [dot(left - 10, cy - 6), dot(right - 10, cy - 6),
                mark([(cx - 18, m - 4), (cx - 10, m - 12), (cx - 2, m - 4), (cx - 10, m + 4), (cx - 18, m - 4)])]
    if kind == "think":
        return [dot(left + 10, cy - 12), dot(right + 10, cy - 13), mark([(cx - 4, m), (cx + 16, m - 2)])]
    if kind == "run":
        return [dot(left + 14, cy), dot(right + 14, cy), mark([(left, cy - 18), (left + 26, cy - 10)]),
                mark([(right + 2, cy - 10), (right + 28, cy - 18)])]
    if kind == "done":
        return [arc(left, cy + 4), arc(right, cy + 4), mark([(cx - 18, m - 4), (cx, m + 10), (cx + 18, m - 5)])]
    if kind == "oops":
        return [dot(left, cy + 6), dot(right, cy + 6),
                mark([(cx - 20, m + 8), (cx - 10, m), (cx, m + 9), (cx + 10, m + 1), (cx + 20, m + 7)])]
    if kind == "hide":
        return [mark([(cx - 10, cy + 34), (cx + 10, cy + 34)])]
    raise ValueError(kind)


def sitting(kind):
    """The squat shape; its base is y = 276."""
    if kind == "point":
        tip = [[(52, 208), (50, 156), (30, 104), (6, 40)], [(6, 40), (64, 88), (108, 104)]]
    elif kind == "oops":
        tip = [[(52, 208), (52, 164), (36, 148), (6, 160)], [(6, 160), (54, 130), (100, 118)]]
    elif kind == "done":
        tip = [[(52, 208), (54, 164), (58, 128), (38, 72)], [(38, 72), (80, 108), (112, 112)]]
    else:
        tip = [[(52, 208), (54, 164), (60, 138), (46, 100)], [(46, 100), (80, 120), (112, 116)]]
    across = []
    if kind == "hide":
        tip = [[(52, 194), (54, 164), (60, 138), (46, 100)]] + tip[1:]
        x, y = 52, 194
        across = [[(52, 208), (x, y)], [(x, y), (x + 30, y - 12), (150, y - 20), (222, y - 18), (232, y),
                                       (212, y + 12), (150, y + 14), (x + 28, y + 10), (x, y)]]
    start = tip[-1][-1]
    body = pen([[(54, 276), (30, 262), (52, 246), (96, 250)], [(96, 250), (66, 244), (52, 208)]] + across + tip
               + [[start, (172, 108), (228, 130), (256, 180), (246, 232), (210, 250)],
                  [(210, 250), (252, 246), (274, 260), (250, 276), (206, 272), (160, 256), (110, 258), (54, 276)]],
               seed=16)
    parts = [body] + face(kind, 152, 186 if kind == "hide" else 176)
    if kind == "think":
        parts += [dot(248, 108, 6), dot(268, 92, 8), dot(292, 76, 9)]
    if kind == "oops":
        parts.append(mark([(264, 86), (278, 110), (268, 122), (256, 110), (264, 86)]))
    if kind == "done":
        parts += [mark([(262, 88), (272, 72)]), mark([(278, 108), (296, 102)])]
    return parts


def stretch():
    """A big stretch and a yawn; its base is y = 200."""
    body = pen([[(92, 200), (80, 156), (90, 96), (58, 28)], [(58, 28), (104, 52), (142, 38)],
                [(142, 38), (192, 50), (222, 92), (232, 152), (246, 188), (282, 200)],
                [(282, 200), (200, 208), (130, 204), (92, 200)]], seed=27)
    mouth = mark([(158, 134), (170, 148), (158, 164), (146, 148), (158, 134)])
    return [body, arc(128, 108, False), arc(186, 106, False), mouth,
            mark([(248, 62), (262, 50)]), mark([(260, 82), (278, 76)])]


def asleep():
    """Spread out flat; its base is y = 200."""
    body = pen([[(60, 200), (18, 196), (26, 182), (60, 180)], [(60, 180), (62, 150), (50, 118)],
                [(50, 118), (84, 136), (120, 130)],
                [(120, 130), (190, 122), (246, 142), (268, 180), (310, 186), (324, 198), (296, 204)],
                [(296, 204), (230, 200), (150, 204), (60, 200)]], seed=25)
    return [body, arc(128, 164, False), arc(186, 164, False), dot(157, 182, 6),
            mark([(262, 108), (284, 108), (262, 128), (284, 128)]),
            mark([(294, 76), (308, 76), (294, 90), (308, 90)])]


def element(part, rim):
    kind, value, width = part[0], part[1], part[2]
    if kind == "circle":
        x, y, r = value
        edge = ' stroke="#FFFFFF" stroke-width="12"' if rim else ""
        return f'<circle cx="{x}" cy="{y}" r="{r}" fill="{"#FFFFFF" if rim else INK}"{edge}/>'
    stroke, width, fill = (("#FFFFFF", width + 14, rim) if rim else (INK, width, "none"))
    return (f'<path d="{value}" fill="{fill}" stroke="{stroke}" stroke-width="{width}" '
            'stroke-linecap="round" stroke-linejoin="round"/>')


def svg(parts, view_box, transform=""):
    # A white body and rim first, so the line reads over any screen content.
    under = "".join(element(p, "#FFFFFF" if i == 0 else "none") if p[0] == "path" else element(p, "white")
                    for i, p in enumerate(parts))
    body = under + "".join(element(p, None) for p in parts)
    if transform:
        body = f'<g transform="{transform}">{body}</g>'
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="336" height="298" viewBox="{view_box}">{body}</svg>'


SITTING = "-8 -15 336 298"
LYING = "2 -93 336 298"


def squash(sx, sy, lean=0):
    return f"rotate({lean} 150 276) translate(150 276) scale({sx} {sy}) translate(-150 -276)"


POSES = {
    "wait": svg(sitting("wait"), SITTING),
    "point": svg(sitting("point"), SITTING),
    "hide": svg(sitting("hide"), SITTING),
    "think": svg(sitting("think"), SITTING),
    "done": svg(sitting("done"), SITTING),
    "oops": svg(sitting("oops"), SITTING),
    "hopLow": svg(sitting("run"), SITTING, squash(1.08, 0.82)),
    "hopHigh": svg(sitting("run"), SITTING, "translate(0 -24) " + squash(0.9, 1.08, 9)),
    "stretch": svg(stretch(), LYING),
    "sleep": svg(asleep(), LYING),
}

if __name__ == "__main__":
    out = ["// Generated by scripts/character-art.py. Do not edit by hand.", "",
           "enum CharacterPose: String, CaseIterable {", "    case " + ", ".join(POSES), "",
           "    var svg: String {", "        switch self {"]
    for name, text in POSES.items():
        assert '"##' not in text
        out.append(f'        case .{name}: return ##"{text}"##')
    out += ["        }", "    }", "}", ""]
    root = pathlib.Path(__file__).resolve().parent.parent
    (root / "Sources/Kore/CharacterArt.swift").write_text("\n".join(out))
