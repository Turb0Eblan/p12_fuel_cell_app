"""
All inputs in one place.

Every parameter has: key, label, value, unit, source. Defaults come from the
team files (p12_matlab/*/..._init.m, the DC/DC table) and are marked
"assumption" where the app needs a value the team has not fixed.

The fuel cell section is filled from a stack preset (team stack from
FC_init.m or a commercial Horizon stack). Every value stays editable.
"""
import copy
import json
import math
import os
import re

from . import fuelcell

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FC_INIT = os.path.join(ROOT, "p12_matlab", "FC", "FC_init.m")

FC_M = "FC_init.m"
BAT_M = "Battery_init.m (hand-calc)"
DC_T = "DC/DC table (hand-calc)"
MOT_M = "Motor_init.m (hand-calc)"
ASSUMED = "assumption (editable)"
SHAPE = "shapes the trace only (no vehicle model)"
DS = "datasheet"
EST = "estimate (curve shape)"
FIT = "fitted: curve passes through the rated point"


def P(key, label, value, unit="", source=ASSUMED):
    return {"key": key, "label": label, "value": value, "unit": unit, "source": source}


# ---------------------------------------------------------------- fuel cell presets
def _read_m(path):
    """name = number; lines of a MATLAB init file -> dict (comments ignored)."""
    out = {}
    try:
        with open(path, encoding="utf-8", errors="ignore") as f:
            for line in f:
                m = re.match(r"\s*([A-Za-z_]\w*)\s*=\s*([-+]?[0-9.]+(?:[eE][-+]?\d+)?)\s*;", line)
                if m:
                    out[m.group(1)] = float(m.group(2))
    except OSError:
        pass
    return out


def _team_preset():
    m = _read_m(FC_INIT)
    src = "p12_matlab/FC/FC_init.m" if m else "FC_init.m (copy in the app)"
    g = lambda k, d: m.get(k, d)  # noqa: E731
    return dict(
        maker="Project 12 team (Simscape Fuel Cell block)",
        model=f"{int(g('N_cell', 48))}-cell PEM stack, FC.slx",
        note="Simulink run with R_load = 2.5 Ohm: 52.08 V / 20.84 A (validated 2026-10-26). "
             "Eoc / A / Ri in FC_init.m are placeholders.",
        h2_flow_ds=None,
        validated=True,
        values=dict(
            N_cell=(g("N_cell", 48), src), A_cell=(g("A_cell", 53), src),
            I_fc=(20.84, "Simulink test point"), V_rated=(52.08, "Simulink test point"),
            A_tafel=(g("A", 0.03), src + " (placeholder)"), i0=(g("i0", 0.005), src),
            R_i=(g("Ri", 0.01), src + " (placeholder)"), B_conc=(0.03, EST),
            i_lim=(g("i_lim", 74), src), p_h2=(g("pH2_supply", 3.0), src),
            stoich=(g("stoich_ratio", 3), src), U_f=(1.0, ASSUMED),
        ),
    )


def _horizon(model, cells, V, I, flow, i_lim, R_i, i0, p_h2="0.45-0.55 bar"):
    url = "fuelcellstore.com"
    return dict(
        maker="Horizon Fuel Cell Technologies",
        model=model,
        note=f"Air-cooled, self-humidified. Datasheet: {cells} cells, {V:g} V @ {I:g} A, "
             f"H2 {flow:g} L/min at max output, H2 {p_h2}. Source: {url} product page; "
             "check against the Horizon manual.",
        h2_flow_ds=flow,
        validated=False,
        values=dict(
            N_cell=(cells, DS), A_cell=(50.0, EST + ", not published"),
            I_fc=(I, DS + " rated"), V_rated=(V, DS + " rated"),
            A_tafel=(0.035, EST), i0=(i0, EST), R_i=(R_i, EST), B_conc=(0.03, EST),
            i_lim=(i_lim, EST + " (over-current protection " + ("90" if I > 50 else "42") + " A)"),
            p_h2=(0.5, DS), stoich=(2.0, EST + " (fan-fed air)"),
            # datasheet flow vs Faraday flow at the rated point (purge losses)
            U_f=(round(fuelcell.nlpm(cells, I, 1.0) / flow, 3), "datasheet flow vs Faraday"),
        ),
    )


def build_presets():
    pr = {
        "Team stack (FC_init.m)": _team_preset(),
        "Horizon H-500": _horizon("H-500", 24, 14.4, 35, 6.5, 50, 0.04, 0.01),
        "Horizon H-1000": _horizon("H-1000", 48, 28.8, 35, 13.0, 50, 0.08, 0.01),
        "Horizon H-1000 XP": _horizon("H-1000 XP", 50, 30.0, 33.5, 12.5, 50, 0.08, 0.01, "7.2-9.4 psi"),
        "Horizon H-2000": _horizon("H-2000", 48, 28.8, 70, 26.0, 100, 0.04, 0.02),
    }
    for p in pr.values():
        v = {k: x[0] for k, x in p["values"].items()}
        eoc = fuelcell.fit_eoc(v["N_cell"], v["A_tafel"], v["i0"], v["R_i"], v["B_conc"], v["i_lim"],
                               v["I_fc"], v["V_rated"])
        p["values"]["E_oc"] = (round(eoc, 4), FIT)
    return pr


