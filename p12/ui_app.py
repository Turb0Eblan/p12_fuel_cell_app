"""Main window: pages on top, Calculate at the bottom."""
import csv
import json
import os
import traceback
import tkinter as tk
from tkinter import ttk, filedialog, messagebox

import matplotlib
matplotlib.use("TkAgg")
from matplotlib.figure import Figure  # noqa: E402
from matplotlib.backends.backend_tkagg import FigureCanvasTkAgg, NavigationToolbar2Tk  # noqa: E402

from . import style  # noqa: E402,F401  (sets matplotlib colours)
from .style import INK, INK2, FC, BATT, DC, MOT, GREEN, RED, MONO  # noqa: E402
from .params import Params, FC_PRESETS, POSITIVE, SCENARIOS  # noqa: E402
from .cycles import CYCLES, load_csv  # noqa: E402
from . import model  # noqa: E402
from .ui_anim import AnimPage  # noqa: E402

STATE_FILE = os.path.join(os.path.expanduser("~"), ".p12_powertrain_state.json")
PAGES = ("Animation", "Results", "Parameters", "Compare", "Report")


def fmt(v):
    if v is None:
        return ""
    if isinstance(v, str):
        return v
    if isinstance(v, (int,)) or (isinstance(v, float) and v.is_integer() and abs(v) >= 100):
        return f"{v:.0f}"
    a = abs(v)
    if a >= 100:
        return f"{v:.0f}"
    if a >= 10:
        return f"{v:.1f}"
    if a >= 1:
        return f"{v:.2f}"
    return f"{v:.3g}"


