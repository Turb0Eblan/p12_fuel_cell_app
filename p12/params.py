"""
All inputs in one place.

Every parameter has: key, label, value, unit, source. Defaults come from the
team files (FC_init.m, Battery_init.m, Motor_init.m, the DC/DC table) and are
marked "assumption" where the app needs a value the team has not fixed.
"""
import copy
import json

FC_M = "FC_init.m (validated in Simulink)"
BAT_M = "Battery_init.m (hand-calc)"
DC_T = "DC/DC table (hand-calc)"
MOT_M = "Motor_init.m (hand-calc)"
ASSUMED = "assumption (editable)"
SHAPE = "shapes the trace only (no vehicle model)"


def P(key, label, value, unit="", source=ASSUMED):
    return {"key": key, "label": label, "value": value, "unit": unit, "source": source}


SECTIONS = [
    ("fc", "Fuel cell stack", [
        P("N_cell", "Number of cells", 48, "-", FC_M),
        P("A_cell", "Cell active area", 53.0, "cm2", FC_M),
        P("i_lim", "Limiting (collapse) current", 74.0, "A", FC_M),
        P("V_fc", "Stack voltage at the test point", 52.08, "V", FC_M),
        P("I_fc", "Stack current at the test point", 20.84, "A", FC_M),
        P("R_fc_test", "Test load resistance", 2.5, "Ohm", FC_M),
        P("p_h2", "H2 supply pressure", 3.0, "bar", FC_M),
        P("stoich", "Air stoichiometric ratio", 3.0, "-", FC_M),
    ]),
    ("batt", "Battery pack (Samsung INR18650-20Q)", [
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
        P("P_fc_max", "Fuel cell maximum power (0 = test point V x I)", 0.0, "W"),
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

INT_KEYS = {"N_cell", "Ns", "Np"}


class Params:
    def __init__(self):
        self.reset()

    def reset(self):
        self.sections = copy.deepcopy(SECTIONS)
        self._index()

    def _index(self):
        self.by_key = {p["key"]: p for _k, _t, ps in self.sections for p in ps}

    def __getitem__(self, key):
        return self.by_key[key]["value"]

    def set(self, key, value):
        v = float(value)
        if key in INT_KEYS:
            v = int(round(v))
        self.by_key[key]["value"] = v

    def default(self, key):
        for _k, _t, ps in SECTIONS:
            for p in ps:
                if p["key"] == key:
                    return p["value"]
        return None

    def changed(self):
        """List of (key, label, default, value) that differ from the defaults."""
        out = []
        for _k, _t, ps in self.sections:
            for p in ps:
                d = self.default(p["key"])
                if p["value"] != d:
                    out.append((p["key"], p["label"], d, p["value"]))
        return out

    def is_default(self, *keys):
        return all(self[k] == self.default(k) for k in keys)

    def values(self):
        return {k: p["value"] for k, p in self.by_key.items()}

    def to_json(self):
        return json.dumps(self.values(), indent=1)

    def load_values(self, d):
        for k, v in d.items():
            if k in self.by_key:
                try:
                    self.set(k, v)
                except (TypeError, ValueError):
                    pass

    # ---------------------------------------------------------- derived
    def derived(self):
        p = self
        E0 = p["Ns"] * p["V_cell"]
        R_pack = p["Ns"] * p["R_cell"] / p["Np"]
        Q_pack = p["Np"] * p["Q_cell"]
        I_batt_max = p["Np"] * p["I_cell_max"]
        I_t = E0 / (R_pack + p["R_batt_test"])
        P_fc_test = p["V_fc"] * p["I_fc"]
        P_fc_max = p["P_fc_max"] if p["P_fc_max"] > 0 else P_fc_test
        P_dc_out = p["eta_dc"] * P_fc_test
        return dict(
            E0=E0, R_pack=R_pack, Q_pack=Q_pack, E_pack=E0 * Q_pack, I_batt_max=I_batt_max,
            I_batt_test=I_t, V_batt_test=E0 - I_t * R_pack, P_batt_test=(E0 - I_t * R_pack) * I_t,
            P_fc_test=P_fc_test, P_fc_max=P_fc_max, R_fc_check=p["V_fc"] / p["I_fc"],
            P_dc_out=P_dc_out, I_dc_out=P_dc_out / p["V_bus"],
            dc_mode="buck" if p["V_bus"] < p["V_fc"] else "boost",
            batt_on_bus=abs(E0 - p["V_bus"]) / p["V_bus"] <= 0.10,
        )
