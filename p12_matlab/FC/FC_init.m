%% FC_init.m — Project 12, FC (Artur)
% Single source of parameters for FC.slx — modeled on the Model Workspace
% approach of the original FCEV model: the Fuel Cell block references
% these variable names instead of hardcoded numbers in the dialog boxes.
%
% Loaded automatically when FC.slx is opened (Model Properties ->
% Callbacks -> PreLoadFcn = "FC_init").
%
% Validated 2026-10-26 (FC + Rload, no electrical link to DC-DC yet):
%   Rload=2.5 Ohm -> V~52 V, I~20.8 A, P~1.086 kW (target ~1 kW — OK)

%% --- Stack scaling (derived from the full-size FCEV model) ---
i_lim_ref   = 392;         % A   — collapse current of the original (400-cell) stack
q_ref       = 100;         % lpm — corresponding full flow rate at 100% flow

N_cell      = 48;          % pcs — number of cells in our stack (~1 kW)
A_cell      = 53;          % cm2 — cell active area of our stack
j_i0        = 0.0001;      % A/cm2 — exchange current density (datasheet/FCEV example)
j_ilim      = 1.4;         % A/cm2 — limiting current density (datasheet/FCEV example)

%% --- Fuel Cell block parameters (Detailed with physical inputs) ---
% Main
Eoc           = 1.2;                 % V   — open-circuit voltage per cell (PLACEHOLDER,
                                      %        replace with the value from the original
                                      %        FCEV Model Workspace or a datasheet)
A             = 0.03;                % V   — Tafel slope (PLACEHOLDER, see above)
Ri            = 0.01;                % Ohm — internal resistance (PLACEHOLDER, see above)
i0            = 0.005;               % A   — nominal exchange current (= j_i0*A_cell = 0.0053,
                                      %        rounded to the value used in the validation run)
i_lim         = 74;                  % A   — collapse current (= j_ilim*A_cell = 74.2,
                                      %        rounded to the value used in the validation run)
number_unit   = 1;                   % pcs — Module units (Series)

% Supply
pH2_nom       = 300000;              % Pa  — nominal H2 pressure (3 bar)
pO2_nom       = 101325;              % Pa  — nominal O2 pressure (1 atm)
conc_H2_fuel  = 99;                  % %   — Concentration H2 in fuel
conc_O2_air   = 21;                  % %   — Concentration O2 in air
conc_vap_air  = 0;                   % %   — Concentration vapor in air

% Thermal
T_nom         = 353;                 % K   — nominal operating temperature (80 C)
thermal_mass  = 1000;                % J/K — PLACEHOLDER, much smaller than the full-size stack

%% --- Supply (PS Constant blocks) ---
pH2_supply    = 3.0;                 % bar — Pressure_H2
pAir_supply   = 1.0;                 % bar — Pressure_Air

%% --- Flow Ramp (H2 flow rate, scaled from the full-size model) ---
Qfuel0        = 0.5;                 % lpm   — initial output (not 0 — otherwise division by 0
                                      %          in the utilization ratio at t=0)
qfuel_slope   = q_ref * i_lim / i_lim_ref / 60;  % lpm/s — ramp slope

qfuel_limit_hi = 100;                % lpm — Limit Max upper limit
qfuel_limit_lo = 0;                  % lpm — Limit Max lower limit

stoich_ratio  = 3;                   % — stochiometric gain (qair = ratio * qfuel)

%% --- Test load (standalone FC validation only, no electrical link to DC-DC) ---
Rload         = 2.5;                 % Ohm — gives P~1.086 kW with the current stack parameters

%% --- Solver ---
T_init        = T_nom;               % K — initial temperature target

%% --- Averaged stack model for run_P12 / p12_fuel_cell_app (FC.slx does not use these) ---
% fc_stack.m uses V(I) = N*[E_oc - A*ln(I/i0) + B_conc*ln(1 - I/i_lim)] - Ri*I.
% E_oc is fitted in P12_params so the curve passes through the validated
% Simulink point below. Note: 52.08 V / 48 cells = 1.085 V per cell, i.e.
% ~87 % LHV efficiency, which a real PEM stack does not reach -> Eoc, A, Ri
% above are still placeholders.
V_test        = 52.08;               % V   — validated FC.slx run, Rload = 2.5 Ohm
I_test        = 20.84;               % A
B_conc        = 0.03;                % V   — concentration loss coefficient (estimate)
U_f           = 1.0;                 % —   — H2 utilisation (1 = no purge loss)
m_tank        = 100;                 % g   — usable H2 in the tank (assumption)
