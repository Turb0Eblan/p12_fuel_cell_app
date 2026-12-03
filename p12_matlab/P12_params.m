function P = P12_params(scenario)
%P12_PARAMS  All parameters of the P12 power system in one struct.
%   P = P12_params()          car scenario (default)
%   P = P12_params('car')     fuel cell car, Mirai class: Car/Car_init.m on top of the part files
%   P = P12_params('1kW')     the 1 kW lab system: only the part files
%
%   Reads each part's init script, so every person keeps editing their own file:
%     FC/FC_init.m            P.fc     (Artur)
%     Battery/Battery_init.m  P.batt   (Mathys)
%     DC-DC/DCDC_init.m       P.dcdc   (Emilie)
%     Motor/Motor_init.m      P.mot    (Romina)
%     EMS/EMS_init.m          P.ems    (shared)
%     Profile/Profile_init.m  P.prof   (shared)
%     H2Tank/H2Tank_init.m    P.tank   (shared)
%   and adds the derived values the simulation needs. In the car scenario the
%   values in Car/Car_init.m replace the matching ones of the part files.

root = fileparts(mfilename('fullpath'));
fcs = load_init(fullfile(root, 'FC', 'FC_init.m'));
bat = load_init(fullfile(root, 'Battery', 'Battery_init.m'));
dcd = load_init(fullfile(root, 'DC-DC', 'DCDC_init.m'));
mot = load_init(fullfile(root, 'Motor', 'Motor_init.m'));
ems = load_init(fullfile(root, 'EMS', 'EMS_init.m'));
prf = load_init(fullfile(root, 'Profile', 'Profile_init.m'));
tnk = load_init(fullfile(root, 'H2Tank', 'H2Tank_init.m'));
if nargin < 1 || isempty(scenario), scenario = 'car'; end
P.scenario = lower(scenario);
car = load_init(fullfile(root, 'Car', 'Car_init.m'));
P.veh = car.veh;                  % vehicle data (used by the car scenario only)
switch P.scenario
    case 'car'
        fcs = merge(fcs, car.fc);  bat = merge(bat, car.batt);  dcd = merge(dcd, car.dcdc);
        mot = merge(mot, car.mot); ems = merge(ems, car.ems);   tnk = merge(tnk, car.tank);
        mot.P_regen_peak = car.mot.P_regen_peak;
        prf.mass = car.veh.mass;  prf.c_rr = car.veh.c_rr;  prf.CdA = car.veh.CdA;  prf.rho = car.veh.rho;
        prf.scale = false;            % real road-load power, not scaled to P_peak
        prf.eta_gear = car.veh.eta_gear;
    case '1kw'
        prf.scale = true;  prf.eta_gear = 1;
    otherwise
        error('P12:scenario', 'Unknown scenario ''%s'' (use ''car'' or ''1kW'')', scenario);
end
% battery pack values from the cell and the pack layout (same formulas as Battery_init.m)
bat.E0 = bat.Ns * bat.V_cell_nom;  bat.Rpack = bat.Ns * bat.R_cell / bat.Np;
bat.Q_pack = bat.Np * bat.Q_cell;  bat.I_discharge_max = bat.Np * bat.I_cell_max;

P.dt = 1;    % s, time step of the power-system simulation

% ---------------------------------------------------------------- fuel cell
fc.N_cell = fcs.N_cell;  fc.A_cell = fcs.A_cell;
fc.A = fcs.A;  fc.i0 = fcs.i0;  fc.Ri = fcs.Ri;  fc.i_lim = fcs.i_lim;
fc.B_conc = fcs.B_conc;  fc.U_f = fcs.U_f;  fc.m_tank = fcs.m_tank;
fc.V_test = fcs.V_test;  fc.I_test = fcs.I_test;  fc.p_H2 = fcs.pH2_supply;
fc.I_curve = [];  fc.V_curve = [];                  % measured stack curve (car: library block)
if isfield(fcs, 'I_curve'), fc.I_curve = fcs.I_curve(:)';  fc.V_curve = fcs.V_curve(:)'; end
% E_oc per cell so that V(I_test) = V_test
x = fc.I_test / fc.i_lim;
fc.E_oc = (fc.V_test + fc.Ri*fc.I_test) / fc.N_cell ...
          + fc.A*log(fc.I_test/fc.i0) - fc.B_conc*log(1 - x);
