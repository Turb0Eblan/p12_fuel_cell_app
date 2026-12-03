%% test_DCDC.m — DC/DC part on its own: output current and duty cycle along the FC curve.
run(fullfile(fileparts(mfilename('fullpath')), '..', 'P12_setup.m'));
Pin = linspace(10, P12_all.fc.P_rated, 100);
Iout = zeros(size(Pin)); D = Iout;
for k = 1:numel(Pin)
    [~, Vfc] = fc_stack(Pin(k), P12_all.fc);
    [~, Iout(k), D(k)] = dcdc_avg(Pin(k), Vfc, P12_all.dcdc);
end
fprintf('DC/DC %s, eta %.2f, %g V bus: at %.0f W in -> %.1f A out, D = %.2f\n', ...
    P12_all.dcdc.mode, P12_all.dcdc.eta, P12_all.dcdc.Vbus, Pin(end), Iout(end), D(end));
figure('Name', 'DC-DC', 'Color', 'w'); light_theme();
yyaxis left; plot(Pin, Iout, 'LineWidth', 1.4); ylabel('I_{out} [A]');
yyaxis right; plot(Pin, D, 'LineWidth', 1.1); ylabel('Duty cycle D');
grid on; xlabel('FC power in [W]'); title(['Averaged ' P12_all.dcdc.mode ' converter']);