FC_PRESETS = build_presets()
FC_DEFAULT = "Team stack (FC_init.m)"

FC_KEYS = ["N_cell", "A_cell", "E_oc", "A_tafel", "i0", "R_i", "B_conc", "i_lim", "I_fc", "p_h2", "stoich", "U_f"]
FC_LABELS = {
    "N_cell": ("Number of cells", "-"),
    "A_cell": ("Cell active area", "cm2"),
    "E_oc": ("Open-circuit voltage per cell (effective)", "V"),
    "A_tafel": ("Tafel slope per cell", "V"),
    "i0": ("Exchange current", "A"),
    "R_i": ("Stack ohmic resistance", "Ohm"),
    "B_conc": ("Concentration loss coefficient per cell", "V"),
    "i_lim": ("Limiting (collapse) current", "A"),
    "I_fc": ("Rated / test current", "A"),
    "p_h2": ("H2 supply pressure", "bar"),
    "stoich": ("Air stoichiometric ratio", "-"),
    "U_f": ("H2 utilisation (1 = no purge loss)", "-"),
}


def fc_section(name):
    vals = FC_PRESETS[name]["values"]
    return [P(k, FC_LABELS[k][0], vals[k][0], FC_LABELS[k][1], vals[k][1]) for k in FC_KEYS]


SECTIONS = [
    ("fc", "Fuel cell stack", fc_section(FC_DEFAULT)),
    ("h2", "Hydrogen storage", [
        P("m_tank", "Usable H2 in the tank", 100.0, "g"),
    ]),
    ("batt", "Battery pack", [
        P("V_cell", "Cell nominal voltage", 3.63, "V", BAT_M),
        P("Q_cell", "Cell capacity", 2.0, "Ah", BAT_M),
        P("R_cell", "Cell internal resistance", 0.025, "Ohm", BAT_M),
        P("I_cell_max", "Cell max continuous discharge", 15.0, "A", BAT_M),
        P("Ns", "Cells in series", 13, "-", BAT_M),
        P("Np", "Strings in parallel", 2, "-", BAT_M),
        P("SOC0", "Initial SOC", 70.0, "%", BAT_M + ", placeholder"),
        P("SOC_min", "Lowest allowed SOC", 20.0, "%"),
        P("SOC_max", "Highest allowed SOC", 90.0, "%"),
        P("R_batt_test", "Test load resistance", 1.89, "Ohm", BAT_M),
    ]),
    ("dc", "DC/DC converter (averaged model)", [
        P("eta_dc", "Efficiency", 0.95, "-", DC_T),
        P("V_bus", "DC bus voltage (proposed)", 36.0, "V", DC_T + ", to confirm"),
    ]),
    ("mot", "Motor / generator + inverter", [
        P("P_peak", "Peak traction power", 1000.0, "W", MOT_M),
        P("P_regen", "Peak regenerative power", 300.0, "W", MOT_M + ", placeholder"),
        P("eta_inv", "Inverter efficiency", 0.95, "-", MOT_M),
        P("P_aux", "Auxiliary load on the bus", 0.0, "W", "Motor_init.m has 300 W; 0 = traction only"),
    ]),
    ("ems", "Energy management (fuel cell / battery split)", [
        P("tau", "Fuel cell follows demand filtered over", 20.0, "s"),
        P("P_fc_min", "Fuel cell minimum power", 40.0, "W"),
        P("P_fc_max", "Fuel cell maximum power (0 = rated point V x I)", 0.0, "W"),
        P("ramp", "Fuel cell ramp limit", 40.0, "W/s"),
        P("k_soc", "SOC correction gain", 80.0, "W/%"),
        P("SOC_ref", "SOC target", 70.0, "%"),
    ]),
    ("cyc", "Driving cycle -> power demand", [
        P("mass", "Vehicle mass", 1200.0, "kg", SHAPE),
        P("c_rr", "Rolling resistance coefficient", 0.012, "-", SHAPE),
        P("CdA", "Drag area Cd x A", 0.65, "m2", SHAPE),
        P("rho", "Air density", 1.2, "kg/m3", SHAPE),
    ]),
]

# Manufacturer / model per component (text, editable on the Parameters page)
INFO_DEFAULT = {
    "fc": None,  # from the preset
    "batt": {"maker": "Samsung SDI", "model": "INR18650-20Q cells"},
    "dc": {"maker": "not selected", "model": "averaged buck/boost model"},
    "mot": {"maker": "not selected", "model": "mapped motor + inverter model"},
}

INT_KEYS = {"N_cell", "Ns", "Np"}
POSITIVE = {"N_cell", "A_cell", "E_oc", "A_tafel", "i0", "i_lim", "I_fc", "U_f", "m_tank", "V_cell", "Q_cell",
            "R_cell", "I_cell_max", "Ns", "Np", "V_bus", "P_peak", "tau", "mass", "R_batt_test", "eta_dc", "eta_inv"}


