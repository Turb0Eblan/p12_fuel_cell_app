%% DCDC_init.m — Project 12, DC-DC converter (placeholder build, Artur — teammates not responsive)
% Mirrors FC_init.m's approach: single source of parameters for DC-DC.slx,
% loaded into the Model Workspace via PreLoadFcn = "DCDC_init".
%
% Model choice (per the team's agreed "First choice" in the Components
% table): AVERAGED model, constant efficiency — no switching dynamics.
% Type: Boost (input side runs below the DC bus voltage).
%
% Placement (T1-T4, Sorlei et al. 2021) is still undecided by the team
% (needs both FC and battery operating ranges) — out of scope for this
% placeholder; this builds ONE averaged boost stage, standalone, with the
% FC's validated operating point as its input.
%
% DC bus voltage: the shared Excel had 36 V, flagged as physically
% inconsistent with a boost converter whose input is ~52 V (boost output
% must exceed input). PROPOSING 72 V here as a round number safely above
% both FC's ~52 V and the battery pack's ~43-47 V -- FLAG FOR TEAM/EMILIE
% TO CONFIRM, this is not a final decision.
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
Vbus         = 72;        % V — PROPOSED DC bus voltage (see note above, needs team confirm)

%% --- Derived output (hand-calc) ---
Pout         = eta * Pin;         % W — ~1031 W
Iout         = Pout / Vbus;       % A — ~14.3 A

%% --- Reserved for future integration ---
f_sw         = 20000;     % Hz — switching frequency (PLACEHOLDER, not used by the averaged model)
