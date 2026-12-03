"""Driving cycles: EPA speed schedules (profiles/*.txt) or a user CSV of power."""
import os

import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PROFILE_DIR = os.path.join(ROOT, "profiles")
MPH = 1.609344 / 3.6

CYCLES = {
    "FTP-75": "UDDS + first 505 s repeated (hot start, 10-min soak omitted)",
    "UDDS": "Urban Dynamometer Driving Schedule (uddscol.txt)",
    "HWFET": "Highway Fuel Economy Test (hwycol.txt)",
    "US06": "US06 aggressive driving (us06col.txt)",
}


def _read_epa(name):
    path = os.path.join(PROFILE_DIR, name)
    out = []
    with open(path, encoding="latin-1") as f:
        for line in f:
            parts = line.replace('"', "").split()
            if len(parts) >= 2:
                try:
                    out.append((float(parts[0]), float(parts[1])))
                except ValueError:
                    continue
    arr = np.array(out)
    return arr[:, 1] * MPH


def speed(name):
    """Speed in m/s, one value per second."""
    if name == "FTP-75":
        u = _read_epa("uddscol.txt")
        return np.concatenate([u, u[1:506]])
    return _read_epa({"UDDS": "uddscol.txt", "HWFET": "hwycol.txt", "US06": "us06col.txt"}[name])


def power_from_speed(v, prm):
    """Traction power at the wheel from speed with a simple road-load model (W)."""
    a = np.gradient(v)
    return prm["mass"] * a * v + prm["c_rr"] * prm["mass"] * 9.81 * v + 0.5 * prm["rho"] * prm["CdA"] * v ** 3


def scale(p, prm, wheel=True):
    """Power at the motor shaft.
    Car: the real road-load power through the gearbox (no scaling).
    1 kW lab system: the cycle shape scaled to the motor peak.
    Regeneration is clipped at the motor regen limit (the rest goes to the friction brakes)."""
    p = np.asarray(p, float)
    if getattr(prm, "is_car", False):
        if wheel:
            g = prm["eta_gear"]
            p = np.where(p >= 0, p / g, p * g)
    else:
        mx = p.max()
        if mx > 0:
            p = p * prm["P_peak"] / mx
    return np.clip(p, -prm["P_regen"], prm["P_peak"])


def load_csv(path):
    """CSV/TXT with time [s], power [W] (or a single power column, 1 s step).
    Returns power resampled to 1 s."""
    rows = []
    with open(path, encoding="utf-8", errors="ignore") as f:
        for line in f:
            parts = [x for x in line.replace(";", ",").replace("\t", ",").replace(" ", ",").split(",") if x]
            try:
                rows.append([float(x) for x in parts])
            except ValueError:
                continue
    rows = [r for r in rows if r]
    if len(rows) < 10:
        raise ValueError("fewer than 10 numeric rows (expected: time [s], power [W])")
    if len(rows[0]) >= 2:
        a = np.array([r[:2] for r in rows if len(r) >= 2])
        a = a[np.argsort(a[:, 0])]
        t = a[:, 0] - a[0, 0]
        grid = np.arange(0, int(t[-1]) + 1)
        return np.interp(grid, t, a[:, 1])
    return np.array([r[0] for r in rows])