class App:
    def __init__(self, root):
        self.root = root
        root.title("p12_fuel_cell_app - fuel cell + battery hybrid powertrain")
        root.geometry("1360x860")
        root.minsize(1000, 640)
        self.params = Params()
        self.cycle = "FTP-75"
        self.csv_power, self.csv_name = None, ""
        self.runs = []
        self.current = None
        self.dirty = False
        self._load_state()

        ttk.Style().configure("Treeview", rowheight=20)
        top = ttk.Frame(root, padding=(6, 6, 6, 2))
        top.pack(side="top", fill="x")
        for name in PAGES:
            ttk.Button(top, text=name, command=lambda n=name: self.show(n)).pack(side="left", padx=(0, 4))
        ttk.Separator(top, orient="vertical").pack(side="left", fill="y", padx=10)
        ttk.Label(top, text="System:").pack(side="left")
        self.scen_var = tk.StringVar(value=self.params.scenario)
        ttk.OptionMenu(top, self.scen_var, self.params.scenario, *SCENARIOS,
                       command=self.change_scenario).pack(side="left", padx=(4, 12))
        ttk.Label(top, text="Driving cycle:").pack(side="left")
        self.cycle_var = tk.StringVar(value=self.cycle)
        # native pop-up menu (ttk.Combobox drop-downs hang Tk 9 on macOS)
        ttk.OptionMenu(top, self.cycle_var, self.cycle, *CYCLES, command=lambda _v: self.change_cycle()).pack(
            side="left", padx=4)
        ttk.Button(top, text="Load power CSV…", command=self.load_csv).pack(side="left", padx=4)
        self.cycle_note = ttk.Label(top, text="", foreground=INK2)
        self.cycle_note.pack(side="left", padx=8)

        bot = ttk.Frame(root, padding=(6, 2, 6, 6))
        bot.pack(side="bottom", fill="x")
        self.calc_btn = ttk.Button(bot, text="Calculate", command=self.calculate)
        self.calc_btn.pack(side="right")
        self.status = ttk.Label(bot, text="", foreground=INK2)
        self.status.pack(side="right", padx=10)

        ttk.Separator(root).pack(side="top", fill="x")
        ttk.Separator(root).pack(side="bottom", fill="x")
        self.body = ttk.Frame(root)
        self.body.pack(fill="both", expand=True)
        self.pages = {
            "Animation": AnimPage(self.body, self),
            "Results": ResultsPage(self.body, self),
            "Parameters": ParamPage(self.body, self),
            "Compare": ComparePage(self.body, self),
            "Report": ReportPage(self.body, self),
        }
        self.page = None
        root.bind("<space>", self._space)
        root.bind("<bracketleft>", lambda e: self._speed(e, -1))
        root.bind("<bracketright>", lambda e: self._speed(e, 1))
        root.protocol("WM_DELETE_WINDOW", self.on_close)
        self.calculate()
        self.show("Animation")

    # ------------------------------------------------------------ pages
    def show(self, name):
        for n, p in self.pages.items():
            if n != name and hasattr(p, "hide"):
                p.hide()
            p.frame.pack_forget()
        self.pages[name].frame.pack(fill="both", expand=True)
        self.page = name
        self.root.update_idletasks()
        self.pages[name].refresh()

    def _space(self, e):
        if self.page == "Animation" and not isinstance(e.widget, (tk.Entry, ttk.Entry)):
            self.pages["Animation"].toggle()

    def _speed(self, e, k):
        if self.page == "Animation" and not isinstance(e.widget, (tk.Entry, ttk.Entry)):
            self.pages["Animation"].speed_step(k)

    def update_note(self):
        if self.csv_power is not None and self.cycle_var.get() == "CSV":
            txt = "custom power profile: " + self.csv_name
        else:
            txt = CYCLES.get(self.cycle, "")
        self.cycle_note.configure(text=txt)

    def change_cycle(self):
        self.cycle = self.cycle_var.get()
        self.csv_power = None
        self.calculate()

    def change_scenario(self, name):
        pr = self.params
        if name == pr.scenario:
            return
        if pr.changed() and not messagebox.askyesno(
                "Change system", f"Switch to '{name}'? All values go back to that system's defaults."):
            self.scen_var.set(pr.scenario)
            return
        pr.set_scenario(name)
        self.calculate()

    def load_csv(self):
        path = filedialog.askopenfilename(title="Power profile: time [s], power [W]",
                                          filetypes=[("CSV / text", "*.csv *.txt"), ("All files", "*")])
        if not path:
            return
        try:
            self.csv_power = load_csv(path)
        except Exception as e:  # noqa: BLE001
            messagebox.showerror("Profile not loaded", f"{os.path.basename(path)}: {e}")
            return
        self.csv_name = os.path.basename(path)
        self.cycle_var.set("CSV")
        self.calculate()

    def mark_dirty(self):
        self.dirty = True
        self.status.configure(text="Parameters changed - press Calculate", foreground=RED)

    # ------------------------------------------------------------ calculation
    def calculate(self):
        try:
            r = model.run(self.params, self.cycle, self.csv_power, self.csv_name)
        except Exception as e:  # noqa: BLE001
            traceback.print_exc()
            messagebox.showerror("Calculation failed", str(e))
            return
        r.run_id = len(self.runs) + 1
        self.scen_var.set(self.params.scenario)
        self.runs.append(r)
        self.current = r
        self.dirty = False
        fails = [st for st in r.steps if st.get("status") in ("FAIL", "> limit", "check")]
        self.status.configure(text=f"Run {r.run_id}: {r.scenario}, {r.name}, {r.T} s" + (f" - {len(fails)} check(s) failed"
                                                                             if fails else " - all checks ok"),
                              foreground=RED if fails else GREEN)
        self.update_note()
        self.pages["Animation"].result_changed()
        if self.page and self.page != "Animation":
            self.pages[self.page].refresh()

    # ------------------------------------------------------------ state
    def _load_state(self):
        try:
            with open(STATE_FILE) as f:
                st = json.load(f)
            self.params.load_state(st.get("params", {}))
            if st.get("cycle") in CYCLES:
                self.cycle = st["cycle"]
        except (OSError, ValueError):
            pass

    def on_close(self):
        try:
            with open(STATE_FILE, "w") as f:
                json.dump({"params": self.params.state(), "cycle": self.cycle}, f, indent=1)
        except OSError:
            pass
        self.root.destroy()


