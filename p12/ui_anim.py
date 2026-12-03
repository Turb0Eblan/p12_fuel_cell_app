"""Animation page: the cutaway drawing of the HTML version on a Tk canvas.

Everything is drawn in a 1600 x 900 virtual frame and scaled to the window.
"""
import math
import re
import time
import tkinter as tk
import tkinter.font as tkfont
from tkinter import ttk

from .tiles import TiledCanvas
from .params import CAR_GEAR, CAR_R_WHEEL
from .style import PAPER, INK, INK2, RULE, FC, BATT, DC, MOT, GREY, SANS, MONO, SERIF, mix

SPEEDS = [1, 2, 5, 10, 20, 30, 60, 120]
FRAME_MS = 33          # target frame time (about 30 fps)
CHUNK = 40             # chart samples per line segment item
ANCHOR = {"start": "sw", "middle": "s", "end": "se"}
MX, MY = 1342, 452          # e-motor inside the car (rear axle drive)
GY = 512                    # road
WR, WF, WY = 1272, 1500, 478  # rear / front wheel centres
CX0, CX1, CY0, CY1 = 80, 1560, 692, 850


def nice_step(span, n_max):
    """Smallest 1-2-2.5-5 step that splits span into at most n_max parts."""
    k = 10 ** math.floor(math.log10(max(span, 1e-9) / n_max))
    for m in (1, 2, 2.5, 5, 10):
        if span / (m * k) <= n_max:
            return m * k
    return 10 * k


def kw(x):
    return f"{x / 1000:.2f}"


def sg(x):
    return ("+" if x >= 0 else "−") + f"{abs(x) / 1000:.2f}"


def rot(pts, a, cx, cy):
    c, s = math.cos(math.radians(a)), math.sin(math.radians(a))
    out = []
    for x, y in pts:
        dx, dy = x - cx, y - cy
        out.append((cx + dx * c - dy * s, cy + dx * s + dy * c))
    return out


