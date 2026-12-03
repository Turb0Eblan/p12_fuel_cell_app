function ok = test_P12_blocks()
%TEST_P12_BLOCKS  Runs the test model of every part block and checks it against hand calculations.
%   test_P12_blocks
%
%   FC/P12_FC_test.slx            stack on the 2.5 Ohm load      -> FC.slx test point 52.08 V / 20.84 A
%   DC-DC/P12_DCDC_test.slx       52.08 V in, 36 V bus, P_ref    -> I_out = eta*P/Vbus, D = Vbus/Vin
%   Battery/P12_Battery_test.slx  pack + converter, 1 kW load    -> I = (E0 - sqrt(E0^2-4R P))/(2R)
%   Motor/P12_Motor_test.slx      power profile on a 36 V bus    -> I = P_bus/Vbus (motor_inverter.m)
%   EMS/P12_EMS_test.slx          800 W step                     -> same as ems_rule.m in a loop

root = fileparts(mfilename('fullpath'));
evalin('base', sprintf('run(''%s'')', fullfile(root, 'P12_setup.m')));
P = evalin('base', 'P12_all');
ok = true;

o = runm(root, 'FC', 'P12_FC_test');
ok = check('FC stack voltage on 2.5 Ohm', o.V_fc(end), P.fc.V_test, 0.1) & ok;
ok = check('FC stack current on 2.5 Ohm', o.I_fc(end), P.fc.I_test, 0.05) & ok;
ok = check('FC H2 flow [g/s]', o.H2_gps(end), P.fc.N_cell * P.fc.I_test / (2 * 96485) * 2.016 / P.fc.U_f, 1e-4) & ok;

o = runm(root, 'DC-DC', 'P12_DCDC_test');
ok = check('DC-DC output current', o.I_dc(end), P.dcdc.eta * P.fc.P_rated / P.dcdc.Vbus, 0.05) & ok;
ok = check('DC-DC duty cycle (buck)', o.D(end), P.dcdc.Vbus / P.fc.V_test, 0.005) & ok;

o = runm(root, 'Battery', 'P12_Battery_test');
Pb = 1000 / P.batt.eta_conv;
Ib = (P.batt.E0 - sqrt(P.batt.E0^2 - 4 * P.batt.Rpack * Pb)) / (2 * P.batt.Rpack);
ok = check('Battery current at 1 kW', o.I_batt(end), Ib, 0.05) & ok;
ok = check('Battery terminal voltage', o.V_batt(end), P.batt.E0 - Ib * P.batt.Rpack, 0.05) & ok;
ok = check('Battery SOC after 59.5 s (last sample)', o.SOC(end), P.batt.SOC0 - Ib * 59.5 / (P.batt.Q_pack * 3600) * 100, 0.01) & ok;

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
