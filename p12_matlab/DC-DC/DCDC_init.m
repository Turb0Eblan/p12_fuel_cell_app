%% DCDC_init.m — Project 12, DC-DC converter (placeholder build, Artur — teammates not responsive)
% Mirrors FC_init.m's approach: single source of parameters for DC-DC.slx,
% loaded into the Model Workspace via PreLoadFcn = "DCDC_init".
%
% Model choice (per the team's agreed "First choice" in the Components
% table): AVERAGED model, constant efficiency — no switching dynamics.
% Type: BUCK (2026-11: bus fixed at 36 V, below the FC's ~52 V).
%
% Placement (T1-T4, Sorlei et al. 2021) is still undecided by the team
% (needs both FC and battery operating ranges) — out of scope for this
% placeholder; this builds ONE averaged buck stage, standalone, with the
% FC's validated operating point as its input.
%
% DC bus voltage: 36 V (DC/DC table). An earlier draft proposed 72 V with a
% boost stage; with 36 V the FC side (~52 V) needs a BUCK stage, and the
% 43-47 V battery cannot sit directly on the bus (needs its own converter).
%
% NOT YET VALIDATED IN SIMULINK (no MATLAB/Simulink access this evening) —
% numbers below are hand-calculated from a simple power-balance:
%   Pin = Vin*Iin ; Pout = eta*Pin ; Iout = Pout/Vbus

%% --- Input side (from Artur's validated FC run) ---
Vin          = 52.08;     % V — FC terminal voltage at the validated operating point
Iin          = 20.84;     % A — FC current at the validated operating point
Pin          = Vin*Iin;   % W — ~1085 W

%% --- Converter parameters ---
eta          = 0.95;      % — constant efficiency (per Excel "DC-DC" sheet, already agreed)
Vbus         = 36;        % V — DC bus voltage (DC/DC table, 36 V; 72 V boost proposal dropped)

%% --- Derived output (hand-calc) ---
Pout         = eta * Pin;         % W — ~1031 W
Iout         = Pout / Vbus;       % A — ~28.6 A at 36 V
D            = Vbus / Vin;        % — ideal buck duty cycle ~0.69

%% --- Reserved for future integration ---
f_sw         = 20000;     % Hz — switching frequency (PLACEHOLDER, not used by the averaged model)
