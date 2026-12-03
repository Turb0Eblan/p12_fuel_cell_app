%% Motor_init.m — Project 12, Motor/generator (placeholder build, Artur — teammates not responsive)
% Mirrors FC_init.m's approach: single source of parameters for Motor.slx,
% loaded into the Model Workspace via PreLoadFcn = "Motor_init".
%
% Model choice (per the team's agreed "First choice" in the Components
% table): a mapped model driven directly by a power-demand profile (no
% vehicle dynamics -- supervisor dropped the vehicle model entirely), with
% regenerative braking (supervisor confirmed: "Yes, needed").
%
% NOT YET VALIDATED IN SIMULINK (no MATLAB/Simulink access this evening).
% Numbers below are hand-calculated from a simple power/efficiency split:
%   P_demand > 0 (motoring): P_elec = P_demand/eta_inv  (drawn from the bus)
%   P_demand < 0 (regen):    P_elec = P_demand*eta_inv  (returned to the bus)
%   I_bus = P_elec/Vbus + I_aux

%% --- Bus / interface (matches the proposed DC-DC output, DCDC_init.m) ---
Vbus         = 36;        % V — same bus voltage as DC-DC (36 V)

%% --- Motor/inverter parameters ---
eta_inv      = 0.95;      % — inverter efficiency (per Excel "Motor" sheet, already assumed)
P_aux        = 0;         % W — auxiliary load. Excel "Motor" sheet: 300 W; 0 = traction only
                          %     (same default as p12_fuel_cell_app; set 300 to include it)
I_aux        = P_aux/Vbus;% A

%% --- Power target (~1 kW peak, per supervisor's scaling instruction) ---
P_peak       = 1000;      % W — target peak traction power (motoring)
P_regen_peak = 300;       % W — PLACEHOLDER peak regenerative braking power (~30% of P_peak)

%% --- Derived test-point currents (hand-calc, motoring vs regen) ---
I_bus_motoring = P_peak/eta_inv/Vbus + I_aux;       % A — current drawn from the bus at P_peak
I_bus_regen    = -P_regen_peak*eta_inv/Vbus + I_aux; % A — current returned at P_regen_peak (sign: into bus)

%% --- Placeholder test profile (standalone Motor validation only) ---
% Simple 4-point power profile for Motor.slx's test harness, in place of the
% real power profile (still not received from Yann Bultel -- see README):
%   t=0s: 0 W | t=2s: +1000 W (motoring) | t=4s: -300 W (regen) | t=6s: 0 W
t_profile    = [0 2 4 6];          % s
P_profile    = [0 1000 -300 0];    % W

%% --- Library Motor & Drive (System Level) block in P12_Motor.slx ---
% The input is a power profile, not a speed, so the shaft runs at a constant
% speed and the torque command is P_demand / omega.
n_motor      = 3000;      % rpm — shaft speed (PLACEHOLDER, e.g. rated speed of the motor)