# ================================================================ Results
class ResultsPage:
    def __init__(self, parent, app):
        self.app = app
        self.frame = ttk.Frame(parent)
        pw = ttk.PanedWindow(self.frame, orient="horizontal")
        pw.pack(fill="both", expand=True)
        left = ttk.Frame(pw, padding=4)
        self.tv = ttk.Treeview(left, columns=("value", "unit", "check"), show="tree headings")
        self.tv.heading("#0", text="Quantity")
        self.tv.heading("value", text="Value")
        self.tv.heading("unit", text="Unit")
        self.tv.heading("check", text="Check")
        self.tv.column("#0", width=300)
        self.tv.column("value", width=80, anchor="e")
        self.tv.column("unit", width=60)
        self.tv.column("check", width=110)
        self.tv.tag_configure("ok", foreground=GREEN)
        self.tv.tag_configure("fail", foreground=RED)
        self.tv.tag_configure("h", font=("Helvetica", 12, "bold"))
        sb = ttk.Scrollbar(left, command=self.tv.yview)
        self.tv.configure(yscrollcommand=sb.set)
        sb.pack(side="right", fill="y")
        self.tv.pack(fill="both", expand=True)
        pw.add(left, weight=1)
        right = ttk.Frame(pw)
        self.fig = Figure(figsize=(8, 6))
        self.canvas = FigureCanvasTkAgg(self.fig, master=right)
        NavigationToolbar2Tk(self.canvas, right).update()
        self.canvas.get_tk_widget().pack(fill="both", expand=True)
        pw.add(right, weight=2)

    def refresh(self):
        r = self.app.current
        self.tv.delete(*self.tv.get_children())
        self.fig.clear()
        if r is None:
            self.canvas.draw_idle()
            return
        for st in r.steps:
            if st.get("header"):
                self.tv.insert("", "end", text=st["title"], tags=("h",), open=True)
                continue
            parent = self.tv.get_children()[-1]
            check = st.get("status", "")
            val = fmt(st["value"]) if st["value"] is not None else ""
            tag = "ok" if check in ("ok", "validated") else "fail" if check in ("FAIL", "> limit", "needs own DC/DC",
                                                                                 "check") else ""
            self.tv.insert(parent, "end", text=st["title"], values=(val, st["unit"], check), tags=(tag,))
        axs = self.fig.subplots(4, 1, sharex=True)
        t = r.t
        a = axs[0]
        a.plot(t, r.pd, color=INK, lw=1.1, label="P_motor demand")
        a.plot(t, r.pfc, color=FC, lw=1.2, label="P_FC")
        a.plot(t, r.pb, color=BATT, lw=0.9, label="P_batt")
        a.axhline(0, color=INK2, lw=0.6)
        a.set_ylabel("Power [W]")
        a.legend(loc="upper right", ncol=3, frameon=False, fontsize=8)
        a.set_title(f"{r.name} - run {r.run_id} - {r.fc_preset}", loc="left", fontsize=10, color=INK)
        a = axs[1]
        a.plot(t, r.soc, color=BATT, lw=1.3)
        a.axhline(r.params["SOC_ref"], color=INK2, lw=0.6, ls="--")
        a.set_ylabel("SOC [%]")
        a = axs[2]
        a.plot(t, r.ifc, color=FC, lw=1, label="I_FC")
        a.plot(t, r.ib, color=BATT, lw=0.9, label="I_batt")
        a.plot(t, r.pdc / r.params["V_bus"], color=DC, lw=0.9, label="I_DC/DC out")
        a.plot(t, r.pbus / r.params["V_bus"], color=MOT, lw=0.8, label="I_bus motor")
        a.set_ylabel("Current [A]")
        a.legend(loc="upper right", ncol=4, frameon=False, fontsize=8)
        a = axs[3]
        a.plot(t, r.h2_used + r.h2, color=FC, lw=1.3, label="H2 used [g]")
        a.set_ylabel("H2 used [g]")
        a.set_xlabel("Time [s]")
        b = a.twinx()
        b.plot(t, r.h2_nlpm, color=INK2, lw=0.7, label="H2 flow [NL/min]")
        b.set_ylabel("NL/min")
        b.grid(False)
        b.spines["right"].set_visible(True)
        a.legend(loc="upper left", frameon=False, fontsize=8)
        b.legend(loc="upper right", frameon=False, fontsize=8)
        self.fig.tight_layout()
        self.canvas.draw_idle()


