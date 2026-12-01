# p12_fuel_cell_app

Simulation app and animated technical infographic of the **Project 12** fuel cell + battery hybrid powertrain
(Overall Multidisciplinary Project, Grenoble INP – Ense3).

Fuel cell stack → DC/DC buck → 36 V DC bus → battery pack + motor/generator, driven through a
standard driving cycle scaled to a 1 kW peak. Two analog gauges (fuel cell power, battery SOC),
a changing formula, and a power-vs-time chart with a synchronised runner.

## Python app (change values, get results)

Start: double-click `Start P12.command` (the first start installs numpy + matplotlib into
`~/.venvs/p12-powertrain`), or run `python main.py` with numpy and matplotlib installed.

Pages (top bar):
- **Animation**: the same cutaway drawing as the HTML version, driven by the current run.
  Play/pause (space), restart, speed buttons 1×–120× (`[` / `]`), time slider. Shows the stack
  maker/model, the stack operating point (V, I), hydrogen flow, hydrogen used, tank level and
  stack efficiency.
- **Results**: every calculated value with its check (ok / > limit / FAIL) and charts of power,
  SOC and currents. The chart toolbar saves PNG/PDF.
- **Parameters**: choose the fuel cell stack (team stack from `FC_init.m`, Horizon H-500, H-1000,
  H-1000 XP, H-2000). Every stack value stays editable. Manufacturer and model of each component
  are listed and editable too. Every input has its unit, default and source (`*_init.m`,
  datasheet, DC/DC table, or assumption). Double-click a value to change it, then press
  **Calculate**. Save / load as JSON.
- **Compare**: every Calculate adds a run; runs side by side, CSV export. Click a run to show it.
- **Report**: calculation log with formulas; export as TXT, and the time series as CSV.

Driving cycle (top bar): FTP-75, UDDS, HWFET, US06, or a power profile from CSV (time [s], power [W]).
Parameters and the chosen cycle are kept in `~/.p12_powertrain_state.json` between starts.

Code: `p12/params.py` (inputs, fuel cell presets), `fuelcell.py` (polarisation curve, hydrogen),
`cycles.py` (EPA schedules, CSV), `model.py` (simulation and checks), `ui_app.py` and `ui_anim.py`
(interface), `tiles.py` (the animation canvas, split into tiles so each frame repaints only small areas).

## Fuel cell model and hydrogen

Stack voltage follows the form of the Simscape Fuel Cell block, with a concentration term so it
collapses at i_lim:

    V(I) = N · [E_oc − A · ln(I / i0) + B · ln(1 − I / i_lim)] − R_i · I

For each preset, E_oc is fitted so the curve passes through the rated / test point. The stack
current at each second comes from this curve for the power the energy management asks for.
Hydrogen use is from Faraday's law, ṁ = N · I / (2F · U_f) · M_H2. U_f covers purge losses; for the
Horizon stacks it is set so the rated-point flow matches the datasheet L/min. The app reports grams,
normal litres (0 °C, 1 atm), tank level, range on one tank and stack efficiency on LHV.

Horizon values come from fuelcellstore.com product pages (cells, rated V @ I, H2 flow and pressure).
Horizon does not publish the cell area and curve shape, so those are estimates.
The team stack preset reads `p12_matlab/FC/FC_init.m` when the file is present.

## MATLAB / Simulink part

`p12_matlab/` holds the team's Simulink project (FCEV.prj) with one folder per subsystem
(FC, Battery, DC-DC, Motor) and `_exchange` for verified block outputs. See `p12_matlab/README.md`.

## HTML animation

Open `web/P12_powertrain_animation.html` in any current browser. Use it to record a video
(the Python app has no video export) or to show the animation without installing Python. It is a single self-contained file
(inline SVG + JS, no dependencies).

Controls: play/pause (space), restart, driving cycle (FTP-75 / HWFET / US06 / custom CSV),
speed 1×–120× (`[` / `]`), time scrubber, PNG frame export, video recording (MP4 or WebM),
full screen (`F`, Esc to exit).

Custom profile: CSV with two columns, time [s] and power [W]. It is rescaled to a 1 kW peak and
regeneration is clipped at −300 W.

## Parameters

From the team's `FC_init.m`, `Battery_init.m`, `DCDC_init.m`, `Motor_init.m`:

| Subsystem | Values | Status |
|---|---|---|
| Fuel cell | 48 cells, 53 cm², i_lim ≈ 74 A; 52 V / 20.8 A / 1.09 kW at R = 2.5 Ω | validated in Simulink |
| Battery | 13S2P Samsung INR18650-20Q, E0 ≈ 47.2 V, R_pack = 162.5 mΩ, 4.0 Ah | hand-calc |
| DC/DC | averaged buck, η = 0.95, 52 V → 36 V (proposed bus), I_out ≈ 28.6 A, P_out ≈ 1.03 kW | hand-calc |
| Motor | P_peak ≈ 1 kW, P_regen ≈ 300 W, η_inv = 0.95 | hand-calc |

## Limitations

- Driving cycles are EPA speed schedules converted to traction power with a generic small-car
  road-load model, only to shape the trace before scaling. The project's official v1 profile is
  the FTP-75 fuel cell power trace from the reference model; load it as CSV to use it.
- The fuel cell / battery power split is a simple rule-based strategy written for this
  illustration (low-pass filtered demand with SOC correction). It is not part of the team model.
- The team stack's Simulink test point (52.08 V at 20.84 A, 48 cells) means 1.085 V per cell,
  i.e. about 87 % LHV efficiency. A real PEM stack does not reach that; the `Eoc`, `A`, `Ri`
  values in `FC_init.m` are still placeholders. The app flags this as "check".
- The 43–47 V battery cannot sit directly on a 36 V bus; it needs its own converter (placement T1–T4 still open).
  The drawing shows it on the bus for simplicity.
- `DCDC_init.m` and `Motor_init.m` still use 72 V; the animation follows the newer 36 V table.

## Data sources

`profiles/` holds the EPA dynamometer driving schedules (speed in mph, 1 s steps):

- `uddscol.txt` – UDDS; FTP-75 = UDDS + first 505 s repeated (10-min soak omitted)
- `hwycol.txt` – HWFET
- `us06col.txt` – US06

Source: U.S. EPA, [Dynamometer Drive Schedules](https://www.epa.gov/vehicle-and-fuel-emissions-testing/dynamometer-drive-schedules).
