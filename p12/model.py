"""Powertrain simulation, 1 s step.

Motor demand -> bus power (inverter) -> fuel cell share (filtered demand,
SOC correction, ramp limit) -> battery covers the rest (Rint model).
"""
import numpy as np

from . import cycles, fuelcell
from .fuelcell import F, M_H2, LHV


def step(title, formula="", value=None, unit="", status="", note=""):
    return dict(title=title, formula=formula, value=value, unit=unit, status=status, note=note)


def header(title):
    return dict(header=True, title=title)


class Result:
    pass


def run(prm, cycle, csv_power=None, csv_name=""):
    d = prm.derived()
    if csv_power is not None:
        v = None
        pd = cycles.scale(csv_power, prm, wheel=False)
        name = "CSV: " + csv_name
    else:
        v = cycles.speed(cycle)
        pd = cycles.scale(cycles.power_from_speed(v, prm), prm)
        name = cycle
    n = len(pd)
    keys = ("pmel", "pbus", "pfc", "pdc", "pb", "ib", "vb", "soc", "unmet", "curt")
    o = {k: np.zeros(n) for k in keys}

    E0, R, Q = d["E0"], d["R_pack"], d["Q_pack"]
    eta_inv, eta_dc = prm["eta_inv"], prm["eta_dc"]
    lpf = 0.0
    pfc = prm["P_fc_min"]
    soc = prm["SOC0"]
    for i, dem in enumerate(pd):
        pmel = dem / eta_inv if dem >= 0 else dem * eta_inv
        pbus = pmel + prm["P_aux"]
        lpf += (max(pbus, 0.0) - lpf) / max(prm["tau"], 1.0)
        tgt = lpf / eta_dc + prm["k_soc"] * (prm["SOC_ref"] - soc)
        tgt = min(max(tgt, prm["P_fc_min"]), d["P_fc_max"])
        pfc += min(max(tgt - pfc, -prm["ramp"]), prm["ramp"])
        pdc = eta_dc * pfc
        pb_req = pbus - pdc
        # battery limits: current and SOC window
        p_dis_max = 0.0 if soc <= prm["SOC_min"] else (E0 - d["I_batt_max"] * R) * d["I_batt_max"]
        p_chg_max = 0.0 if soc >= prm["SOC_max"] else (E0 + d["I_batt_chg"] * R) * d["I_batt_chg"]
        pb = min(max(pb_req, -p_chg_max), p_dis_max)
        disc = max(E0 * E0 - 4 * R * pb, 0.0)
        ib = (E0 - disc ** 0.5) / (2 * R)
        o["pmel"][i], o["pbus"][i], o["pfc"][i], o["pdc"][i] = pmel, pbus, pfc, pdc
        o["pb"][i], o["ib"][i], o["vb"][i], o["soc"][i] = pb, ib, E0 - ib * R, soc
        o["unmet"][i] = max(pb_req - pb, 0.0)
        o["curt"][i] = max(pb - pb_req, 0.0)
        soc -= ib / (Q * 3600) * 100

    # fuel cell operating point on the polarisation curve, hydrogen use
    cur = d["curve"]
    o["ifc"] = cur.current(o["pfc"])
    o["vfc"] = cur.v(o["ifc"])
    o["h2"] = fuelcell.h2_gps(prm["N_cell"], o["ifc"], prm["U_f"])          # g/s
    o["h2_nlpm"] = fuelcell.nlpm(prm["N_cell"], o["ifc"], prm["U_f"])      # NL/min
    o["h2_used"] = np.concatenate([[0.0], np.cumsum(o["h2"])[:-1]])        # g, before step i
    o["eta_fc"] = cur.efficiency(o["ifc"], prm["U_f"])
    keys = keys + ("ifc", "vfc", "h2", "h2_nlpm", "h2_used", "eta_fc")

    r = Result()
    r.name, r.cycle, r.n, r.T = name, cycle, n, n - 1
    r.t = np.arange(n, dtype=float)
    r.v = v
    r.car = prm.is_car
    r.scenario = prm.scenario
    r.pd = pd
    for k in keys:
        setattr(r, k, o[k])
    r.derived = d
    r.params = prm.values()
    r.changed = prm.changed()
    r.fc_preset = prm.fc_preset
    r.fc_edited = prm.fc_edited()
    r.info = {k: dict(v) for k, v in prm.info.items()}
    r.preset = prm.preset
    r.summary, r.steps = _summarise(prm, d, r)
    return r