class Params:
    def __init__(self):
        self.fc_preset = FC_DEFAULT
        self.reset()

    def reset(self):
        self.sections = copy.deepcopy(SECTIONS)
        self._index()
        self.info = {}
        self.set_fc_preset(self.fc_preset)
        for k, v in INFO_DEFAULT.items():
            if v is not None:
                self.info[k] = dict(v)

    def _index(self):
        self.by_key = {p["key"]: p for _k, _t, ps in self.sections for p in ps}

    def set_fc_preset(self, name):
        if name not in FC_PRESETS:
            name = FC_DEFAULT
        self.fc_preset = name
        for i, (k, t, _ps) in enumerate(self.sections):
            if k == "fc":
                self.sections[i] = (k, t, fc_section(name))
        self._index()
        pr = FC_PRESETS[name]
        self.info["fc"] = {"maker": pr["maker"], "model": pr["model"]}

    @property
    def preset(self):
        return FC_PRESETS[self.fc_preset]

    def __getitem__(self, key):
        return self.by_key[key]["value"]

    def set(self, key, value):
        v = float(value)
        if key in INT_KEYS:
            v = int(round(v))
        self.by_key[key]["value"] = v

    def default(self, key):
        if key in FC_KEYS:
            return self.preset["values"][key][0]
        for _k, _t, ps in SECTIONS:
            for p in ps:
                if p["key"] == key:
                    return p["value"]
        return None

    def changed(self):
        """List of (key, label, default, value) that differ from the defaults (fuel cell: from the preset)."""
        out = []
        for _k, _t, ps in self.sections:
            for p in ps:
                d = self.default(p["key"])
                if p["value"] != d:
                    out.append((p["key"], p["label"], d, p["value"]))
        return out

    def fc_edited(self):
        return any(self[k] != self.default(k) for k in FC_KEYS)

    def is_default(self, *keys):
        return all(self[k] == self.default(k) for k in keys)

    def values(self):
        return {k: p["value"] for k, p in self.by_key.items()}

    def state(self):
        return {"fc_preset": self.fc_preset, "info": copy.deepcopy(self.info), "values": self.values()}

    def to_json(self):
        return json.dumps(self.state(), indent=1)

    def load_state(self, d):
        """Accepts the current format or a plain {key: value} dict (older files)."""
        if "values" in d or "fc_preset" in d:
            self.set_fc_preset(d.get("fc_preset", FC_DEFAULT))
            for k, v in (d.get("info") or {}).items():
                if isinstance(v, dict):
                    self.info.setdefault(k, {}).update({a: str(b) for a, b in v.items() if a in ("maker", "model")})
            vals = d.get("values", {})
        else:
            vals = d
        for k, v in vals.items():
            if k in self.by_key:
                try:
                    self.set(k, v)
                except (TypeError, ValueError):
                    pass

    def curve(self):
        return fuelcell.Curve(self["N_cell"], self["E_oc"], self["A_tafel"], self["i0"], self["R_i"], self["B_conc"],
                              self["i_lim"])

    # ---------------------------------------------------------- derived
    def derived(self):
        p = self
        cur = self.curve()
        E0 = p["Ns"] * p["V_cell"]
        R_pack = p["Ns"] * p["R_cell"] / p["Np"]
        Q_pack = p["Np"] * p["Q_cell"]
        I_batt_max = p["Np"] * p["I_cell_max"]
        I_t = E0 / (R_pack + p["R_batt_test"])
        V_fc = cur.v(p["I_fc"])
        P_fc_test = V_fc * p["I_fc"]
        P_fc_max = p["P_fc_max"] if p["P_fc_max"] > 0 else P_fc_test
        P_fc_max = min(P_fc_max, cur.p_max)
        P_dc_out = p["eta_dc"] * P_fc_test
        return dict(
            E0=E0, R_pack=R_pack, Q_pack=Q_pack, E_pack=E0 * Q_pack, I_batt_max=I_batt_max,
            I_batt_test=I_t, V_batt_test=E0 - I_t * R_pack, P_batt_test=(E0 - I_t * R_pack) * I_t,
            V_fc=V_fc, V_ocv=cur.v(0.0), P_fc_test=P_fc_test, P_fc_max=P_fc_max, P_curve_max=cur.p_max,
            I_at_pmax=cur.i_pmax, R_fc_check=V_fc / p["I_fc"] if p["I_fc"] > 0 else math.inf,
            P_dc_out=P_dc_out, I_dc_out=P_dc_out / p["V_bus"],
            dc_mode="buck" if p["V_bus"] < V_fc else "boost",
            batt_on_bus=abs(E0 - p["V_bus"]) / p["V_bus"] <= 0.10,
            h2_rated_nlpm=fuelcell.nlpm(p["N_cell"], p["I_fc"], p["U_f"]),
            curve=cur,
        )
