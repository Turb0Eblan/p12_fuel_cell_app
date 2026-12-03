%% test_Motor.m — motor part on its own: bus power and current over the power profile.
run(fullfile(fileparts(mfilename('fullpath')), '..', 'P12_setup.m'));
t = P12_profile_ts(:, 1); Pd = P12_profile_ts(:, 2);
Pb = zeros(size(Pd)); Ib = Pb;
for k = 1:numel(Pd), [Pb(k), Ib(k)] = motor_inverter(Pd(k), P12_all.mot); end
fprintf('Motor (%s): peak %.0f W shaft -> %.1f A from the bus, regen %.0f W -> %.1f A back\n', ...
    P12_name, max(Pd), max(Ib), -min(Pd), -min(Ib));
figure('Name', 'Motor', 'Color', 'w'); light_theme();
plot(t, Pd, t, Pb); grid on; xlabel('Time [s]'); ylabel('Power [W]');
legend('shaft demand', 'from the bus'); title(['Motor + inverter, ' P12_name]);
