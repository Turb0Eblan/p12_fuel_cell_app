function ok = test_P12_blocks()
%TEST_P12_BLOCKS  Runs the test model of every part block and checks it against hand calculations.
%   test_P12_blocks
%
%   FC/P12_FC_test.slx            library Fuel Cell on 2.5 Ohm      -> FC.slx test point 52.08 V / 20.84 A
%   H2Tank/P12_H2Tank_test.slx    rated H2 draw for 10 min          -> mass balance, p = m R T / V
%   DC-DC/P12_DCDC_test.slx       52.08 V in, 36 V bus, P_ref       -> I_out = eta*P/Vbus, D = Vbus/Vin
%   Battery/P12_Battery_test.slx  battery + converter, 1 kW load    -> P = 1 kW / eta_conv, V = OCV - I R, SOC by Ah
%   Motor/P12_Motor_test.slx      power profile on a 36 V bus       -> I = P_bus/Vbus (motor_inverter.m)
%   EMS/P12_EMS_test.slx          800 W step                        -> same as ems_rule.m in a loop
%   Vehicle/P12_Vehicle_test.slx  car + motor, FTP-75, 650 V bus    -> speed tracking, energy vs road-load profile

root = fileparts(mfilename('fullpath'));
evalin('base', sprintf('P12_scenario = ''1kW''; run(''%s'')', fullfile(root, 'P12_setup.m')));
P = evalin('base', 'P12_all');
ok = true;

o = runm(root, 'FC', 'P12_FC_test');
ok = check('FC stack voltage on 2.5 Ohm', o.V_fc(end), P.fc.V_test, 0.2) & ok;
ok = check('FC stack current on 2.5 Ohm', o.I_fc(end), P.fc.I_test, 0.1) & ok;
ok = check('FC H2 flow [g/s] (Faraday)', o.H2_gps(end), P.fc.N_cell * o.I_fc(end) / (2 * 96485) * 2.016 / P.fc.U_f, 1e-6) & ok;

o = runm(root, 'H2Tank', 'P12_H2Tank_test');
g = P.fc.N_cell * P.fc.I_test / (2 * 96485) * 2.016;
ok = check('H2 tank: used after 599.5 s [g]', o.H2_used(end), g * 599.5, 1e-3) & ok;
ok = check('H2 tank: mass left [g]', o.m_H2(end), P.tank.m0 - g * 599.5, 0.05) & ok;
ok = check('H2 tank: pressure [bar]', o.p_tank(end), P.tank.p_tank0 * (1 - g * 599.5 / P.tank.m0), 0.1) & ok;

o = runm(root, 'DC-DC', 'P12_DCDC_test');
ok = check('DC-DC output current', o.I_dc(end), P.dcdc.eta * P.fc.P_rated / P.dcdc.Vbus, 0.05) & ok;
ok = check('DC-DC duty cycle (buck)', o.D(end), P.dcdc.Vbus / P.fc.V_test, 0.005) & ok;

o = runm(root, 'Battery', 'P12_Battery_test');
b = P.batt;
ok = check('Battery power at 1 kW load [W]', o.P_batt(end), 1000 / min(b.eta_conv, 0.9999), 5) & ok;
x1 = b.AH1 / b.Q_pack;  beta = (1 - x1 * b.E0 / b.V1) / (1 - x1);
x = o.SOC(end) / 100;   ocv = b.E0 * x / (1 - beta * (1 - x));
ok = check('Battery terminal voltage = OCV - I R', o.V_batt(end), ocv - o.I_batt(end) * b.Rpack, 0.05) & ok;
ok = check('Battery SOC after 59.5 s (Ah counting)', o.SOC(end), b.SOC0 - mean(o.I_batt) * 59.5 / (b.Q_pack * 3600) * 100, 0.02) & ok;

o = runm(root, 'Motor', 'P12_Motor_test');
prof = evalin('base', 'P12_profile_ts');
[~, ib] = arrayfun(@(p) motor_inverter(p, P.mot), prof(:, 2));
n = min(numel(o.I_bus), numel(ib));
ok = check('Motor bus current, max |error| over the cycle', max(abs(o.I_bus(1:n) - ib(1:n))), 0, 0.2) & ok;

o = runm(root, 'EMS', 'P12_EMS_test');
Pbus = repmat([0 800 800 800 800 800 0 0 0 0], 20, 2); Pbus = Pbus(:);
pf = P.ems.P_fc_min; lp = 0; ref = zeros(numel(o.P_fc), 1);
for k = 1:numel(o.P_fc)
    [pf, lp] = ems_rule(Pbus(k), P.ems.SOC_ref, lp, pf, P.ems, P.dcdc.eta);
    ref(k) = pf;
end
ok = check('EMS output, max |error|', max(abs(o.P_fc - ref)), 0, 1e-9) & ok;

% ---- car scenario: car + motor on an ideal 650 V bus over FTP-75
evalin('base', sprintf('P12_scenario = ''car''; P12_cycle = ''''; run(''%s'')', fullfile(root, 'P12_setup.m')));
P = evalin('base', 'P12_all');
o = runm(root, 'Vehicle', 'P12_Vehicle_test');
ok = check('Car: max speed error [m/s]', max(abs(o.v - o.v_ref)), 0, 0.5) & ok;
pr = evalin('base', 'P12_profile_ts');
pb = arrayfun(@(p) motor_inverter(p, P.mot), pr(:, 2));
n = min(numel(o.P_bus), numel(pb));
e_sim = sum(max(o.P_bus(1:n), 0)) / 3600;  e_ref = sum(max(pb(1:n), 0)) / 3600;
ok = check('Car: traction energy from the bus [Wh]', e_sim, e_ref, 0.05 * e_ref) & ok;
ok = check('Car: motor speed / wheel speed = gear', median(o.w_motor(o.v > 5) ./ o.v(o.v > 5)) * P.veh.r_wheel, P.veh.gear, 0.01) & ok;

if ok, fprintf('\nAll part blocks pass.\n'); else, fprintf('\nSome checks FAILED.\n'); end
end


function o = runm(root, folder, mdl)
load_system(fullfile(root, folder, [mdl '.slx']));
so = sim(mdl);
o = struct();
for v = so.who', o.(v{1}) = so.get(v{1}); end
close_system(mdl, 0);
end


function pass = check(what, got, want, tol)
pass = abs(got - want) <= tol;
st = 'ok'; if ~pass, st = 'FAIL'; end
fprintf('  %-45s %10.4g  (expected %.4g)  %s\n', what, got, want, st);
end
