# Project12 — final assembly (FC + Battery + DC-DC + Motor)

This is the shared MATLAB shell (FCEV.prj) for the final power-system assembly
(fuel cell + battery + DC/DC + motor/generator, no vehicle model, each side ~1 kW).

## Structure

- `/FC` — Artur. Fuel cell model.
- `/Battery` — Mathys. Battery model (ECM from datasheet).
- `/DC-DC` — Emilie. Averaged converter model.
- `/Motor` — Romina. Motor/generator model + power profile, regenerative braking.
- `/_exchange` — only verified (runnable) block versions go here, ready for
  assembling the overall model. Drafts stay in each person's own subfolder.

## File naming

`P12_<Part>_output_vX.mat` (e.g. `P12_FC_output_v1.mat`), version number increases with each update.

## Common variable/signal names

`t`, `Vfc`, `Ifc`, `Vbatt`, `Ibatt`, `SOC`, `Vbus`, `Pbus`, `P_demand`, `P_regen`.

## Who sends what to whom (short version; full table — in Project12_FC_battery_data.xlsx, sheet "Interfaces & Workflow")

| From | To | Signal | Unit |
|---|---|---|---|
| Romina (motor) | Everyone | Power profile, time | W, s |
| EMS (shared) | Everyone | FC/battery power split | W |
| Artur (FC) | Emilie | Vfc, Ifc | V, A |
| Mathys (battery) | Emilie | Vbatt, Ibatt | V, A |
| Emilie (DC/DC) | Romina | Vbus, Pbus | V, W |
| Romina (motor) | Emilie, Mathys | P_regen | W |

## Task status

Shared tracker and dates — in `Project12_FC_battery_data.xlsx` (sheet Overview).

## Still missing

The final power profile from Yann Bultel. Using a placeholder for now — an
FTP-75 power trace from the reference model, rescaled to a 1 kW peak
(`P12_Motor_output_v1.mat` in `/_exchange`), to be replaced once the real profile arrives.
