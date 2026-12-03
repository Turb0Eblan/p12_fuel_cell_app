# Project12 — final assembly (FC + Battery + DC-DC + Motor)

This is the shared MATLAB shell (FCEV.prj) for the final power-system assembly
(fuel cell + battery + DC/DC + motor/generator). Two scenarios:

- `'car'` (default): a fuel cell car of the Toyota Mirai class, with a vehicle model driven by the
  speed of the cycle. Values in `Car/Car_init.m`; they replace the matching values of the part files.
- `'1kW'`: the original 1 kW lab system, only the part files (each side ~1 kW, power profile, no vehicle).

```matlab
run_P12                                  % car, FTP-75
run_P12('scenario', '1kW')               % the 1 kW system
P12_scenario = '1kW'; P12_setup          % same for your own scripts / models
```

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

## How to run the whole system

In MATLAB, with `p12_matlab` as the current folder:

```matlab
run_P12                          % FTP-75, Simulink model, plots, summary, saves _exchange/P12_System_output_vN.mat
run_P12('cycle', 'US06')         % 'FTP-75' | 'UDDS' | 'HWFET' | 'US06' | a .mat/.csv file with t [s], P [W]
run_P12('mode', 'script')        % plain MATLAB, no Simulink
run_P12('rebuild', true)         % regenerate P12_System.slx from build_P12_model.m
```

`P12_System.slx` can also be opened and run with the Run button: its InitFcn calls `P12_setup.m`.

| File | What it is |
|---|---|
| `run_P12.m` | main launcher: runs the system, compares Simulink with plain MATLAB, prints the summary, plots |
| `P12_params.m` | collects every part's `*_init.m` into one struct `P` |
| `P12_setup.m` | puts `P12`, the profile and the stop time into the base workspace (model InitFcn) |
| `build_P12_model.m` | generates `P12_System.slx`: one MATLAB Function block per part, 1 s fixed step |
| `P12_sim_script.m` | the same system in plain MATLAB (reference for the Simulink run) |
| `FC/fc_stack.m`, `fc_voltage.m` | polarisation curve, stack current for a power, H2 (Faraday), efficiency |
| `Battery/battery_pack.m` | Rint pack with current and SOC limits |
| `DC-DC/dcdc_avg.m` | averaged converter, buck/boost duty cycle |
| `Motor/motor_inverter.m` | motor + inverter efficiency, regen, auxiliary load |
| `EMS/ems_rule.m`, `EMS_init.m` | fuel cell / battery split (filtered demand, SOC correction, ramp) |
| `Profile/P12_profile.m`, `Profile_init.m` | power demand from EPA cycles (`../profiles`) or a file |
| `*/test_*.m` | each part on its own, with a plot |

Each person edits only their own folder: the `*_init.m` file for numbers and the part function for
equations. Inputs and outputs of each part function must stay the same, so the assembled model keeps
working. A part can later be replaced in `P12_System.slx` by a Simscape subsystem with the same ports.
The same equations run in the Python app (p12_fuel_cell_app), so both give the same numbers.

## Car scenario: battery size and fuel cell current

From the meeting with the professor: the fuel cell current must stay as constant as possible (stack
ageing), the battery takes all the peaks, and the battery should be the smallest one that allows this.

- EMS (`Car_init.m`): the fuel cell follows the bus demand averaged over τ = 1200 s, with a ramp limit of
  100 W/s, so the stack current changes by less than 0.5 A/s.
- `size_battery.m` finds the smallest number of parallel strings `Np` (team cell, 96 in series) that
  covers FTP-75, HWFET and US06 with no unmet demand, for a grid of EMS settings (τ, ramp):

```matlab
R = size_battery;                              % table + plot (_exchange/size_battery.png)
R = size_battery('tau', 1200, 'ramp', 100);    % one setting
```

Result for the chosen EMS: `Np = 20` (1920 cells, 13.9 kWh); fuel cell current std 10 A, largest
change 0.3 A/s. The pack is set by peak **power** (about 93 kW on US06 at 15 A per cell): only about
1.6 kWh is actually cycled. A faster EMS (fuel cell following the load) needs fewer cells, but then the
fuel cell current is not constant any more; the table shows this trade-off.

## Simscape system model (P12_FCEV.slx)

A physical model built only from standard library blocks (Simscape, Simscape Electrical, Simscape Gas;
no Powertrain Blockset, so it runs on a basic university licence), laid out like the MathWorks
*Fuel Cell Electric Vehicle Reference Application*: Drive cycle -> Controllers (EMS) -> Electric plant
+ car -> Logging and visualization.

- `P12_FCEV.slx`: the car. The speed of the cycle goes to a driver (speed PI + feed-forward) that
  commands the motor torque; motor -> 9:1 reduction gear -> wheel -> car body with rolling resistance and
  drag; friction brakes take what the motor cannot regenerate. The FC DC-DC is a boost to the 650 V bus.