% P-I table, rising branch only (used to find I for a requested power)
I = linspace(0, fc.i_lim*0.999, 1500);
V = max(fc_voltage(I, fc), 0);
Pw = V .* I;
[fc.P_curve_max, k] = max(Pw);
fc.I_tab = I(1:k);  fc.P_tab = Pw(1:k);
fc.P_rated = fc.V_test * fc.I_test;
fc.V_ocv = fc_voltage(0, fc);
P.fc = fc;
% all numeric values of FC_init.m, for the library Fuel Cell block (P12_FC.slx)
fn = fieldnames(fcs);
for k = 1:numel(fn)
    if isnumeric(fcs.(fn{k})) && isscalar(fcs.(fn{k})), P.fclib.(fn{k}) = fcs.(fn{k}); end
end

% ---------------------------------------------------------------- battery
b.E0 = bat.E0;  b.Rpack = bat.Rpack;  b.Q_pack = bat.Q_pack;
b.I_max = bat.I_discharge_max;  b.SOC0 = bat.SOC_init;
b.SOC_min = ems.SOC_min;  b.SOC_max = ems.SOC_max;
b.Ns = bat.Ns;  b.Np = bat.Np;
b.I_chg_max = b.I_max;                             % charge current limit
if isfield(bat, 'I_cell_chg_max'), b.I_chg_max = bat.Np * bat.I_cell_chg_max; end
b.E_kWh = b.E0 * b.Q_pack / 1000;
b.V_cell = bat.V_cell_nom;  b.R_cell = bat.R_cell;  b.Q_cell = bat.Q_cell;   % cell, for size_battery
b.I_cell_max = bat.I_cell_max;
b.I_cell_chg_max = bat.I_cell_max;
if isfield(bat, 'I_cell_chg_max'), b.I_cell_chg_max = bat.I_cell_chg_max; end
b.eta_conv = 1;
if isfield(bat, 'eta_conv'), b.eta_conv = bat.eta_conv; end
b.V1 = 0.95 * b.E0;  b.AH1 = 0.30 * b.Q_pack;      % library Battery block curve
if isfield(bat, 'V1_frac'), b.V1 = bat.V1_frac * b.E0; end
if isfield(bat, 'AH1_frac'), b.AH1 = bat.AH1_frac * b.Q_pack; end
P.batt = b;

% ---------------------------------------------------------------- DC/DC
P.dcdc.eta = dcd.eta;  P.dcdc.Vbus = dcd.Vbus;
P.dcdc.mode = 'boost';
if dcd.Vbus < fc.V_test, P.dcdc.mode = 'buck'; end

% ---------------------------------------------------------------- motor
P.mot.eta_inv = mot.eta_inv;  P.mot.P_aux = mot.P_aux;  P.mot.Vbus = mot.Vbus;
P.mot.P_peak = mot.P_peak;  P.mot.P_regen = mot.P_regen_peak;
P.mot.n = 3000;                                    % rpm, library Motor & Drive block
if isfield(mot, 'n_motor'), P.mot.n = mot.n_motor; end
P.mot.w = P.mot.n * 2 * pi / 60;                   % rad/s
P.mot.T_max = 1.5 * P.mot.P_peak / P.mot.w;        % N*m (car: from Car_init.m)
if isfield(mot, 'T_max'), P.mot.T_max = mot.T_max; end
if mot.Vbus ~= dcd.Vbus
    warning('P12:bus', 'Motor_init.m Vbus = %g V but DCDC_init.m Vbus = %g V', mot.Vbus, dcd.Vbus);
end

% ---------------------------------------------------------------- EMS
e = ems;
if e.P_fc_max <= 0, e.P_fc_max = fc.P_rated; end
e.P_fc_max = min(e.P_fc_max, fc.P_curve_max);
P.ems = e;

% ---------------------------------------------------------------- profile
P.prof = prf;

% ---------------------------------------------------------------- H2 tank
t = tnk;
t.V = (fc.m_tank / 1000) * (t.R_H2 * 1000) * t.T_tank / (t.p_tank0 * 1e5);   % m^3
t.m0 = fc.m_tank;                                  % g
t.p_reg = fcs.pH2_supply;                          % bar, regulator = FC supply pressure
P.tank = t;
end


function s = merge(s, o)
% fields of o replace the same fields of s
f = fieldnames(o);
for k = 1:numel(f), s.(f{k}) = o.(f{k}); end
end


function s = load_init(file)
% Run an init script inside this function and return its variables as a struct.
if ~isfile(file)
    error('P12:init', 'Missing init file: %s', file);
end
run(file);
clear file
w__ = who;
s = struct();
for k__ = 1:numel(w__)
    s.(w__{k__}) = eval(w__{k__});
end
end