def _wh(x):
    return float(np.sum(x) / 3600.0)


def _summarise(prm, d, r):
    s = []
    S = {}
    pos = lambda x: np.clip(x, 0, None)   # noqa: E731
    neg = lambda x: np.clip(x, None, 0)   # noqa: E731

    s.append(header("1. Derived component values"))
    s.append(step("Battery open-circuit voltage", f"E0 = Ns * V_cell = {prm['Ns']} * {prm['V_cell']}", d["E0"], "V"))
    s.append(step("Battery pack resistance", f"R_pack = Ns * R_cell / Np = {prm['Ns']} * {prm['R_cell']} / {prm['Np']}",
                  d["R_pack"] * 1000, "mOhm"))
    s.append(step("Battery capacity", f"Q = Np * Q_cell = {prm['Np']} * {prm['Q_cell']}", d["Q_pack"], "Ah"))
    s.append(step("Battery energy", "E = E0 * Q", d["E_pack"], "Wh"))
    s.append(step("Battery max continuous current", "I_max = Np * I_cell,max", d["I_batt_max"], "A"))
    s.append(step("Battery test point current", f"I = E0 / (R_pack + R_load), R_load = {prm['R_batt_test']} Ohm",
                  d["I_batt_test"], "A"))
    s.append(step("Battery test point voltage", "V = E0 - I * R_pack", d["V_batt_test"], "V"))
    s.append(step("Battery test point power", "P = V * I", d["P_batt_test"], "W"))
    fi = r.info["fc"]
    s.append(step(f"Fuel cell stack: {fi['model']} ({fi['maker']})", "", None, "", "edited" if r.fc_edited else "",
                  r.preset["note"]))
    s.append(step("Polarisation curve", fuelcell.describe(prm["N_cell"], prm["E_oc"], prm["A_tafel"], prm["i0"],
                                                         prm["R_i"], prm["B_conc"], prm["i_lim"]), None, ""))
    s.append(step("Open-circuit stack voltage", "V(0) = N * E_oc", d["V_ocv"], "V"))
    s.append(step("Stack voltage at the rated current", f"V({prm['I_fc']:g} A)", d["V_fc"], "V",
                  "validated" if r.preset["validated"] and not r.fc_edited else ""))
    s.append(step("Rated power", "P = V * I", d["P_fc_test"], "W"))
    s.append(step("Equivalent load at the rated point", "R = V / I", d["R_fc_check"], "Ohm"))
    s.append(step("Maximum power on the curve", f"at I = {d['I_at_pmax']:.0f} A", d["P_curve_max"], "W"))
    eta_r = float(d["curve"].efficiency(prm["I_fc"], prm["U_f"]))
    s.append(step("Stack efficiency at the rated point (LHV)", "eta = P / (m_H2 * LHV)", eta_r * 100, "%",
                  "check" if eta_r > 0.65 else "",
                  "above 65 % is not physical for a PEM stack: check the test point / E_oc" if eta_r > 0.65 else ""))
    ds = r.preset.get("h2_flow_ds")
    s.append(step("H2 flow at the rated point", "N * I / (2 F) / U_f * 22.414 L/mol", d["h2_rated_nlpm"], "NL/min",
                  note=f"datasheet: {ds:g} L/min at max output" if ds and not r.fc_edited else ""))
    s.append(step("DC/DC output at the FC test point", f"P_out = eta * P_FC = {prm['eta_dc']} * {d['P_fc_test']:.0f}",
                  d["P_dc_out"], "W"))
    s.append(step("DC/DC output current", f"I_out = P_out / V_bus, V_bus = {prm['V_bus']:g} V", d["I_dc_out"], "A"))
    s.append(step("DC/DC type", f"V_in = {d['V_fc']:.1f} V, V_bus = {prm['V_bus']:g} V", None, "",
                  d["dc_mode"]))
    s.append(step("Battery directly on the bus?", f"|E0 - V_bus| / V_bus = {abs(d['E0'] - prm['V_bus']) / prm['V_bus'] * 100:.0f} %",
                  None, "", "ok" if d["batt_on_bus"] else "needs own DC/DC",
                  "" if d["batt_on_bus"] else "more than 10 % apart: the pack needs its own converter (placement T1-T4)"))

    s.append(header("2. Driving cycle"))
    s.append(step("Profile", "", r.name, "", note=cycles.CYCLES.get(r.cycle, "") if r.v is not None else ""))
    s.append(step("Duration", "", r.T, "s"))
    if r.v is not None:
        dist = float(np.sum(r.v)) / 1000
        s.append(step("Cycle distance (EPA schedule)", "sum(v * dt)", dist, "km"))
        s.append(step("Top speed", "", float(r.v.max()) * 3.6, "km/h"))
        S["Distance km"] = dist
    s.append(step("Peak traction demand", "road load / eta_gear (car)" if r.car else "scaled to P_peak",
                  float(r.pd.max()), "W"))
    s.append(step("Peak regenerative power", "clipped at -P_regen", float(r.pd.min()), "W"))
    E_tr, E_rg = _wh(pos(r.pd)), _wh(neg(r.pd))
    s.append(step("Traction energy at the shaft", "sum(P+ * dt)", E_tr, "Wh"))
    s.append(step("Braking energy at the shaft", "sum(P- * dt)", E_rg, "Wh"))
    s.append(step("Energy drawn from the bus", "sum(P_bus * dt), P_bus = P/eta_inv or P*eta_inv, + P_aux",
                  _wh(r.pbus), "Wh"))

    s.append(header("3. Fuel cell"))
    E_fc = _wh(r.pfc)
    pfc_max = float(r.pfc.max())
    ifc_max = float(r.ifc.max())
    h2 = float(np.sum(r.h2))
    s.append(step("Peak fuel cell power", "", pfc_max, "W",
                  "ok" if pfc_max <= d["P_fc_max"] + 1e-6 else "> limit"))
    s.append(step("Mean fuel cell power", "", float(r.pfc.mean()), "W"))
    s.append(step("Fuel cell energy", "sum(P_FC * dt)", E_fc, "Wh"))
    s.append(step("Peak stack current", "P_FC = V(I) * I on the polarisation curve", ifc_max, "A",
                  "ok" if ifc_max < prm["i_lim"] else "> limit", f"limit i_lim = {prm['i_lim']:g} A"))
    s.append(step("Lowest stack voltage", "", float(r.vfc.min()), "V"))
    on = r.pfc > 1
    eta_m = E_fc * 3.6 / (h2 * LHV) if h2 > 0 else 0.0
    s.append(step("Mean stack efficiency (LHV)", "E_FC / (m_H2 * LHV)", eta_m * 100, "%"))

    s.append(header("4. Hydrogen"))
    s.append(step("Hydrogen used", "m = sum(N * I / (2 F) / U_f * M_H2 * dt)", h2, "g",
                  note=f"Faraday's law, U_f = {prm['U_f']:g}"))
    s.append(step("Hydrogen used, volume", "m / M_H2 * 22.414 L/mol", h2 / M_H2 * 22.414, "NL"))
    s.append(step("Mean H2 flow while the stack runs", "", float(r.h2_nlpm[on].mean()) if on.any() else 0.0, "NL/min"))
    s.append(step("Peak H2 flow", "", float(r.h2_nlpm.max()), "NL/min"))
    left = (prm["m_tank"] - h2) / prm["m_tank"] * 100
    s.append(step("Tank left after the cycle", f"(m_tank - m) / m_tank, m_tank = {prm['m_tank']:g} g", left, "%",
                  "ok" if left > 0 else "FAIL"))
    s.append(step("Cycles on one tank", "m_tank / m", prm["m_tank"] / h2 if h2 > 0 else 0.0, "-"))
    S["H2 NL"] = h2 / M_H2 * 22.414
    S["H2 tank left %"] = left
    if r.v is not None:
        s.append(step("Hydrogen per 100 km of cycle", "m / distance * 100", h2 / S["Distance km"] * 100, "g/100 km",
                      note="" if r.car else "for the scaled 1 kW profile, not a real car"))
        s.append(step("Range on one tank", "m_tank / m * distance", prm["m_tank"] / h2 * S["Distance km"]
                      if h2 > 0 else 0.0, "km"))

    s.append(header("5. Battery"))
    ib_max, ib_min = float(r.ib.max()), float(r.ib.min())
    s.append(step("Peak discharge current", "I = (E0 - sqrt(E0^2 - 4 R P)) / (2 R)", ib_max, "A",
                  "ok" if ib_max <= d["I_batt_max"] + 1e-6 else "> limit", f"limit {d['I_batt_max']:g} A"))
    s.append(step("Peak charge current", "", -ib_min, "A",
                  "ok" if -ib_min <= d["I_batt_chg"] + 1e-6 else "> limit", f"limit {d['I_batt_chg']:g} A"))
    s.append(step("Lowest terminal voltage", "V = E0 - I * R_pack", float(r.vb.min()), "V"))
    s.append(step("SOC range", "SOC = SOC0 - sum(I dt) / Q", f"{r.soc.min():.1f}-{r.soc.max():.1f}", "%"))
    soc_end = float(r.soc[-1] - r.ib[-1] / (d["Q_pack"] * 3600) * 100)
    s.append(step("SOC at the end", "", soc_end, "%"))
    s.append(step("Battery discharge energy", "sum(P_batt+ * dt)", _wh(pos(r.pb)), "Wh"))
    s.append(step("Battery charge energy", "sum(P_batt- * dt)", -_wh(neg(r.pb)), "Wh"))
    s.append(step("Battery energy actually cycled", "max - min of the stored energy", float(
        (r.soc.max() - r.soc.min()) / 100 * d["E_pack"]), "Wh",
        note=f"pack {d['E_pack'] / 1000:.1f} kWh: the size is set by power, not by energy" if r.car else ""))
    dI = np.abs(np.diff(r.ifc))
    s.append(step("Fuel cell current: largest change per second", "max |I(t+1) - I(t)|", float(dI.max()) if len(dI)
                  else 0.0, "A/s", note="kept small on purpose (stack ageing): the battery takes the peaks"))

    s.append(header("6. DC bus"))
    s.append(step("Peak DC/DC output current", "I = eta * P_FC / V_bus", float(r.pdc.max() / prm["V_bus"]), "A"))
    s.append(step("Peak motor current from the bus", "I = P_bus / V_bus", float(r.pbus.max() / prm["V_bus"]), "A"))
    s.append(step("Peak current back into the bus (regen)", "", float(-r.pbus.min() / prm["V_bus"]), "A"))
    unmet, curt = _wh(r.unmet), _wh(r.curt)
    s.append(step("Demand not supplied", "battery at SOC_min or current limit", unmet, "Wh",
                  "ok" if unmet < 0.01 else "FAIL"))
    s.append(step("Energy not absorbed", "battery at SOC_max or current limit (goes to brakes)", curt, "Wh",
                  "ok" if curt < 0.01 else "note"))

    S.update({
        "Duration s": r.T, "FC peak W": pfc_max, "FC energy Wh": E_fc, "H2 g": h2,
        "Batt I max A": ib_max, "Batt I chg A": -ib_min, "SOC min %": float(r.soc.min()),
        "SOC end %": soc_end, "Unmet Wh": unmet, "Not absorbed Wh": curt,
        "Bus I max A": float(r.pbus.max() / prm["V_bus"]),
    })
    return S, s