# ================================================================ Parameters
class ParamPage:
    INFO_LABELS = {"maker": "Manufacturer", "model": "Model"}

    def __init__(self, parent, app):
        self.app = app
        self.frame = ttk.Frame(parent, padding=4)
        bar = ttk.Frame(self.frame)
        bar.pack(side="top", fill="x", pady=(0, 2))
        ttk.Label(bar, text="Fuel cell stack:").pack(side="left")
        self.preset_var = tk.StringVar(value=app.params.fc_preset)
        ttk.OptionMenu(bar, self.preset_var, app.params.fc_preset, *FC_PRESETS,
                       command=self.choose_preset).pack(side="left", padx=4)
        ttk.Button(bar, text="Reset all", command=self.reset).pack(side="right")
        ttk.Button(bar, text="Save…", command=self.save).pack(side="right", padx=4)
        ttk.Button(bar, text="Load…", command=self.load).pack(side="right")
        self.note = ttk.Label(self.frame, text="", foreground=INK2, wraplength=1100, justify="left")
        self.note.pack(side="top", fill="x", pady=(0, 4))
        self.tv = ttk.Treeview(self.frame, columns=("value", "unit", "default", "source"), show="tree headings")
        for c, t, w in (("#0", "Parameter", 340), ("value", "Value", 220), ("unit", "Unit", 60),
                        ("default", "Default", 90), ("source", "Source", 380)):
            self.tv.heading(c, text=t, anchor="w")
            self.tv.column(c, width=w, anchor="e" if c in ("value", "default") else "w")
        self.tv.tag_configure("h", font=("Helvetica", 12, "bold"))
        self.tv.tag_configure("edited", foreground=FC)
        self.tv.tag_configure("info", foreground=INK2)
        sb = ttk.Scrollbar(self.frame, command=self.tv.yview)
        self.tv.configure(yscrollcommand=sb.set)
        sb.pack(side="right", fill="y")
        self.tv.pack(fill="both", expand=True)
        self.tv.bind("<Double-1>", self.edit)
        self.entry = None

    def refresh(self):
        self.tv.delete(*self.tv.get_children())
        pr = self.app.params
        self.preset_var.set(pr.fc_preset)
        self.note.configure(text=f"{pr.fc_preset}: {pr.preset['note']}   Double-click a value (or a manufacturer / "
                                 "model) to change it, then press Calculate. Changed values are blue; for the fuel "
                                 "cell the default is the chosen stack.")
        for key, title, ps in pr.sections:
            sec = self.tv.insert("", "end", text=title, tags=("h",), open=True)
            if key in pr.info:
                for f in ("maker", "model"):
                    self.tv.insert(sec, "end", iid=f"info:{key}:{f}", text=self.INFO_LABELS[f],
                                   values=(pr.info[key].get(f, ""), "", "", "text"), tags=("info",))
            for p in ps:
                d = pr.default(p["key"])
                self.tv.insert(sec, "end", iid=p["key"], text=p["label"],
                               values=(f"{p['value']:g}", p["unit"], f"{d:g}", p["source"]),
                               tags=("edited",) if p["value"] != d else ())

    def choose_preset(self, name):
        pr = self.app.params
        if name == pr.fc_preset and not pr.fc_edited():
            return
        if pr.fc_edited() and not messagebox.askyesno(
                "Change fuel cell stack", f"Replace the edited fuel cell values with {name}?"):
            self.preset_var.set(pr.fc_preset)
            return
        pr.set_fc_preset(name)
        self.refresh()
        self.app.mark_dirty()

    def edit(self, ev):
        iid = self.tv.identify_row(ev.y)
        pr = self.app.params
        is_info = iid.startswith("info:")
        if not iid or not (is_info or iid in pr.by_key):
            return
        x, y, w, h = self.tv.bbox(iid, "value")
        if self.entry:
            self.entry.destroy()
        e = ttk.Entry(self.tv, justify="left" if is_info else "right")
        if is_info:
            _i, comp, field = iid.split(":")
            e.insert(0, pr.info[comp].get(field, ""))
        else:
            e.insert(0, f"{pr[iid]:g}")
        e.select_range(0, "end")
        e.place(x=x, y=y, width=w, height=h)
        e.focus_set()
        self.entry = e

        def done(_e=None):
            txt = e.get().strip()
            if is_info:
                pr.info[comp][field] = txt
            else:
                txt = txt.replace(",", ".")
                try:
                    v = float(txt)
                except ValueError:
                    messagebox.showerror("Not a number", f"“{txt}” is not a number.")
                    e.focus_set()
                    return
                ok = self._valid(iid, v)
                if ok is not True:
                    messagebox.showerror("Value not accepted", ok)
                    e.focus_set()
                    return
                pr.set(iid, v)
            e.destroy()
            self.entry = None
            self.refresh()
            self.tv.selection_set(iid)
            self.tv.see(iid)
            self.app.mark_dirty()

        def cancel(_e=None):
            e.destroy()
            self.entry = None

        e.bind("<Return>", done)
        e.bind("<KP_Enter>", done)
        e.bind("<Escape>", cancel)
        e.bind("<FocusOut>", cancel)

    def _valid(self, key, v):
        pr = self.app.params
        if key in POSITIVE and v <= 0:
            return "This value must be greater than 0."
        if key in ("eta_dc", "eta_inv", "U_f") and v > 1:
            return "This value must be between 0 and 1."
        if key in ("SOC0", "SOC_min", "SOC_max", "SOC_ref") and not 0 <= v <= 100:
            return "SOC must be between 0 and 100 %."
        if key == "I_fc" and v >= pr["i_lim"]:
            return f"The rated current must be below i_lim = {pr['i_lim']:g} A."
        if key == "i_lim" and v <= pr["I_fc"]:
            return f"i_lim must be above the rated current {pr['I_fc']:g} A."
        if v < 0:
            return "Negative values are not allowed here."
        return True

    def reset(self):
        self.app.params.reset()
        self.refresh()
        self.app.mark_dirty()

    def save(self):
        path = filedialog.asksaveasfilename(defaultextension=".json", initialfile="p12_parameters.json",
                                            filetypes=[("JSON", "*.json")])
        if path:
            with open(path, "w") as f:
                f.write(self.app.params.to_json())

    def load(self):
        path = filedialog.askopenfilename(filetypes=[("JSON", "*.json")])
        if not path:
            return
        try:
            with open(path) as f:
                data = json.load(f)
            if "scenario" not in data:
                raise ValueError("saved by an older version (1 kW system only): choose the system first, "
                                 "then enter the values by hand")
            self.app.params.load_state(data)
        except (OSError, ValueError) as e:
            messagebox.showerror("Parameters not loaded", str(e))
            return
        self.refresh()
        self.app.mark_dirty()


