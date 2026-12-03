%% Battery_init.m — Project 12, Battery (placeholder build, Artur — teammates not responsive)
% Mirrors FC_init.m's approach: single source of parameters for Battery.slx,
% loaded into the Model Workspace via PreLoadFcn = "Battery_init".
%
% Chemistry: Li-ion, Samsung INR18650-20Q (per Excel "Battery" sheet example;
% any chemistry was approved by the supervisor — pick another datasheet later
% if the team prefers). Equivalent-circuit model (Rint), per the team's
% agreed "First choice" in the Components table.
%
% Sizing target: ~1 kW (per supervisor), pack nominal voltage chosen close to
% the FC's validated ~52 V operating point so both sides sit near the same
% range on a future shared DC bus.
%
% NOT YET VALIDATED IN SIMULINK (no MATLAB/Simulink access to build+run the
% model as of 2026-11-11 evening) — numbers below are hand-calculated with a
% simple Rint model: V = E0 - I*(Rpack+Rload), P = V*I. Build Battery.slx
% with a Simscape Electrical "Battery" block + a resistive Rload (same
% pattern as FC.slx) and confirm these against the Scope before using them
% on the defense slide.

%% --- Cell datasheet (Samsung INR18650-20Q) ---
V_cell_nom   = 3.63;      % V   — nominal cell voltage
Q_cell       = 2.0;       % Ah  — rated cell capacity
R_cell       = 0.025;     % Ohm — cell internal resistance (datasheet, typical ~25 mOhm)
I_cell_max   = 15;        % A   — max continuous discharge current (datasheet)

%% --- Pack sizing (~1 kW target) ---
Ns           = 13;        % series cells -> E0 = Ns*V_cell_nom ~= 47.2 V (close to FC's ~52 V)
Np           = 2;         % parallel strings -> keeps per-cell current well under I_cell_max

E0           = Ns * V_cell_nom;        % V   — pack open-circuit (nominal) voltage ~= 47.2 V
Rpack        = Ns * R_cell / Np;       % Ohm — pack internal resistance ~= 0.1625 Ohm
Q_pack       = Np * Q_cell;            % Ah  — pack rated capacity ~= 4.0 Ah
SOC_init     = 70;                     % %   — initial SOC (PLACEHOLDER)

%% --- Test load (standalone Battery validation only, mirrors FC's Rload test) ---
Rload        = 1.89;      % Ohm — hand-calc target: V~43.5 V, I~23.0 A, P~1.0 kW
                           % (I = E0/(Rpack+Rload); V = E0 - I*Rpack; P = V*I)
                           % TO CONFIRM IN SIMULINK once Battery.slx is built.

%% --- Reserved for future integration (not used by the standalone test) ---
I_discharge_max = Np * I_cell_max;     % A — pack max continuous discharge ~= 30 A
response_time   = 30;                  % s — Simscape Battery block "response time" (PLACEHOLDER)

%% --- Battery DC-DC to the 36 V bus (P12_FCEV.slx) ---
% The 43-47 V pack cannot sit directly on the 36 V bus; in the Simscape
% system model it connects through a bidirectional converter that holds
% the bus voltage. 1 = lossless (same as run_P12 script / the app).
eta_conv     = 1.0;       % — efficiency of the battery converter (e.g. 0.95-0.97)

%% --- Library Battery block in P12_Battery.slx (Simscape Electrical) ---
% Open-circuit voltage = E0 when full; the curve passes through V1 at
% charge AH1 (block parameters "Voltage V1 when charge is AH1").
V1_frac      = 0.95;      % — V1 = V1_frac * E0
AH1_frac     = 0.30;      % — AH1 = AH1_frac * Q_pack
