function P = P12_params()
%P12_PARAMS  All parameters of the P12 power system in one struct.
%   P = P12_params()
%
%   Reads each part's init script, so every person keeps editing their own file:
%     FC/FC_init.m            P.fc     (Artur)
%     Battery/Battery_init.m  P.batt   (Mathys)
%     DC-DC/DCDC_init.m       P.dcdc   (Emilie)
%     Motor/Motor_init.m      P.mot    (Romina)
%     EMS/EMS_init.m          P.ems    (shared)
%     Profile/Profile_init.m  P.prof   (shared)
%   and adds the derived values the simulation needs.

root = fileparts(mfilename('fullpath'));
fcs = load_init(fullfile(root, 'FC', 'FC_init.m'));
bat = load_init(fullfile(root, 'Battery', 'Battery_init.m'));
dcd = load_init(fullfile(root, 'DC-DC', 'DCDC_init.m'));
mot = load_init(fullfile(root, 'Motor', 'Motor_init.m'));
ems = load_init(fullfile(root, 'EMS', 'EMS_init.m'));
prf = load_init(fullfile(root, 'Profile', 'Profile_init.m'));

P.dt = 1;    % s, time step of the power-system simulation

% ---------------------------------------------------------------- fuel cell
fc.N_cell = fcs.N_cell;  fc.A_cell = fcs.A_cell;
fc.A = fcs.A;  fc.i0 = fcs.i0;  fc.Ri = fcs.Ri;  fc.i_lim = fcs.i_lim;
fc.B_conc = fcs.B_conc;  fc.U_f = fcs.U_f;  fc.m_tank = fcs.m_tank;
fc.V_test = fcs.V_test;  fc.I_test = fcs.I_test;  fc.p_H2 = fcs.pH2_supply;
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

% ---------------------------------------------------------------- battery
b.E0 = bat.E0;  b.Rpack = bat.Rpack;  b.Q_pack = bat.Q_pack;
b.I_max = bat.I_discharge_max;  b.SOC0 = bat.SOC_init;
b.SOC_min = ems.SOC_min;  b.SOC_max = ems.SOC_max;
b.Ns = bat.Ns;  b.Np = bat.Np;
b.eta_conv = 1;
if isfield(bat, 'eta_conv'), b.eta_conv = bat.eta_conv; end
P.batt = b;

% ---------------------------------------------------------------- DC/DC
P.dcdc.eta = dcd.eta;  P.dcdc.Vbus = dcd.Vbus;
P.dcdc.mode = 'boost';
if dcd.Vbus < fc.V_test, P.dcdc.mode = 'buck'; end

% ---------------------------------------------------------------- motor
P.mot.eta_inv = mot.eta_inv;  P.mot.P_aux = mot.P_aux;  P.mot.Vbus = mot.Vbus;
P.mot.P_peak = mot.P_peak;  P.mot.P_regen = mot.P_regen_peak;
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
