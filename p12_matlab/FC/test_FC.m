%% test_FC.m — fuel cell part on its own: polarisation curve, power, hydrogen.
% Run from p12_matlab or anywhere after P12_setup.
run(fullfile(fileparts(mfilename('fullpath')), '..', 'P12_setup.m'));
fc = P12_all.fc;
I = linspace(0, fc.i_lim * 0.99, 400);
V = fc_voltage(I, fc);
[I_r, V_r, g_r, nl_r, eta_r] = fc_stack(fc.P_rated, fc);
fprintf('FC: OCV %.1f V, rated %.2f V x %.2f A = %.0f W, curve max %.0f W\n', ...
    fc.V_ocv, V_r, I_r, fc.P_rated, fc.P_curve_max);
fprintf('    H2 at rated point %.3f g/s = %.2f NL/min, efficiency %.0f %% (LHV)\n', g_r, nl_r, eta_r * 100);
figure('Name', 'FC', 'Color', 'w'); light_theme();
yyaxis left; plot(I, V, 'LineWidth', 1.4); ylabel('Stack voltage [V]');
yyaxis right; plot(I, V .* I, 'LineWidth', 1.1); ylabel('Power [W]');
xline(fc.I_test, '--', 'test point'); grid on; xlabel('Current [A]');
title(sprintf('FC polarisation curve, %d cells', fc.N_cell));
