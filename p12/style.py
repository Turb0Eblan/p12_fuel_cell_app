"""Colours and fonts shared by the drawing and the charts (same as the HTML animation)."""
import matplotlib

PAPER = "#fcfcfa"
INK = "#16181c"
INK2 = "#5d6470"
RULE = "#d5d8de"
FC = "#1f5fbf"
BATT = "#178a4a"
DC = "#e07b14"
MOT = "#cf2f2a"
GREY = "#8a9099"
GREEN = "#2e7d32"
RED = "#c62828"

SANS = "Helvetica"
MONO = "Menlo"
SERIF = "Times New Roman"


def mix(c1, c2, t):
    """Blend two #rrggbb colours, t = 0 -> c1, t = 1 -> c2."""
    t = max(0.0, min(1.0, t))
    a = [int(c1[i:i + 2], 16) for i in (1, 3, 5)]
    b = [int(c2[i:i + 2], 16) for i in (1, 3, 5)]
    return "#" + "".join(f"{round(x + (y - x) * t):02x}" for x, y in zip(a, b))


matplotlib.rcParams.update({
    "font.size": 9, "axes.grid": True, "grid.color": "#e3e5e9", "grid.linewidth": 0.6,
    "axes.spines.top": False, "axes.spines.right": False, "figure.dpi": 100,
    "figure.facecolor": PAPER, "axes.facecolor": PAPER, "savefig.facecolor": PAPER,
    "axes.edgecolor": INK2, "axes.labelcolor": INK, "xtick.color": INK2, "ytick.color": INK2,
    "font.family": "sans-serif", "font.sans-serif": ["Helvetica", "Arial", "DejaVu Sans"],
})