# ================================================================ Compare
class ComparePage:
    KEYS = ["Duration s", "FC peak W", "FC energy Wh", "H2 g", "H2 NL", "H2 tank left %", "Batt I max A", "Batt I chg A", "SOC min %",
            "SOC end %", "Bus I max A", "Unmet Wh", "Not absorbed Wh"]

    def __init__(self, parent, app):
        self.app = app
        self.frame = ttk.Frame(parent, padding=4)
        bar = ttk.Frame(self.frame)
        bar.pack(side="top", fill="x", pady=(0, 4))
        ttk.Label(bar, text="Every Calculate adds a run. Select a run to open it on the other pages.",
                  foreground=INK2).pack(side="left")
        ttk.Button(bar, text="Export CSV…", command=self.export).pack(side="right")
        ttk.Button(bar, text="Clear", command=self.clear).pack(side="right", padx=4)
        ttk.Button(bar, text="Remove", command=self.remove).pack(side="right")
        cols = ["run", "profile", "stack", "edited"] + self.KEYS
        self.tv = ttk.Treeview(self.frame, columns=cols, show="headings")
        for c in cols:
            self.tv.heading(c, text={"run": "Run", "profile": "Profile", "stack": "Fuel cell",
                                     "edited": "Changed values"}.get(c, c))
            self.tv.column(c, width={"run": 40, "profile": 110, "stack": 150, "edited": 260}.get(c, 92),
                           anchor="w" if c in ("profile", "stack", "edited") else "e", stretch=c == "edited")
        self.tv.tag_configure("fail", foreground=RED)
        self.tv.tag_configure("cur", background="#e8eef8")
        sx = ttk.Scrollbar(self.frame, orient="horizontal", command=self.tv.xview)
        self.tv.configure(xscrollcommand=sx.set)
        sx.pack(side="bottom", fill="x")
        self.tv.pack(fill="both", expand=True)
        self.tv.bind("<<TreeviewSelect>>", self.select)

    def _row(self, r):
        ed = ", ".join(f"{lab.split(' (')[0]} {d:g}→{v:g}" for _k, lab, d, v in r.changed) or "defaults"
        return [r.run_id, r.name, r.fc_preset, ed] + [fmt(r.summary.get(k)) for k in self.KEYS]

    def refresh(self):
        self.tv.delete(*self.tv.get_children())
        for r in self.app.runs:
            tags = []
            if r.summary.get("Unmet Wh", 0) > 0.01:
                tags.append("fail")
            if r is self.app.current:
                tags.append("cur")
            self.tv.insert("", "end", iid=str(r.run_id), values=self._row(r), tags=tags)

    def select(self, _e):
        sel = self.tv.selection()
        if not sel:
            return
        r = next((x for x in self.app.runs if str(x.run_id) == sel[0]), None)
        if r is not None and r is not self.app.current:
            self.app.current = r
            self.app.pages["Animation"].result_changed()
            for iid in self.tv.get_children():
                self.tv.item(iid, tags=[t for t in self.tv.item(iid, "tags") if t != "cur"])
            self.tv.item(sel[0], tags=list(self.tv.item(sel[0], "tags")) + ["cur"])

    def remove(self):
        ids = set(self.tv.selection())
        self.app.runs = [r for r in self.app.runs if str(r.run_id) not in ids]
        if self.app.current not in self.app.runs:
            self.app.current = self.app.runs[-1] if self.app.runs else None
            self.app.pages["Animation"].result_changed()
        self.refresh()

    def clear(self):
        self.app.runs = [self.app.current] if self.app.current else []
        self.refresh()

    def export(self):
        path = filedialog.asksaveasfilename(defaultextension=".csv", initialfile="p12_runs.csv",
                                            filetypes=[("CSV", "*.csv")])
        if not path:
            return
        with open(path, "w", newline="") as f:
            w = csv.writer(f)
            w.writerow(["Run", "Profile", "Fuel cell", "Changed values"] + self.KEYS)
            for r in self.app.runs:
                w.writerow([r.run_id, r.name, r.fc_preset, "; ".join(f"{k}={v:g}" for k, _l, _d, v in r.changed)]
                           + [r.summary.get(k, "") for k in self.KEYS])


