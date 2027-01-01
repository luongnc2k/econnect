"""Kiem tra do tuong phan WCAG 2.x cho bang mau cua app.

Chay: python scripts/check_contrast.py
Doc mau tu client/lib/core/theme/app_pallete.dart va theme.dart, roi kiem cac
cap chu/nen dang dung. Thoat voi ma 1 neu co cap khong dat.
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PALETTE = ROOT / "client/lib/core/theme/app_pallete.dart"


def load_palette() -> dict[str, str]:
    text = PALETTE.read_text(encoding="utf-8")
    colors: dict[str, str] = {}
    for name, value in re.findall(r"static const (?:Color )?(\w+) = Color\(0x([0-9A-Fa-f]{8})\)", text):
        colors[name] = "#" + value[2:].upper()
    colors.setdefault("whiteColor", "#FFFFFF")
    colors.setdefault("cardSurface", "#FFFFFF")
    # Aliases defined as `name = other;`
    for name, other in re.findall(r"static const (?:Color )?(\w+) = (\w+);", text):
        if other in colors:
            colors[name] = colors[other]
    return colors


STATUS = ROOT / "client/lib/core/theme/status_colors.dart"


def load_status_tones(palette: dict[str, str]) -> dict[str, dict[str, dict[str, str]]]:
    """Doc StatusColors.light/dark: {mode: {tone: {fg, container, onContainer}}}."""
    text = STATUS.read_text(encoding="utf-8")

    def color(expr: str) -> str:
        expr = expr.strip()
        m = re.fullmatch(r"Color\(0x([0-9A-Fa-f]{8})\)", expr)
        if m:
            return "#" + m.group(1)[2:].upper()
        return palette[expr.removeprefix("Pallete.")]

    modes: dict[str, dict[str, dict[str, str]]] = {}
    for mode in ("light", "dark"):
        block = text.split(f"static const {mode} = StatusColors(", 1)[1].split("\n  );", 1)[0]
        tones = {}
        for name, body in re.findall(r"(\w+): StatusTone\((.*?)\n\s*\),", block, re.S):
            fields = dict(re.findall(r"(\w+): ([^,\n]+),", body))
            tones[name] = {k: color(v) for k, v in fields.items()}
        modes[mode] = tones
    return modes


def blend(fg: str, bg: str, alpha: float) -> str:
    """Mau `fg` voi do mo `alpha` phu len nen `bg`."""
    out = "#"
    for i in (1, 3, 5):
        f, b = int(fg[i : i + 2], 16), int(bg[i : i + 2], 16)
        out += f"{round(f * alpha + b * (1 - alpha)):02X}"
    return out


def luminance(hex_color: str) -> float:
    rgb = [int(hex_color[i : i + 2], 16) / 255 for i in (1, 3, 5)]
    lin = [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in rgb]
    return 0.2126 * lin[0] + 0.7152 * lin[1] + 0.0722 * lin[2]


def ratio(a: str, b: str) -> float:
    la, lb = sorted((luminance(a), luminance(b)), reverse=True)
    return (la + 0.05) / (lb + 0.05)


def main() -> int:
    p = load_palette()
    dark_primary = p["darkPrimary"]
    dark_on_primary_container = p["darkOnPrimaryContainer"]
    # (label, foreground, background, minimum ratio)
    # 4.5 = normal text, 3.0 = large text / icons / UI borders (WCAG 1.4.3, 1.4.11)
    checks = [
        ("Light: text primary / background", p["textPrimary"], p["lightBackground"], 4.5),
        ("Light: text primary / surface", p["textPrimary"], p["whiteColor"], 4.5),
        ("Light: text secondary / surface", p["textSecondary"], p["whiteColor"], 4.5),
        ("Light: text secondary / background", p["textSecondary"], p["lightBackground"], 4.5),
        ("Light: text muted / surface", p["textMuted"], p["whiteColor"], 4.5),
        ("Light: text muted / background", p["textMuted"], p["lightBackground"], 4.5),
        ("Light: text emphasis / surface", p["textEmphasis"], p["whiteColor"], 4.5),
        ("Light: on primary / primary button", p["whiteColor"], p["primary"], 4.5),
        ("Light: primary link / surface", p["primary"], p["whiteColor"], 4.5),
        ("Light: primary / primary soft (tag)", p["primary"], p["primarySoft"], 4.5),
        ("Light: success / success soft (badge)", p["success"], p["successSoft"], 4.5),
        ("Light: warning / warning soft (badge)", p["warning"], p["warningSoft"], 4.5),
        ("Light: danger / surface", p["danger"], p["whiteColor"], 4.5),
        ("Light: white / navy (banner)", p["whiteColor"], p["navy"], 4.5),
        ("Light: banner subtitle / navy", "#C9D6E8", p["navy"], 4.5),
        ("Light: white / navy soft (chip)", p["whiteColor"], p["navySoft"], 4.5),
        ("Light: input border / surface", p["inputBorder"], p["whiteColor"], 3.0),
        ("Light: input border / background", p["inputBorder"], p["lightBackground"], 3.0),
        ("Light: icon secondary / surface", p["textSecondary"], p["whiteColor"], 3.0),
        ("Light: brand green dot / surface (decor)", p["brandGreen"], p["whiteColor"], 0),
        ("Dark: text / background", p["whiteColor"], p["backgroundColor"], 4.5),
        ("Dark: text / card", p["whiteColor"], p["cardColor"], 4.5),
        ("Dark: subtitle / card", p["subtitleText"], p["cardColor"], 4.5),
        ("Dark: subtitle / background", p["subtitleText"], p["backgroundColor"], 4.5),
        ("Dark: inactive nav / card", p["inactiveBottomBarItemColor"], p["cardColor"], 4.5),
        ("Dark: primary link / card", dark_primary, p["cardColor"], 4.5),
        ("Dark: on primary / primary button", p["backgroundColor"], dark_primary, 4.5),
        ("Dark: tag text / navy soft", dark_on_primary_container, p["navySoft"], 4.5),
        ("Dark: input border / card", p["darkInputBorder"], p["cardColor"], 3.0),
        ("Dark: white / banner (navy soft)", p["whiteColor"], p["navySoft"], 4.5),
        ("Dark: banner subtitle / navy soft", "#C9D6E8", p["navySoft"], 4.5),
        ("Dark: banner icon / icon box", p["whiteColor"], "#2A3B55", 3.0),
        ("Dark: input border / background", p["darkInputBorder"], p["backgroundColor"], 3.0),
    ]
    # Mau trang thai (StatusColors) cho ca hai che do
    surfaces = {"light": p["whiteColor"], "dark": p["cardColor"]}
    for mode, tones in load_status_tones(p).items():
        surface = surfaces[mode]
        for name, t in tones.items():
            title = f"{mode.capitalize()}: status {name}"
            checks += [
                (f"{title} fg / container (badge)", t["fg"], t["container"], 4.5),
                (f"{title} onContainer / container (doan chu)", t["onContainer"], t["container"], 4.5),
                (f"{title} fg / surface (icon, nhan)", t["fg"], surface, 4.5),
                # The thong bao chua doc: nen fg 9% phu len the, chu chinh o tren
                (
                    f"{title} text / unread card (fg 9%)",
                    p["textPrimary"] if mode == "light" else p["whiteColor"],
                    blend(t["fg"], surface, 0.09),
                    4.5,
                ),
            ]
    failed = 0
    for label, fg, bg, minimum in checks:
        r = ratio(fg, bg)
        ok = r >= minimum
        failed += 0 if ok else 1
        mark = "OK  " if ok else "FAIL"
        need = f">= {minimum}" if minimum else "decor"
        print(f"{mark} {r:5.2f}:1 ({need:>6})  {label}  [{fg} on {bg}]")
    print(f"\n{len(checks) - failed}/{len(checks)} cap dat chuan")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
