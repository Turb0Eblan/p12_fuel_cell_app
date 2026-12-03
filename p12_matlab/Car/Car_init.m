%% Car_init.m — Project 12, car-scale scenario ("car", the default)
% Fuel cell car of the Toyota Mirai (2nd generation) class. Only the values
% that differ from the 1 kW lab system are here; everything else comes from
% each part's own *_init.m. Select the scenario before running:
%   P12_scenario = 'car';   % default
%   P12_scenario = '1kW';   % the original 1 kW lab system (team values only)
% Public Mirai data used as a guide: FC stack 128 kW, 330 cells; motor 134 kW,
% 300 Nm; 5.6 kg H2 at 70 MPa; kerb mass ~1900-1950 kg; Cd 0.29.

%% --- Vehicle (P12_Vehicle.slx and the power profile) ---
veh.mass       = 2000;      % kg   — kerb mass + driver
veh.c_rr       = 0.009;     % -    — rolling resistance (low-rolling-resistance tyres)
veh.CdA        = 0.70;      % m2   — Cd 0.29 x frontal area ~2.4 m2
veh.rho        = 1.2;       % kg/m3
veh.r_wheel    = 0.334;     % m    — 235/55 R19 tyre
veh.gear       = 9.0;       % -    — single-speed reduction (motor : wheel)
veh.eta_gear   = 0.97;      % -    — gearbox + differential efficiency
veh.v_max      = 48;        % m/s  — ~175 km/h

%% --- Motor + inverter ---
mot.P_peak       = 134e3;   % W   — peak traction power
mot.P_regen_peak = 60e3;    % W   — max regenerative braking power (rest: friction brakes)
mot.T_max        = 300;     % N*m — peak torque
mot.eta_inv      = 0.93;    % -   — motor + inverter efficiency (constant map)
mot.P_aux        = 500;     % W   — auxiliaries (pumps, fans, 12 V); HVAC not included
mot.Vbus         = 650;     % V   — high-voltage DC bus (Mirai boosts to ~650 V)

%% --- DC/DC converters ---
dcdc.Vbus        = 650;     % V   — DC bus held by the battery converter
dcdc.eta         = 0.97;    % -   — FC boost converter efficiency

%% --- Fuel cell stack (library Fuel Cell block, same parameter names as FC_init.m) ---
fc.N_cell        = 330;     % cells
fc.A_cell        = 300;     % cm2 — active area (assumption)
fc.i0            = 0.03;    % A   — exchange current (= 1e-4 A/cm2 * A_cell)
fc.i_lim         = 750;     % A   — limiting current (= 2.5 A/cm2 * A_cell)
fc.Eoc           = 1.0;     % V   — not used by the detailed block (it computes the open-circuit voltage from p, T)
fc.A             = 0.065;   % V   — Tafel slope (activation losses; sets ~0.95 V per cell at idle)
fc.Ri            = 0.11;    % Ohm — stack resistance (with A: 0.65 V per cell at the rated 600 A)
fc.I_test        = 600;     % A   — rated point (library block with these values)
fc.V_test        = 213.6;   % V   — library block at I_test: 0.65 V per cell, 128.6 kW (peak 133 kW at ~690 A)
% Stack curve measured on the library Fuel Cell block with the values above
% (current sweep 0 -> 740 A). The plain-MATLAB run (fc_stack.m) interpolates it,
% so the script and the Simscape model use the same stack.
fc.I_curve       = [0     7.2   52.2  102.2 202.2 302.2 402.2 502.2 602.2 652.2 702.2 741];   % A
fc.V_curve       = [352   343.1 316.6 303.0 282.8 265.4 248.7 231.8 213.6 203.0 189.5 167.7]; % V
fc.B_conc        = 0.03;    % V   — concentration loss for the plain-MATLAB curve
fc.thermal_mass  = 4e4;     % J/K
fc.Qfuel0        = 5;       % lpm — minimum H2 flow command
fc.qfuel_limit_hi = 5000;   % lpm — max H2 flow command
fc.m_tank        = 5600;    % g   — usable hydrogen (Mirai: 5.6 kg)

%% --- H2 tank ---
tank.p_tank0     = 700;     % bar — 70 MPa tank (perfect gas: the volume comes out ~35 % smaller than a real tank)

%% --- Battery: the team cell, pack size chosen by size_battery.m ---
batt.Ns          = 96;      % cells in series -> ~350 V nominal
batt.Np          = 20;      % parallel strings — RESULT of size_battery.m for the EMS below (13.9 kWh, 1920 cells);
                            %   set by peak POWER (~90 kW at 15 A per cell), only ~1.6 kWh is actually cycled
batt.I_cell_chg_max = 4;    % A   — max charge current per cell (2C); regen above this goes to the brakes
batt.SOC_init    = 60;      % %
batt.eta_conv    = 0.97;    % -   — battery bidirectional converter efficiency

%% --- EMS: fuel cell at an (almost) constant power, the battery takes all the peaks ---
ems.tau          = 1200;    % s   — fuel cell follows the bus demand averaged over ~20 min (almost constant)
ems.P_fc_min     = 3e3;     % W   — idle power (stack stays warm, no on/off cycling)
ems.P_fc_max     = 0;       % W   — 0 = rated point of the stack
ems.ramp         = 100;     % W/s — slow changes only (stack ageing): fuel cell current changes < 0.5 A/s
ems.k_soc        = 400;     % W/% — slow SOC correction
ems.SOC_ref      = 60;      % %
ems.SOC_min      = 25;      % %
ems.SOC_max      = 85;      % %