# ================================================================ Report
class ReportPage:
    def __init__(self, parent, app):
        self.app = app
        self.frame = ttk.Frame(parent, padding=4)
        bar = ttk.Frame(self.frame)
        bar.pack(side="top", fill="x", pady=(0, 4))
        ttk.Button(bar, text="Export time series CSV…", command=self.export_ts).pack(side="right")
        ttk.Button(bar, text="Save report TXT…", command=self.export_txt).pack(side="right", padx=4)
        self.head = ttk.Label(bar, text="", foreground=INK2)
        self.head.pack(side="left")
        t = tk.Text(self.frame, wrap="word", font=(MONO, 11), relief="flat", padx=10, pady=8,
                    background="white", foreground=INK)
        sb = ttk.Scrollbar(self.frame, command=t.yview)
        t.configure(yscrollcommand=sb.set)
        sb.pack(side="right", fill="y")
        t.pack(fill="both", expand=True)
        t.tag_configure("h", font=(MONO, 12, "bold"), spacing1=10, spacing3=4)
        t.tag_configure("f", foreground=FC)
        t.tag_configure("v", font=(MONO, 11, "bold"))
        t.tag_configure("ok", foreground=GREEN)
        t.tag_configure("fail", foreground=RED)
        t.tag_configure("note", foreground=INK2)
        self.t = t

    def lines(self, r):
        out = [f"P12 hybrid powertrain - run {r.run_id}: {r.name} - fuel cell: {r.fc_preset}"]
        if r.changed:
            out.append("Changed values: " + ", ".join(f"{lab} {d:g} -> {v:g}" for _k, lab, d, v in r.changed))
        for st in r.steps:
            if st.get("header"):
                out += ["", st["title"]]
                continue
            v = f" = {fmt(st['value'])} {st['unit']}" if st["value"] is not None else ""
            out.append(f"  {st['title']}: {st['formula']}{v}" + (f"  [{st['status']}]" if st["status"] else ""))
            if st["note"]:
                out.append(f"      {st['note']}")
        return out

    def refresh(self):
        r = self.app.current
        t = self.t
        t.configure(state="normal")
        t.delete("1.0", "end")
        if r is None:
            t.insert("end", "Nothing calculated yet. Press Calculate.\n", "note")
            t.configure(state="disabled")
            return
        self.head.configure(text=f"Run {r.run_id}: {r.name} - fuel cell: {r.fc_preset}")
        if r.changed:
            t.insert("end", "Changed values: " + ", ".join(f"{lab} {d:g} → {v:g}" for _k, lab, d, v in r.changed)
                     + "\n", "note")
        for st in r.steps:
            if st.get("header"):
                t.insert("end", st["title"] + "\n", "h")
                continue
            t.insert("end", "  " + st["title"] + "\n")
            t.insert("end", "      ")
            if st["formula"]:
                t.insert("end", st["formula"], "f")
            if st["value"] is not None:
                t.insert("end", "   =  " if st["formula"] else "", "f")
                t.insert("end", fmt(st["value"]) + (" " + st["unit"] if st["unit"] else ""), "v")
            s = st.get("status", "")
            if s:
                tag = "ok" if s in ("ok", "validated") else "fail" if s in ("FAIL", "> limit", "needs own DC/DC",
                                                                             "check") else "note"
                t.insert("end", f"   [{s}]", tag)
            t.insert("end", "\n")
            if st["note"]:
                t.insert("end", "      " + st["note"] + "\n", "note")
        t.configure(state="disabled")

    def export_txt(self):
        r = self.app.current
        if r is None:
            return
        path = filedialog.asksaveasfilename(defaultextension=".txt", initialfile=f"p12_report_run{r.run_id}.txt")
        if path:
            with open(path, "w", encoding="utf-8") as f:
                f.write("\n".join(self.lines(r)) + "\n")

    def export_ts(self):
        r = self.app.current
        if r is None:
            return
        path = filedialog.asksaveasfilename(defaultextension=".csv", initialfile=f"p12_timeseries_run{r.run_id}.csv",
                                            filetypes=[("CSV", "*.csv")])
        if not path:
            return
        cols = [("t_s", r.t), ("P_motor_W", r.pd), ("P_bus_W", r.pbus), ("P_FC_W", r.pfc), ("P_DCDC_out_W", r.pdc),
                ("P_batt_W", r.pb), ("V_FC_V", r.vfc), ("I_FC_A", r.ifc), ("I_batt_A", r.ib), ("V_batt_V", r.vb),
                ("SOC_pct", r.soc), ("H2_g_per_s", r.h2), ("H2_NL_per_min", r.h2_nlpm), ("H2_used_g", r.h2_used + r.h2),
                ("eta_FC_LHV", r.eta_fc)]
        if r.v is not None:
            cols.insert(1, ("v_kmh", r.v * 3.6))
        with open(path, "w", newline="") as f:
            w = csv.writer(f)
            w.writerow([c for c, _ in cols])
            for i in range(r.n):
                w.writerow([f"{a[i]:.6g}" for _, a in cols])


def main():
    root = tk.Tk()
    App(root)
    root.mainloop()