- `P12_FCEV_1kW.slx`: the 1 kW system (power profile, buck to 36 V, motor at a constant speed).

```matlab
run_P12('mode', 'simscape')      % run P12_FCEV.slx (car), compare with the plain MATLAB run
run_P12('mode', 'simscape', 'scenario', '1kW')   % P12_FCEV_1kW.slx
build_P12_FCEV                   % regenerate all part blocks, their test models and P12_FCEV.slx
test_P12_blocks                  % run every part test model and check it against hand calculations
```

Electric plant: H2 tank -> Fuel Cell -> buck DC-DC (current reference from the EMS power command) ->
36 V DC bus <- Battery through a bidirectional DC-DC that holds the bus voltage; the motor + inverter
draws its power from the bus. Each part is a Subsystem Reference file in its own folder:

| Part block | Library blocks | Test model | Parameters |
|---|---|---|---|
| `FC/P12_FC.slx` | Fuel Cell (ee_lib, detailed, as in FC.slx), PS Constant pressures, H2/air flow from the current (Faraday), Temperature Source (cooling at T_nom) | `P12_FC_test.slx` (2.5 Ohm -> 52.1 V / 20.85 A) | `FC_init.m` |
| `H2Tank/P12_H2Tank.slx` | Gas Properties (G) = hydrogen, Constant Volume Chamber (G), Flow Rate Source (G) = FC draw, Reservoir (G) = regulator, Pressure & Temperature Sensor (G) | `P12_H2Tank_test.slx` (rated draw, 10 min) | `H2Tank_init.m`, `m_tank` in `FC_init.m` |
| `DC-DC/P12_DCDC.slx` | Average-Value DC-DC Converter (buck, current controlled) | `P12_DCDC_test.slx` | `DCDC_init.m` |
| `DC-DC/P12_DCDC_boost.slx` | the same block as a boost (car: ~210-350 V -> 650 V) | (system run) | `Car_init.m` |
| `Battery/P12_Battery.slx` | Battery (ee_lib, finite capacity, charge output) + DC-DC Converter (bidirectional, 36 V) | `P12_Battery_test.slx` (1 kW load) | `Battery_init.m` (`eta_conv`, `V1_frac`, `AH1_frac`) |
| `Motor/P12_Motor.slx` | Motor & Drive (System Level) with an efficiency map, Ideal Angular Velocity Source | `P12_Motor_test.slx` | `Motor_init.m` (`n_motor`) |
| `Motor/P12_Motor_car.slx` | Motor & Drive (System Level) on the drive shaft (torque command), auxiliary load | `Vehicle/P12_Vehicle_test.slx` | `Car_init.m` (`mot`) |
| `Vehicle/P12_Vehicle.slx` | driver (PI + feed-forward, motor / friction brake split), Gear Box, Wheel and Axle, Mass, Ideal Force Source (road load + brakes), Ideal Translational Motion Sensor | `P12_Vehicle_test.slx` (FTP-75 on an ideal 650 V bus: speed error, energy) | `Car_init.m` (`veh`) |
| `EMS/P12_EMS.slx` | MATLAB Function (`ems_rule.m`), 1 s steps | `P12_EMS_test.slx` (800 W step) | `EMS_init.m` |

Notes:
- 1 kW system: the profile gives power, not speed, so the motor shaft turns at a constant `n_motor`
  and the torque command is P / w. The car model turns the shaft through the vehicle.
- Car, FTP-75 (about 1 min to run): Simscape 77.1 g H2 vs 74.2 g in plain MATLAB (+3.8 %), SOC at the end
  59.1 vs 58.8 %, speed error at most 0.06 m/s, tank 700 -> 690 bar. The Simscape battery has no charge
  current limit (up to 105 A on FTP-75, where the script limits it to 80 A).
- A 1 mF DC-link capacitor sits on the bus. Without it the two ideal converters (FC side current
  controlled, battery side a voltage source) give no consistent starting point and the Fuel Cell block
  stops at t = 0 ("current must be less than collapse current").
- The FC stack is held at `T_nom` (the cooling removes `P_heat`); the original FC.slx thermal setup
  (1e-4 m^2 convection, 1000 J/K) would overheat over a 30 min cycle.
- The library Fuel Cell curve is not the same as the fitted curve in `fc_stack.m`, so hydrogen use
  differs from the plain MATLAB run by a few percent (FTP-75: 2.07 g vs 2.01 g).

A part owner can open their `P12_<part>.slx` and change it as long as the ports stay the same;
`P12_FCEV.slx` picks it up. `build_P12_FCEV` regenerates these files, so after hand edits do not run it
again (or run `build_P12_FCEV('system')`, which only rebuilds the top model).

### Older MATLAB versions

The models are saved by R2025b. For an older release (for example the university computers), either
run `build_P12_FCEV` there (it builds every model from the library of that release), or export from
R2025b: `Simulink.exportToVersion('P12_FCEV', 'P12_FCEV_R2023b.slx', 'R2023b')` (the same for each part file).
