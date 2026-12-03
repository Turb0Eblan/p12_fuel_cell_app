%% test_EMS.m — EMS on its own: fuel cell response to a 0 -> 800 W -> 0 bus step.
run(fullfile(fileparts(mfilename('fullpath')), '..', 'P12_setup.m'));
n = 200; Pbus = zeros(n, 1); Pbus(20:120) = 800;
Pfc = zeros(n, 1); lpf = 0; p = P12_all.ems.P_fc_min;
for k = 1:n
    [p, lpf] = ems_rule(Pbus(k), P12_all.ems.SOC_ref, lpf, p, P12_all.ems, P12_all.dcdc.eta);
    Pfc(k) = p;
end
fprintf('EMS: tau %g s, ramp %g W/s, FC reaches %.0f W after 100 s of an 800 W step\n', ...
    P12_all.ems.tau, P12_all.ems.ramp, Pfc(120));
figure('Name', 'EMS', 'Color', 'w'); light_theme();
stairs(Pbus); hold on; stairs(Pfc, 'LineWidth', 1.3); grid on;
xlabel('Time [s]'); ylabel('Power [W]'); legend('bus demand', 'fuel cell'); title('EMS step response');