class AnimPage:
    def __init__(self, parent, app):
        self.app = app
        self.frame = ttk.Frame(parent)
        bar = ttk.Frame(self.frame, padding=(6, 4))
        bar.pack(side="bottom", fill="x")
        self.play_btn = ttk.Button(bar, text="Pause", width=7, command=self.toggle)
        self.play_btn.pack(side="left")
        ttk.Button(bar, text="Restart", command=self.restart).pack(side="left", padx=4)
        ttk.Label(bar, text="Speed:").pack(side="left", padx=(8, 2))
        # plain toggle buttons: a ttk.Combobox drop-down hangs Tk 9 on macOS while the canvas animates
        self.speed_var = tk.IntVar(value=30)
        for k in SPEEDS:
            ttk.Radiobutton(bar, text=f"{k}×", value=k, variable=self.speed_var, style="Toolbutton",
                            command=self._speed_note, takefocus=False).pack(side="left")
        self.speed_note = ttk.Label(bar, text="", foreground=INK2)
        self.speed_note.pack(side="left", padx=6)
        self.t_var = tk.DoubleVar(value=0)
        self.scale = ttk.Scale(bar, from_=0, to=100, variable=self.t_var, command=self._scrub, takefocus=False)
        self.scale.pack(side="left", fill="x", expand=True, padx=8)
        self.t_lab = ttk.Label(bar, text="", width=14, font=(MONO, 11))
        self.t_lab.pack(side="left")

        self.cv = TiledCanvas(self.frame, 4, 4, background=PAPER)
        self.cv.pack(fill="both", expand=True)
        self.cv.bind("<Configure>", lambda e: self._later_rebuild())
        self.t = 0.0
        self.playing = True
        self.active = False
        self._job = None
        self._rb = None
        self._last = None
        self.res = None
        self.fonts = {}
        self._cache = {}
        self._t_shown = None

    # ------------------------------------------------------------ control
    @property
    def speed(self):
        return float(self.speed_var.get())

    def speed_step(self, k):
        """Next / previous speed ([ and ] keys)."""
        i = SPEEDS.index(self.speed_var.get()) if self.speed_var.get() in SPEEDS else 5
        self.speed_var.set(SPEEDS[min(max(i + k, 0), len(SPEEDS) - 1)])
        self._speed_note()

    # cached item updates: Tk redraws an item even when the new value is the same
    def _cfg(self, item, **kw):
        key = (item, tuple(sorted(kw.items())))
        if self._cache.get(item) != key:
            self._cache[item] = key
            self.cv.itemconfigure(item, **kw)

    def _xy(self, item, coords):
        c = tuple(round(v, 1) for v in coords)
        k = ("xy", item)
        if self._cache.get(k) != c:
            self._cache[k] = c
            self.cv.coords(item, *c)

    def _speed_note(self):
        if self.res:
            d = self.res.T / self.speed
            self.speed_note.configure(text=f"cycle lasts {d / 60:.0f} min" if d >= 90 else f"cycle lasts {d:.0f} s")

    def toggle(self):
        self.playing = not self.playing
        self.play_btn.configure(text="Pause" if self.playing else "Play")

    def restart(self):
        self.t = 0.0
        self.fx_i, self.fx_timer = 0, 0.0

    def _scrub(self, _v):
        self.t = float(self.t_var.get())

    def refresh(self):
        self.active = True
        self.rebuild()
        if self._job is None:
            self._last = None
            self._job = self.cv.after(FRAME_MS, self._tick)

    def hide(self):
        self.active = False
        if self._job is not None:
            self.cv.after_cancel(self._job)
            self._job = None

    def result_changed(self):
        self.t = 0.0
        if self.active:
            self.rebuild()

    def _later_rebuild(self):
        if self._rb:
            self.cv.after_cancel(self._rb)
        self._rb = self.cv.after(120, self.rebuild)

    # ------------------------------------------------------------ primitives
    def X(self, x):
        return self.ox + x * self.s

    def Y(self, y):
        return self.oy + y * self.s

    def P(self, pts):
        out = []
        for x, y in pts:
            out += [self.X(x), self.Y(y)]
        return out

    def font(self, size, weight="normal", fam=SANS, slant="roman"):
        px = max(6, round(size * self.s))
        key = (fam, px, weight, slant)
        if key not in self.fonts:
            self.fonts[key] = tkfont.Font(family=fam, size=-px, weight=weight, slant=slant)
        return self.fonts[key]

    def text(self, x, y, s, size=13, anchor="start", mono=False, bold=False, fill=INK, **kw):
        f = self.font(size, "bold" if bold else "normal", MONO if mono else SANS)
        return self.cv.create_text(self.X(x), self.Y(y + 0.22 * size), text=s, anchor=ANCHOR[anchor], font=f,
                                   fill=fill, **kw)

    def line(self, pts, fill=INK, width=1.6, **kw):
        return self.cv.create_line(*self.P(pts), fill=fill, width=max(1, width * self.s), capstyle="round",
                                   joinstyle="round", **kw)

    def rect(self, x, y, w, h, fill=PAPER, outline=INK, width=1.8):
        return self.cv.create_rectangle(self.X(x), self.Y(y), self.X(x + w), self.Y(y + h), fill=fill,
                                        outline=outline, width=max(1, width * self.s) if outline else 0)

    def oval(self, cx, cy, r, fill=PAPER, outline=INK, width=1.6):
        return self.cv.create_oval(self.X(cx - r), self.Y(cy - r), self.X(cx + r), self.Y(cy + r), fill=fill,
                                   outline=outline, width=max(1, width * self.s) if outline else 0)

    def poly(self, pts, fill=PAPER, outline=INK, width=1.6):
        return self.cv.create_polygon(*self.P(pts), fill=fill, outline=outline,
                                      width=max(1, width * self.s) if outline else 0)

    def hatch(self, inside, bbox, spacing, ang, color, width=0.8):
        x0, y0, x1, y1 = bbox
        cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
        R = math.hypot(x1 - x0, y1 - y0) / 2
        dx, dy = math.cos(math.radians(ang)), math.sin(math.radians(ang))
        nx, ny = -dy, dx
        k = -R
        while k <= R:
            seg, last, t = None, None, -R
            while t <= R + 1:
                x, y = cx + nx * k + dx * t, cy + ny * k + dy * t
                if inside(x, y):
                    if seg is None:
                        seg = (x, y)
                    last = (x, y)
                elif seg is not None:
                    self.line([seg, last], color, width)
                    seg = None
                t += 1.0
            if seg is not None:
                self.line([seg, last], color, width)
            k += spacing

    @staticmethod
    def capsule_pts(x, y, w, h):
        r = h / 2
        pts = []
        for i in range(17):
            a = math.pi / 2 + math.pi * i / 16
            pts.append((x + r + r * math.cos(a), y + r + r * math.sin(a)))
        for i in range(17):
            a = -math.pi / 2 + math.pi * i / 16
            pts.append((x + w - r + r * math.cos(a), y + r + r * math.sin(a)))
        return pts

    @staticmethod
    def in_capsule(x, y, x0, y0, w, h):
        r = h / 2
        if not (y0 <= y <= y0 + h and x0 <= x <= x0 + w):
            return False
        cx = min(max(x, x0 + r), x0 + w - r)
        return (x - cx) ** 2 + (y - (y0 + r)) ** 2 <= r * r

    def callout(self, pts, lines, anchor="start"):
        self.oval(pts[0][0], pts[0][1], 2.6, fill=INK, outline="")
        self.line(pts, INK, 0.9)
        x, y = pts[-1]
        dx = -5 if anchor == "end" else 5
        for i, s in enumerate(lines):
            self.text(x + dx, y + 4 + i * 17, s, 12.5 if i else 15, anchor, mono=bool(i), bold=not i,
                      fill=INK2 if i else INK)

    # ------------------------------------------------------------ build
    def rebuild(self):
        self._rb = None
        cv = self.cv
        cv._layout()
        cv.delete("all")
        self._cache = {}
        self._t_shown = None
        w, h = max(cv.winfo_width(), 50), max(cv.winfo_height(), 50)
        self.s = min(w / 1600, h / 900)
        self.ox, self.oy = (w - 1600 * self.s) / 2, (h - 900 * self.s) / 2
        self.res = self.app.current
        if self.res is None:
            cv.create_text(w / 2, h / 2, text="Press Calculate", fill=INK2, font=(SANS, 16))
            return
        r = self.res
        self.scale.configure(to=r.T)
        self._speed_note()
        self.p, self.d = r.params, r.derived
        self.fx_i, self.fx_timer, self.fx_cur, self.mode_cur = 0, 0.0, None, None
        self.rot_a, self.h2ph, self.dropph, self.pwmph, self.wheel_a, self.road_ph = 0.0, 0.0, 0.0, 0.0, 0.0, 0.0
        self.pn = max(self.p["P_peak"], 1.0)     # power that draws a full-width wire
        self._top()
        self._gauges()
        self._wires_base()
        self._parts()
        self._wires_flow()
        self._callouts()
        self._chart()
        src = ("car scenario: Car_init.m · same system in Simulink: p12_matlab/P12_FCEV.slx" if r.car else
               "battery, DC/DC, motor from Battery_init.m / DCDC_init.m / Motor_init.m · Simulink: P12_FCEV_1kW.slx")
        self.text(800, 892, f"Project 12 — Fuel Cell + Battery Hybrid Powertrain · {r.scenario} · stack: {r.fc_preset}"
                  f" · {src}"
                  + (f"  ·  {len(r.changed)} value(s) edited" if r.changed else ""),
                  11.5, "middle", fill=INK2)
        self.update(self.t, 0.0)

    def _top(self):
        self.text(800, 32, "PROJECT 12  ·  FUEL CELL + BATTERY HYBRID POWERTRAIN", 13, "middle", bold=True, fill=INK2)
        self.fx_cap = self.text(800, 64, "", 12, "middle", bold=True)
        self.fx_items = []
        self.fx_val = self.text(800, 162, "", 18, "middle", mono=True)
        self.pill = self.cv.create_rectangle(0, 0, 0, 0, outline=INK2, width=max(1, 1.4 * self.s))
        self.mode_t = self.text(800, 200, "", 12.5, "middle", bold=True)

    def _gauge(self, cx, cy, r, vmin, vmax, major, minor, fmt, col, title, unit, marks):
        g = dict(cx=cx, cy=cy, r=r, vmin=vmin, vmax=vmax, col=col)
        self.oval(cx, cy, r + 9, PAPER, INK, 3)
        self.oval(cx, cy, r + 3, "", INK, 0.8)
        rr = r - 3
        bb = (self.X(cx - rr), self.Y(cy - rr), self.X(cx + rr), self.Y(cy + rr))
        self.cv.create_arc(*bb, start=-30, extent=240, style="arc", outline=RULE, width=max(1, 5 * self.s))
        g["prog"] = self.cv.create_arc(*bb, start=-150, extent=0, style="arc", outline=col, width=max(1, 5 * self.s))
        n = int(round((vmax - vmin) / minor))
        for i in range(n + 1):
            v = vmin + i * minor
            is_major = abs(v / major - round(v / major)) < 1e-6
            a = math.radians(150 + 240 * (v - vmin) / (vmax - vmin))
            r0 = r - (16 if is_major else 9)
            self.line([(cx + r0 * math.cos(a), cy + r0 * math.sin(a)), (cx + (r - 1) * math.cos(a),
                                                                       cy + (r - 1) * math.sin(a))],
                      INK, 2 if is_major else 1)
            if is_major:
                self.text(cx + (r - 29) * math.cos(a), cy + (r - 29) * math.sin(a) + 4, fmt(v), 12, "middle",
                          bold=True)
        for v, lab in marks:
            a = math.radians(150 + 240 * (min(max(v, vmin), vmax) - vmin) / (vmax - vmin))
            self.line([(cx + (r + 3) * math.cos(a), cy + (r + 3) * math.sin(a)),
                       (cx + (r + 15) * math.cos(a), cy + (r + 15) * math.sin(a))], col, 2.5)
            lx, ly = cx + (r + 24) * math.cos(a), cy + (r + 24) * math.sin(a)
            self.text(lx, ly + 4, lab, 10.5, "end" if lx < cx - 5 else "start" if lx > cx + 5 else "middle",
                      mono=True, fill=col)
        self.text(cx, cy - 30, title, 10.5, "middle", bold=True, fill=INK2)
        self.text(cx, cy - 16, unit, 11, "middle", fill=INK2)
        g["needle"] = self.poly([(0, 0), (1, 1), (0, 1)], col, "", 0)
        self.oval(cx, cy, 8, INK, "")
        self.oval(cx, cy, 2.5, PAPER, "")
        g["big"] = self.text(cx, cy + 50, "", 21, "middle", mono=True, bold=True)
        g["sub"] = self.text(cx, cy + 68, "", 11, "middle", mono=True, fill=INK2)
        return g

    def _gset(self, g, v, big, sub):
        cx, cy, r = g["cx"], g["cy"], g["r"]
        v = min(max(v, g["vmin"]), g["vmax"])
        a = 150 + 240 * (v - g["vmin"]) / (g["vmax"] - g["vmin"])
        a = round(a * 2) / 2          # half-degree steps: no redraw for invisible changes
        pts = rot([(cx - 16, cy - 3.2), (cx + r - 14, cy), (cx - 16, cy + 3.2)], a, cx, cy)
        self._xy(g["needle"], self.P(pts))
        if a > 150.5:
            self._cfg(g["prog"], start=-a, extent=a - 150, state="normal")
        else:
            self._cfg(g["prog"], state="hidden")
        self._cfg(g["big"], text=big)
        self._cfg(g["sub"], text=sub)

    def _gauges(self):
        pmax = self.d["P_fc_max"]
        major = max(0.2, nice_step(pmax * 1.1 / 1000, 7))
        top = max(0.4, math.ceil(pmax * 1.1 / 1000 / major - 1e-9) * major)
        dec = 1 if major < 1 else 0
        self.g_fc = self._gauge(190, 122, 90, 0, top, major, major / 4, lambda v: f"{v:.{dec}f}", FC,
                                "FUEL CELL POWER", "kW", [(pmax / 1000, f"{pmax / 1000:.2f} max")])
        self.g_soc = self._gauge(1410, 122, 90, 0, 100, 20, 5, lambda v: f"{v:.0f}", BATT, "BATTERY SOC", "%",
                                 [(self.p["SOC0"], f"start {self.p['SOC0']:g}")])

    # ------------------------------------------------------------ parts
    def _parts(self):
        p, d = self.p, self.d
        # H2 tank
        self.poly(self.capsule_pts(40, 325, 210, 120), PAPER, INK, 2.4)
        self.hatch(lambda x, y: self.in_capsule(x, y, 50, 335, 190, 100), (50, 335, 240, 435), 7, -45, FC, 1)
        self.poly(self.capsule_pts(50, 335, 190, 100), "", FC, 1)
        self.rect(124, 369, 44, 32, PAPER, "")
        self.text(146, 393, "H₂", 24, "middle", bold=True, fill=FC)
        self.rect(250, 376, 15, 18)
        self.poly([(266, 375), (266, 395), (284, 385)])
        self.poly([(302, 375), (302, 395), (284, 385)])
        self.line([(284, 385), (284, 366)])
        self.line([(276, 366), (292, 366)], INK, 2.2)
        self.line([(302, 380), (345, 380)], INK, 1.4)
        self.line([(302, 390), (345, 390)], INK, 1.4)
        self.h2dots = [self.oval(310, 385, 2.6, FC, "") for _ in range(4)]
        # tank level bar and hydrogen readout
        self.rect(50, 452, 190, 9, PAPER, FC, 1.1)
        self.tank_bar = self.rect(51, 453, 188, 7, mix(PAPER, FC, .55), "")
        self.tank_lab = self.text(245, 461, "", 10.5, mono=True, fill=FC)
        self.h2_lab = [self.text(45, 492, "", 15, bold=True, fill=FC),
                       self.text(45, 510, "", 12.5, mono=True, fill=INK2),
                       self.text(45, 527, "", 12.5, mono=True, fill=INK2),
                       self.text(45, 544, "", 12.5, mono=True, fill=INK2)]
        # fuel cell stack
        self.line([(331, 284), (619, 284)], INK, 2.2)
        self.line([(331, 486), (619, 486)], INK, 2.2)
        for x0 in (345, 585):
            self.rect(x0, 278, 20, 214, PAPER, "")
            self.hatch(lambda x, y, a=x0: a <= x <= a + 20 and 278 <= y <= 492, (x0, 278, x0 + 20, 492), 5, 45, GREY,
                       0.9)
            self.rect(x0, 278, 20, 214, "", INK, 1.8)
        for x, y in ((333, 279), (333, 481), (609, 279), (609, 481)):
            self.rect(x, y, 10, 10, INK, "")
        self.rect(365, 296, 220, 178, PAPER, INK, 1.2)
        units = int(min(max(p["N_cell"] // 2, 4), 40))
        pitch = 214 / units
        self.meas = []
        for i in range(units):
            x = 368 + i * pitch
            self.rect(x, 296, min(2.4, pitch * 0.3), 178, INK, "")
            self.meas.append(self.rect(x + min(3.1, pitch * 0.35), 300, pitch * 0.56, 170, mix(PAPER, FC, .25), ""))
        self.mea_col = None
        self.line([(420, 236), (420, 290)], INK, 1.6, arrow="last", arrowshape=self._arrow())
        self.text(428, 250, f"air (O₂) in · λ = {p['stoich']:g}", 13)
        self.line([(540, 478), (540, 510)], FC, 1.6, arrow="last", arrowshape=self._arrow())
        self.text(550, 505, "H₂O out", 13)
        self.drops = [self.poly([(0, 0), (1, 1), (0, 1)], FC, "", 0) for _ in range(3)]
        # DC/DC
        self.rect(700, 320, 180, 130, PAPER, DC, 2.2)
        self.text(708, 337, d["dc_mode"].upper(), 10.5, bold=True, fill=DC)
        def coil(x0):
            return [(x0 + 7 - 7 * math.cos(math.pi * k / 8), 352 - 7 * math.sin(math.pi * k / 8)) for k in range(9)]

        L = lambda pts: self.line(pts, DC, 1.7)  # noqa: E731
        if d["dc_mode"] == "buck":
            L([(712, 352), (724, 352)])
            L([(724, 352), (741, 341)])
            L([(744, 352), (772, 352)])
            pts = []
            for k in range(4):
                pts += coil(772 + 14 * k)
            L(pts + [(868, 352)])
            L([(733, 336), (733, 345)])
            L([(760, 352), (760, 380)])
            self.poly([(752, 394), (768, 394), (760, 380)], DC, "")
            self.line([(752, 380), (768, 380)], DC, 2)
            L([(760, 394), (760, 422)])
            nodes, self.pwm_x = 760, 782
        else:
            L([(712, 352), (722, 352)])
            pts = []
            for k in range(4):
                pts += coil(722 + 14 * k)
            L(pts + [(812, 352)])
            self.poly([(812, 344), (812, 360), (826, 352)], DC, "")
            self.line([(826, 344), (826, 360)], DC, 2)
            L([(826, 352), (868, 352)])
            L([(800, 352), (800, 376)])
            L([(800, 376), (811, 396)])
            L([(800, 398), (800, 422)])
            nodes, self.pwm_x = 800, 740
        L([(850, 352), (850, 381)])
        L([(840, 381), (860, 381)])
        L([(840, 389), (860, 389)])
        L([(850, 389), (850, 422)])
        L([(712, 422), (868, 422)])
        for x, y in ((712, 352), (712, 422), (868, 352), (868, 422), (nodes, 352), (nodes, 422)):
            self.oval(x, y, 2.4, DC, "")
        self.pwm = self.line([(0, 0), (1, 1)], DC, 1.2)
        self.text(712, 442, f"in {d['V_fc']:.0f} V", 11, mono=True, fill=DC)
        self.text(868, 442, f"out {p['V_bus']:g} V", 11, "end", mono=True, fill=DC)
        # bus
        self.cv.create_line(self.X(960), self.Y(300), self.X(960), self.Y(500), fill=INK, width=6 * self.s,
                                capstyle="projecting")
        self.oval(960, 385, 5, INK, "")
        self.text(970, 474, f"DC bus  {p['V_bus']:g} V", 15, bold=True)
        self.text(970, 491, "HV bus" if self.res.car else "proposed · to confirm", 12,
                  mono=True, fill=INK2)
        # inverter
        self.rect(1050, 355, 80, 60, PAPER, MOT, 2.2)
        self.text(1090, 376, "DC/AC", 11, "middle", bold=True, fill=MOT)
        self.line([(1066 + k, 398 - 6 * math.sin(math.pi * k / 12)) for k in range(49)], MOT, 1.6)
        self.text(1090, 345, f"inverter · η = {p['eta_inv']:g}", 12, "middle", mono=True, fill=INK2)
        self.line([(1140, 366), (1186, 366)], INK, 1.4, arrow="both", arrowshape=self._arrow())
        self.regen = self.line([(1046, 402), (1005, 428), (968, 404)], mix(PAPER, MOT, .2), 2, smooth=True,
                               arrow="last", arrowshape=self._arrow())
        self.regen_t = self.text(972, 446, "regen → battery", 12, bold=True, fill=mix(PAPER, MOT, .2))
        # car (side view, cutaway): body, e-motor + reduction gear on the rear axle, wheels, road
        self._car()
        # battery
        self.rect(810, 545, 300, 95, PAPER, BATT, 2.2)
        self.rect(952, 539, 16, 6, INK, "")
        cols, rows = int(min(p["Ns"], 20)), int(min(p["Np"], 3))
        cp, rp = 286 / cols, 88 / rows
        cw, ch = cp * 0.75, rp - 6
        self.cells = []
        for c in range(cols):
            for rr in range(rows):
                x, y = 816 + c * cp, 551 + rr * rp
                self.rect(x, y, cw, ch, PAPER, INK, 1.1)
                self.line([(x + cw * .3, y + .5), (x + cw * .7, y + .5)], INK, 2)
                self.cells.append((self.rect(x + 2, y + 2, cw - 4, ch - 4, BATT, ""), x + 2, y + 2, cw - 4, ch - 4))
        self.cell_soc = None

    def _car(self):
        body = [(1205, 480), (1199, 430), (1203, 396), (1250, 386), (1300, 340), (1420, 333), (1478, 380),
                (1548, 394), (1572, 418), (1576, 460), (1568, 480)]
        self.poly(body, PAPER, INK, 2.4)
        self.poly([(1262, 388), (1306, 349), (1356, 346), (1356, 386)], mix(PAPER, DC, .12), INK, 1.3)
        self.poly([(1364, 386), (1364, 345), (1414, 342), (1462, 384)], mix(PAPER, DC, .12), INK, 1.3)
        self.line([(1360, 392), (1360, 470)], INK, 1)                     # door line
        self.line([(1462, 392), (1466, 470)], INK, 1)
        self.rect(1548, 426, 22, 8, mix(PAPER, FC, .3), INK, 1)          # head lamp
        self.text(1300, 420, "FCEV", 10, "middle", bold=True, fill=INK2)
        # under-floor packaging (cutaway): FC stack under the bonnet, H2 tanks under the floor, battery at the rear
        self.rect(1488, 402, 52, 34, mix(PAPER, FC, .25), FC, 1.2)
        self.text(1514, 424, "FC", 10, "middle", bold=True, fill=FC)
        for x in (1388, 1428):
            self.poly(self.capsule_pts(x - 18, 452, 36, 18), mix(PAPER, FC, .2), FC, 1)
        self.text(1408, 446, "H₂", 10, "middle", bold=True, fill=FC)
        self.rect(1212, 440, 34, 22, mix(PAPER, BATT, .35), BATT, 1.1)
        self.text(1229, 455, "batt", 9.5, "middle", fill=BATT)
        for x in (WR, WF):                                              # wheel arches
            self.oval(x, WY, 40, PAPER, "")
            bb = (self.X(x - 40), self.Y(WY - 40), self.X(x + 40), self.Y(WY + 40))
            self.cv.create_arc(*bb, start=0, extent=180, style="arc", outline=INK, width=max(1, 2.2 * self.s))
        # e-motor: stator (hatched) and rotor with magnets, belt to the rear wheel = reduction gear
        self.line([(MX, MY - 13), (WR, WY - 9)], INK2, 1.3)
        self.line([(MX, MY + 13), (WR, WY + 9)], INK2, 1.3)
        self.oval(MX, MY, 24, PAPER, INK, 1.8)
        self.hatch(lambda x, y: 15 <= math.hypot(x - MX, y - MY) <= 23, (MX - 23, MY - 23, MX + 23, MY + 23), 3, 30,
                   GREY, 0.7)
        self.oval(MX, MY, 15, PAPER, INK, 1.1)
        self.magnets = [self.poly([(0, 0), (1, 1), (0, 1)], MOT if k % 2 == 0 else INK2, INK, 0.6) for k in range(4)]
        self.oval(MX, MY, 3.5, INK, "")
        # HV cable from the inverter into the car
        self.line([(1199, 385), (1218, 385), (1218, 430), (MX - 30, 430), (MX - 22, MY - 10)], MOT, 1.4)
        # wheels
        self.wheels = []
        for x in (WR, WF):
            self.oval(x, WY, 33, INK, "")
            self.oval(x, WY, 22, PAPER, INK, 1.2)
            spokes = [self.line([(x, WY), (x + 1, WY)], INK, 2.2) for _ in range(5)]
            self.oval(x, WY, 5, PAPER, INK, 1.2)
            self.wheels.append((x, spokes))
        # road
        self.line([(1180, GY), (1592, GY)], INK, 1.6)
        self.road = [self.line([(0, 0), (1, 1)], INK2, 2) for _ in range(9)]
        self.speed_t = self.text(1590, 544, "", 22, "end", mono=True, bold=True)
        self.speed_s = self.text(1590, 561, "", 11, "end", mono=True, fill=INK2)

    @staticmethod
    def _arrow():
        return (8, 9, 3.5)

    # ------------------------------------------------------------ wires
    WIRES = [("fc", (605, 385), (700, 385), FC), ("dc", (880, 385), (957, 385), DC),
             ("m1", (963, 385), (1050, 385), MOT), ("m2", (1130, 385), (1197, 385), MOT),
             ("b", (960, 503), (960, 539), BATT)]

    def _wires_base(self):
        for _k, a, b, _c in self.WIRES:
            self.line([a, b], "#e6e8ec", 10)

    def _wires_flow(self):
        self.wires = {}
        for k, a, b, c in self.WIRES:
            L = math.hypot(b[0] - a[0], b[1] - a[1])
            pool = [self.line([a, a], c, 3, state="hidden") for _ in range(int(L // 20) + 3)]
            ch = self.poly([(0, 0), (1, 1), (0, 1)], c, PAPER, 1)
            self.wires[k] = dict(a=a, b=b, L=L, c=c, pool=pool, ch=ch, ph=0.0)
        self.lab = {
            "fc": self.text(652, 368, "", 13, "middle", mono=True, bold=True, fill=FC),
            "dc": self.text(918, 368, "", 13, "middle", mono=True, bold=True, fill=DC),
            "m": self.text(1007, 368, "", 13, "middle", mono=True, bold=True, fill=MOT),
            "b": self.text(972, 527, "", 13, mono=True, bold=True, fill=BATT),
        }

    def _flow(self, w, P, dt):
        a, b, L = w["a"], w["b"], w["L"]
        on = abs(P) > 8e-3 * self.pn
        direc = 1 if P >= 0 else -1
        if on:
            w["ph"] = (w["ph"] + dt * (40 + 260 * min(abs(P) / self.pn, 1.5)) * direc) % 20
        ux, uy = (b[0] - a[0]) / L, (b[1] - a[1]) / L
        width = round(max(1, (2 + 6 * min(abs(P) / (1.1 * self.pn), 1.5)) * self.s) * 2) / 2
        col = w["c"] if on else mix(PAPER, w["c"], .3)
        for i, item in enumerate(w["pool"]):
            s0 = (i - 1) * 20 + w["ph"]
            t0, t1 = max(0, s0), min(L, s0 + 9)
            if t1 - t0 < 0.5:
                self._cfg(item, state="hidden")
                continue
            self._xy(item, (self.X(a[0] + ux * t0), self.Y(a[1] + uy * t0), self.X(a[0] + ux * t1),
                            self.Y(a[1] + uy * t1)))
            self._cfg(item, state="normal", width=width, fill=col)
        ang = math.degrees(math.atan2(uy, ux)) + (180 if direc < 0 else 0)
        mx, my = (a[0] + b[0]) / 2, (a[1] + b[1]) / 2
        self._xy(w["ch"], self.P(rot([(mx - 6, my - 6), (mx + 6, my), (mx - 6, my + 6)], ang, mx, my)))
        self._cfg(w["ch"], state="normal" if on else "hidden")

    # ------------------------------------------------------------ callouts
    def _callouts(self):
        p, d = self.p, self.d
        r = self.res
        fi = r.info["fc"]
        fc_ok = r.preset["validated"] and not r.fc_edited
        self.callout([(100, 325), (100, 282)], ["H₂ tank (cutaway)",
                                                f"supply pH₂ = {p['p_h2']:g} bar"])
        self.callout([(284, 396), (284, 572), (270, 572)], ["pressure regulator"], "end")
        self.callout([(597, 290), (625, 215)], [
            "PEM fuel cell stack · " + fi["model"],
            fi["maker"],
            f"N = {p['N_cell']} cells · A = {p['A_cell']:g} cm² · i_lim ≈ {p['i_lim']:g} A",
            f"{d['V_fc']:.1f} V / {p['I_fc']:.1f} A / {d['P_fc_test'] / 1000:.2f} kW rated  "
            + ("✓ Simulink" if fc_ok else "(edited)" if r.fc_edited else "datasheet")])
        self.callout([(378, 474), (378, 604)], ["bipolar plates + MEA", f"×{p['N_cell']}, glow = load",
                                                "exhaust: H₂O only, no CO₂"])
        self.callout([(600, 492), (600, 560), (615, 560)], ["end plate + tie rods"])
        self.callout([(706, 450), (706, 474)], [
            f"DC/DC {d['dc_mode']} · averaged model",
            f"η = {p['eta_dc']:g} · {d['V_fc']:.0f} V → {p['V_bus']:g} V",
            f"I_out ≈ {d['I_dc_out']:.1f} A · P_out ≈ {d['P_dc_out'] / 1000:.2f} kW"])
        mi = r.info.get("mot", {})
        mline = [] if mi.get("maker", "not selected") == "not selected" else [f"{mi['maker']} {mi['model']}"]
        if r.car:
            car = ["fuel cell car · Mirai class", f"m = {p['mass']:g} kg · CdA = {p['CdA']:g} m²"]
        else:
            car = ["model car · 1 kW scale", "cycle shape scaled to P_peak"]
        self.callout([(1380, 333), (1380, 262)], car)
        self.callout([(MX + 6, MY + 22), (MX + 6, 574), (1440, 574), (1440, 592)],
                     [f"e-motor + {CAR_GEAR:g}:1 gear" if r.car else "e-motor"] + ([] if r.car else mline) +
                     [f"{p['P_peak'] / 1000:g} kW · regen {p['P_regen'] / 1000:g} kW"])
        bi = r.info.get("batt", {})
        lines = [(f"battery pack {p['Ns']}S{p['Np']}P · Li-ion", True),
                 (f"{bi.get('maker', '')} {bi.get('model', '')}".strip(), False),
                 (f"E0 ≈ {d['E0']:.1f} V · R_pack = {d['R_pack'] * 1000:.1f} mΩ", False),
                 (f"Q = {d['Q_pack']:g} Ah · SOC0 = {p['SOC0']:g} %", False)]
        for i, (s, b) in enumerate(lines):
            self.text(800, 584 + i * 17, s, 15 if b else 12.5, "end", mono=not b, bold=b, fill=INK if b else INK2)
        right = [f"test: {d['V_batt_test']:.1f} V / {d['I_batt_test']:.0f} A / ≈{d['P_batt_test'] / 1000:.1f} kW",
                 "sized by size_battery.m (power-limited)" if r.car else "team cell, Battery_init.m",
                 "on the bus voltage" if d["batt_on_bus"] else f"needs own DC/DC: {d['E0']:.0f} V vs {p['V_bus']:g} V bus"]
        if p["Ns"] > 20 or p["Np"] > 3:
            right.append("drawing shows part of the cells")
        for i, s in enumerate(right):
            self.text(1122, 590 + i * 17, s, 12.5, mono=True, fill=INK2)
        self.line([(1110, 586), (1118, 586)], INK, .9)

    # ------------------------------------------------------------ chart
    def _chart(self):
        r = self.res
        pmn, pmx = min(r.pd.min(), r.pb.min()), max(r.pd.max(), r.pfc.max(), r.pb.max())
        tick = max(500, nice_step(pmx - pmn, 6))
        pad = tick / 5
        lo = min(-400, math.floor((pmn - pad) / 100) * 100)
        hi = max(1100, math.ceil((pmx + pad) / 100) * 100)
        self.lo, self.hi = lo, hi
        T = max(r.T, 1)
        cx = lambda t: CX0 + (CX1 - CX0) * t / T  # noqa: E731
        cy = lambda v: CY1 - (CY1 - CY0) * (v - lo) / (hi - lo)  # noqa: E731
        self.cx, self.cy = cx, cy
        self.line([(40, 662), (1560, 662)], RULE, 1)
        self.text(CX0, 680, "POWER DEMAND P(t)", 12.5, bold=True)
        if r.car:
            note = (f"{r.name} · {r.T} s, road-load power of the {self.p['mass']:g} kg car at the motor shaft, "
                    f"regen clipped at −{self.p['P_regen'] / 1000:g} kW (rest: friction brakes)")
        else:
            note = f"{r.name} · {r.T} s, scaled to {self.p['P_peak'] / 1000:g} kW peak, regen clipped at −{self.p['P_regen']:g} W"
        self.text(CX0 + 150, 680, note, 11.5, mono=True, fill=INK2)
        f = self.font(11.5, fam=MONO)
        x = CX1
        for s, c in (("P_batt", BATT), ("P_FC", FC), ("P_motor demand", INK)):
            self.text(x, 680, s, 11.5, "end", mono=True)
            wdt = f.measure(s) / self.s
            self.line([(x - wdt - 30, 676), (x - wdt - 8, 676)], c, 2.4)
            x -= wdt + 52
        ticks = sorted(set([0] + [k * tick for k in range(int(lo // tick), int(hi // tick) + 1)]
                           + ([] if r.car else [-self.p["P_regen"]])))
        unit_kw = tick >= 1000
        for v in ticks:
            if not lo <= v <= hi:
                continue
            self.line([(CX0, cy(v)), (CX1, cy(v))], INK2 if v == 0 else RULE, 1 if v == 0 else .7)
            lab = f"{v / 1000:g}" if unit_kw else f"{v:.0f}"
            unit = " kW" if unit_kw else " W"
            self.text(CX0 - 8, cy(v) + 4, lab.replace("-", "−") + (unit if v == max(ticks) else ""), 11, "end",
                      mono=True, fill=INK2)
        step = 200 if T > 900 else 100 if T > 400 else 50
        for t in range(0, int(T) + 1, step):
            self.text(cx(t), 866, f"{t} s", 11, "middle", mono=True, fill=INK2)
        if r.v is not None and r.cycle in ("FTP-75", "UDDS"):
            phases = [(0, 505, "bag 1 · cold transient"), (505, 1369, "bag 2 · stabilized")]
            if r.cycle == "FTP-75":
                phases.append((1369, 1874, "bag 3 · hot transient"))
            for a, b, s in phases:
                if a:
                    self.line([(cx(a), CY0), (cx(a), CY1)], INK2, .8, dash=(4, 4))
                self.text(cx((a + b) / 2), 704, s, 11, "middle", mono=True, fill=INK2)
        # The chart is cut into short line items. Each frame only the "head" item (< CHUNK points) changes;
        # finished pieces are switched on once. Tk then redraws a small area instead of 3 x 1900-point lines.
        stepi = max(1, -(-r.n // 1000))
        idx = list(range(0, r.n, stepi))
        self.idx = idx
        self.stepi = stepi
        nch = -(-(len(idx) - 1) // CHUNK)
        self.series = {}
        base = self.Y(cy(0))
        self.area_base = base
        self.area_chunks = []
        self.chunks = {}
        fill = mix(PAPER, FC, .12)
        for key, col, wdt in (("pb", BATT, 1.3), ("pfc", FC, 1.6), ("pd", INK, 1.8)):
            arr = getattr(r, key)
            pts = self.P([(cx(i), cy(arr[i])) for i in idx])
            self.series[key] = (pts, col, wdt)
            for c in range(nch):
                seg = pts[2 * c * CHUNK: 2 * ((c + 1) * CHUNK + 1)]
                if len(seg) >= 4:
                    self.cv.create_line(*seg, fill="#cfd2d8", width=max(1, wdt * self.s))
        pts = self.series["pfc"][0]
        for c in range(nch):
            seg = pts[2 * c * CHUNK: 2 * ((c + 1) * CHUNK + 1)]
            if len(seg) >= 4:
                self.area_chunks.append(self.cv.create_polygon(seg[0], base, *seg, seg[-2], base, fill=fill,
                                                               outline="", state="hidden"))
        self.area_head = self.cv.create_polygon(0, 0, 1, 1, 0, 1, fill=fill, outline="")
        for key, (pts, col, wdt) in self.series.items():
            items = []
            for c in range(nch):
                seg = pts[2 * c * CHUNK: 2 * ((c + 1) * CHUNK + 1)]
                if len(seg) >= 4:
                    items.append(self.cv.create_line(*seg, fill=col, width=max(1, wdt * self.s), state="hidden"))
            head = self.cv.create_line(pts[0], pts[1], pts[0], pts[1], fill=col, width=max(1, wdt * self.s))
            self.chunks[key] = (items, head)
        self.full_shown = 0
        self.runner = self.line([(0, CY0 - 4), (0, CY1 + 4)], INK, 1.3)
        self.dot_fc = self.oval(0, 0, 3.6, FC, PAPER, 1)
        self.dot = self.oval(0, 0, 4.6, INK, PAPER, 1.2)
        self.run_box = self.rect(0, 855, 76, 16, INK, "")
        self.run_lab = self.text(0, 867, "", 11.5, "middle", mono=True, bold=True, fill=PAPER)

    # ------------------------------------------------------------ formulas
    def formulas(self, s):
        p = self.p
        vb = p["V_bus"]
        return {
            "mot": ("MOTOR DRAW FROM THE BUS", MOT, "P_{bus} = P_{mot} / η_{inv}",
                    f"{kw(s['pd'])} kW / {p['eta_inv']:g} = {kw(s['pmel'])} kW   →   I = {s['pbus'] / vb:.1f} A at {vb:g} V"),
            "fc": ("FUEL CELL OUTPUT · POLARISATION CURVE", FC, "P_{FC} = V_{FC}(I) × I_{FC}",
                   f"{s['vfc']:.1f} V × {s['ifc']:.1f} A = {kw(s['pfc'])} kW   ·   rated {self.d['V_fc']:.1f} V × "
                   f"{p['I_fc']:.1f} A = {self.d['P_fc_test'] / 1000:.2f} kW"),
            "h2": ("HYDROGEN CONSUMPTION · FARADAY'S LAW", FC, "ṁ_{H2} = N · I_{FC} / (2F · U_{f}) · M_{H2}",
                   f"{p['N_cell']} × {s['ifc']:.1f} A / (2 × 96485 × {p['U_f']:g}) × 2.016 = "
                   f"{s['h2'] * 1000:.1f} mg/s   ·   {s['h2_nlpm']:.2f} NL/min"),
            "dc": (f"DC/DC {self.d['dc_mode'].upper()} CONVERTER", DC, "P_{out} = η · P_{FC}",
                   f"{p['eta_dc']:g} × {kw(s['pfc'])} kW = {kw(s['pdc'])} kW   →   I_out = {s['pdc'] / vb:.1f} A at {vb:g} V"),
            "batt": ("BATTERY COVERS THE DIFFERENCE", BATT, "P_{batt} = P_{mot} / η_{inv} − η · P_{FC}",
                     f"{kw(s['pbus'])} − {kw(s['pdc'])} = {sg(s['pb'])} kW   ({'discharge' if s['pb'] >= 0 else 'charge'})"),
            "bv": ("BATTERY TERMINAL VOLTAGE · RINT MODEL", BATT, "V_{batt} = E_{0} − I · R_{pack}",
                   f"{self.d['E0']:.1f} V − ({s['ib']:.1f} A × {self.d['R_pack']:.4g} Ω) = {s['vb']:.1f} V"),
            "soc": ("STATE OF CHARGE", BATT, "SOC = SOC_{0} − ∫ I dt / Q",
                    f"{p['SOC0']:g} % − {p['SOC0'] - s['soc']:.2f} % = {s['soc']:.2f} %   (Q = {self.d['Q_pack']:g} Ah)"),
            "regen": ("REGENERATIVE BRAKING → BATTERY", MOT, "P_{regen} = η_{inv} · P_{brake}",
                      f"{p['eta_inv']:g} × {kw(-s['pd'])} kW = {kw(-s['pmel'])} kW back to the bus   "
                      f"(limit {p['P_regen'] / 1000:.2f} kW)"),
        }

    def _show_fx(self, key, F):
        if key == self.fx_cur:
            return
        self.fx_cur = key
        cap, col, f, _v = F[key]
        self.cv.itemconfigure(self.fx_cap, text=cap, fill=col)
        for it in self.fx_items:
            self.cv.delete(it)
        self.fx_items = []
        base = self.font(56, fam=SERIF, slant="italic")
        sub = self.font(56 * 0.6, fam=SERIF, slant="italic")
        parts = [(t[2:-1], True) if t.startswith("_{") else (t, False) for t in re.split(r"(_\{[^}]*\})", f) if t]
        total = sum((sub if sb else base).measure(t) for t, sb in parts)
        x = self.X(800) - total / 2
        y = self.Y(124 + 0.22 * 56)
        for t, sb in parts:
            fo = sub if sb else base
            self.fx_items.append(self.cv.create_text(x, y + (0.2 * 56 * self.s if sb else 0), text=t, anchor="sw",
                                                     font=fo, fill=INK))
            x += fo.measure(t)

    def _mode(self, s):
        if s["pd"] < -10:
            m, c = "REGEN BRAKING · MOTOR → BATTERY", MOT
        elif abs(s["pd"]) <= 10:
            m, c = ("STANDSTILL · FC RECHARGES BATTERY" if s["pb"] < -10 else "STANDSTILL"), INK2
        elif s["pb"] > 20:
            m, c = "TRACTION · FUEL CELL + BATTERY ASSIST", BATT
        elif s["pb"] < -20:
            m, c = "TRACTION · FC CARRIES LOAD, SURPLUS CHARGES BATTERY", FC
        else:
            m, c = "TRACTION · FUEL CELL ONLY", FC
        if s["unmet"] > 1:
            m, c = "DEMAND NOT MET · BATTERY AT ITS LIMIT", MOT
        if m == self.mode_cur:
            return
        self.mode_cur = m
        self.cv.itemconfigure(self.mode_t, text=m, fill=c)
        wdt = self.font(12.5, "bold").measure(m) + 36 * self.s
        self.cv.coords(self.pill, self.X(800) - wdt / 2, self.Y(182), self.X(800) + wdt / 2, self.Y(208))
        self.cv.itemconfigure(self.pill, outline=c)

    # ------------------------------------------------------------ frame
    def sample(self, t):
        r = self.res
        i = int(min(max(math.floor(t), 0), r.n - 2))
        f = min(max(t - i, 0), 1)
        out = {}
        for k in ("pd", "pmel", "pbus", "pfc", "pdc", "pb", "ib", "vb", "soc", "ifc", "vfc", "h2", "h2_nlpm",
                  "h2_used", "eta_fc", "unmet"):
            a = getattr(r, k)
            out[k] = a[i] + (a[i + 1] - a[i]) * f
        out["w"] = abs(out["pd"])
        if r.v is not None:
            out["v"] = r.v[i] + (r.v[i + 1] - r.v[i]) * f
        else:
            out["v"] = 30 * min(abs(out["pd"]) / self.pn, 1)      # CSV power: no speed, show something
        return out

    def _tick(self):
        now = time.perf_counter()
        dt = 0.0 if self._last is None else min(0.1, now - self._last)
        self._last = now
        if self.res is not None and self.playing:
            self.t += dt * self.speed
            if self.t >= self.res.T:
                self.t = 0.0
        if self.res is not None and self._rb is None:
            try:
                self.update(self.t, dt if self.playing else 0.0)
            except tk.TclError:
                pass
        # wait what is left of the frame, but always leave time for clicks and redraws
        spent = (time.perf_counter() - now) * 1000
        self._job = self.cv.after(max(10, int(FRAME_MS - spent)), self._tick) if self.active else None

    def update(self, t, dt):
        if self.res is None:
            return
        s = self.sample(t)
        d, p, cv = self.d, self.p, self.cv
        lf = min(max(s["pfc"] / d["P_fc_max"], 0), 1)
        # -- left gauge
        self._gset(self.g_fc, s["pfc"] / 1000, f"{kw(s['pfc'])} kW", f"{s['ifc']:.1f} A at {s['vfc']:.1f} V")
        # -- right gauge
        self._gset(self.g_soc, s["soc"], f"{s['soc']:.1f} %",
                   f"I_batt {'+' if s['ib'] >= 0 else '−'}{abs(s['ib']):.1f} A")
        # -- hydrogen tank, regulator, readout
        used = s["h2_used"]
        left = min(max(1 - used / p["m_tank"], 0), 1)
        self._xy(self.tank_bar, (self.X(51), self.Y(453), self.X(51 + 188 * left), self.Y(460)))
        self._cfg(self.tank_lab, text=f"{left * 100:.1f} %")
        self._cfg(self.h2_lab[0], text=f"H₂ used {used:.2f} g")
        self._cfg(self.h2_lab[1], text=f"{s['h2'] * 1000:5.1f} mg/s · {s['h2_nlpm']:.2f} NL/min")
        self._cfg(self.h2_lab[2], text=f"η_FC = {s['eta_fc'] * 100:.0f} % (LHV)" if s["ifc"] > 0.05 else "η_FC = - (idle)")
        self._cfg(self.h2_lab[3], text=f"tank {p['m_tank']:g} g · {self.res.summary['H2 NL']:.1f} NL/cycle")
        self.h2ph = (self.h2ph + dt * (10 + 70 * lf)) % 43
        for i, it in enumerate(self.h2dots):
            x = 302 + (self.h2ph + i * 10.75) % 43
            self._xy(it, (self.X(x - 2.6), self.Y(382.4), self.X(x + 2.6), self.Y(387.6)))
        # -- stack
        col = mix(PAPER, FC, .15 + .8 * round(lf, 2))
        if col != self.mea_col:
            self.mea_col = col
            for m in self.meas:
                self._cfg(m, fill=col)
        self.dropph = (self.dropph + dt * (8 + 50 * lf)) % 45
        for i, it in enumerate(self.drops):
            y = 518 + (self.dropph + i * 15) % 45
            self._xy(it, self.P([(540, y - 5), (544, y + 1), (540, y + 4), (536, y + 1)]))
            self._cfg(it, state="normal" if lf > .05 and (self.dropph + i * 15) % 45 < 34 else "hidden")
        self._flow(self.wires["fc"], s["pfc"], dt)
        self._cfg(self.lab["fc"], text=f"{kw(s['pfc'])} kW")
        # -- DC/DC, bus, inverter, battery
        self._flow(self.wires["dc"], s["pdc"], dt)
        self._flow(self.wires["m1"], s["pbus"], dt)
        self._flow(self.wires["b"], -s["pb"], dt)
        self._cfg(self.lab["dc"], text=f"{kw(s['pdc'])} kW")
        self._cfg(self.lab["m"], text=f"{'−' if s['pbus'] < 0 else ''}{abs(s['pbus']) / 1000:.2f} kW")
        self._cfg(self.lab["b"], text=f"{sg(s['pb'])} kW "
                  + ("▲ discharge" if s["pb"] > 8 else "▼ charge" if s["pb"] < -8 else ""))
        self.pwmph = (self.pwmph + dt * (60 if s["pfc"] > 8 else 0)) % 16
        pts = [(self.pwm_x + x, 406 if (x + self.pwmph) % 16 < 8 else 414) for x in range(0, 49, 2)]
        self._xy(self.pwm, self.P(pts))
        rg = s["pd"] < -10
        self._cfg(self.regen, fill=MOT if rg else mix(PAPER, MOT, .2))
        self._cfg(self.regen_t, fill=MOT if rg else mix(PAPER, MOT, .2))
        soc_r = round(s["soc"], 1)
        if soc_r != self.cell_soc:
            self.cell_soc = soc_r
            f = min(max(s["soc"] / 100, 0), 1)
            for it, x, y, w, h in self.cells:
                cv.coords(it, self.X(x), self.Y(y + h * (1 - f)), self.X(x + w), self.Y(y + h))
        # -- car: motor, wheels, road
        self._flow(self.wires["m2"], s["pbus"], dt)
        v = s["v"]
        self.rot_a = (self.rot_a + dt * min(v, 50) * 60) % 360           # rotor, visual speed
        for k, it in enumerate(self.magnets):
            self._xy(it, self.P(rot([(MX + 9, MY - 4), (MX + 14, MY - 4), (MX + 14, MY + 4), (MX + 9, MY + 4)],
                                    self.rot_a + k * 90, MX, MY)))
        self.wheel_a = (self.wheel_a + dt * min(v, 50) * 22) % 72
        for x, spokes in self.wheels:
            for k, it in enumerate(spokes):
                ar = math.radians(self.wheel_a + k * 72)
                self._xy(it, self.P([(x + 5 * math.cos(ar), WY + 5 * math.sin(ar)),
                                     (x + 21 * math.cos(ar), WY + 21 * math.sin(ar))]))
        self.road_ph = (self.road_ph + dt * min(v, 50) * 14) % 46
        for k, it in enumerate(self.road):
            x0 = 1592 - ((k * 46 + self.road_ph) % (46 * len(self.road)))
            x1 = x0 - 20
            if x0 < 1180 or x1 > 1592:
                self._cfg(it, state="hidden")
                continue
            self._xy(it, self.P([(max(x1, 1180), GY + 8), (min(x0, 1592), GY + 8)]))
            self._cfg(it, state="normal")
        if self.res.v is not None:
            rpm_w = v / CAR_R_WHEEL * 60 / (2 * math.pi)
            self._cfg(self.speed_t, text=f"{v * 3.6:5.1f} km/h")
            self._cfg(self.speed_s, text=f"wheel {rpm_w:4.0f} rpm · motor {rpm_w * CAR_GEAR:5.0f} rpm"
                      if self.res.car else "cycle speed (power scaled to 1 kW)")
        else:
            self._cfg(self.speed_t, text="")
            self._cfg(self.speed_s, text="CSV power profile: no speed")
        # chart
        r = self.res
        x = self.cx(t)
        k = max(1, min(len(self.idx) - 1, int(t / self.stepi)))
        full = k // CHUNK
        if full != self.full_shown:
            lo, hi = sorted((full, self.full_shown))
            st = "normal" if full > self.full_shown else "hidden"
            for items, _h in self.chunks.values():
                for it in items[lo:hi]:
                    cv.itemconfigure(it, state=st)
            for it in self.area_chunks[lo:hi]:
                cv.itemconfigure(it, state=st)
            self.full_shown = full
        a0 = 2 * full * CHUNK
        for key, (pts, col, wdt) in self.series.items():
            seg = pts[a0: 2 * (k + 1)]
            if len(seg) < 4:
                seg = seg + seg
            self._xy(self.chunks[key][1], seg)
        fc = self.series["pfc"][0][a0: 2 * (k + 1)]
        if len(fc) < 4:
            fc = fc + fc
        self._xy(self.area_head, [fc[0], self.area_base, *fc, fc[-2], self.area_base])
        self._xy(self.runner, (self.X(x), self.Y(CY0 - 4), self.X(x), self.Y(CY1 + 4)))
        for it, v, rr in ((self.dot, s["pd"], 4.6), (self.dot_fc, s["pfc"], 3.6)):
            yy = self.cy(v)
            self._xy(it, (self.X(x - rr), self.Y(yy - rr), self.X(x + rr), self.Y(yy + rr)))
        bx = min(max(x, CX0 + 38), CX1 - 38)
        self._xy(self.run_box, (self.X(bx - 38), self.Y(855), self.X(bx + 38), self.Y(871)))
        self._xy(self.run_lab, (self.X(bx), self.Y(867 + 0.22 * 11.5)))
        self._cfg(self.run_lab, text=f"t = {t:.0f} s")
        # formula + mode
        F = self.formulas(s)
        self.fx_timer += dt
        if s["pd"] < -10:
            key = "regen"
        else:
            order = ["mot", "fc", "h2", "dc", "batt", "bv", "soc"]
            if self.fx_timer > 4.5:
                self.fx_timer = 0.0
                self.fx_i = (self.fx_i + 1) % len(order)
            key = order[self.fx_i]
        self._show_fx(key, F)
        self._cfg(self.fx_val, text=F[self.fx_cur][3])
        self._mode(s)
        ts = int(t)
        if ts != self._t_shown:          # the slider and label only change once per simulated second
            self._t_shown = ts
            self.t_var.set(ts)
            self.t_lab.configure(text=f"{ts:5d} / {r.T} s")
