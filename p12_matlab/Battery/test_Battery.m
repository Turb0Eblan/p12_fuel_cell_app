%% test_Battery.m — battery part on its own: terminal voltage vs power, test load point.
run(fullfile(fileparts(mfilename('fullpath')), '..', 'P12_setup.m'));
b = P12_all.batt;
Pq = linspace(-1500, 1500, 301);
V = zeros(size(Pq)); I = V; Pa = V;
for k = 1:numel(Pq)
    [Pa(k), I(k), V(k)] = battery_pack(Pq(k), 50, b, 1);
end
[~, I1, V1] = battery_pack(1000, 50, b, 1);
fprintf('Battery %dS%dP: E0 %.1f V, R %.1f mOhm, Q %.1f Ah; at 1 kW: %.1f A, %.1f V\n', ...
    b.Ns, b.Np, b.E0, b.Rpack * 1000, b.Q_pack, I1, V1);
figure('Name', 'Battery', 'Color', 'w'); light_theme();
plot(Pq, V, 'LineWidth', 1.4); hold on; plot(Pq, Pa / 30, ':');
grid on; xlabel('Requested power [W] (+ discharge)'); ylabel('Terminal voltage [V]');
legend('V_{batt}', 'delivered power / 30', 'Location', 'best');
title('Battery pack, Rint model with current limit');
