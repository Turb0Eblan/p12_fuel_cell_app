function out = run_P12(varargin)
%RUN_P12  Runs the P12 power-system simulation and shows the results.
%   run_P12                         car scenario, FTP-75, Simulink model, plots, summary, saves to _exchange
%   run_P12('scenario', '1kW')      the 1 kW lab system (team values); 'car' = Mirai-class car (Car_init.m)
%   run_P12('cycle', 'US06')        another cycle: 'FTP-75' 'UDDS' 'HWFET' 'US06' or a .mat/.csv
%   run_P12('mode', 'simscape')     physical system P12_FCEV.slx (Simscape blocks per part)
%   run_P12('mode', 'script')       plain MATLAB only (no Simulink)
%   run_P12('plot', false, 'save', false)
%   out = run_P12(...)              time series and summary in a struct
%
%   Simscape mode runs P12_FCEV.slx (built by build_P12_FCEV): every part is
%   a Simscape block in its folder, the bus voltage and currents come from the
%   electrical network. It is compared with the plain MATLAB run (small
%   differences are expected: continuous network vs 1 s steps).
%   Simulink mode builds P12_System.slx if it is missing (build_P12_model),
%   runs it, and checks it against the plain MATLAB run of the same part
%   functions (P12_sim_script). Parameters: each part's *_init.m file.

opt = struct('scenario', 'car', 'cycle', '', 'mode', 'simulink', 'plot', true, 'save', true, 'rebuild', false);
for k = 1:2:numel(varargin), opt.(lower(varargin{k})) = varargin{k + 1}; end

root = fileparts(mfilename('fullpath'));
assignin('base', 'P12_cycle', opt.cycle);
assignin('base', 'P12_scenario', opt.scenario);
evalin('base', 'run(''P12_setup.m'')');   % paths, P12, P12_profile_ts, P12_T in the base workspace
addpath(root);
P = evalin('base', 'P12_all');
prof = evalin('base', 'P12_profile_ts');
name = evalin('base', 'P12_name');
t = prof(:, 1);  P_dem = prof(:, 2);

ref = P12_sim_script(P, t, P_dem);
if strcmpi(opt.mode, 'simulink')
    mdl = 'P12_System';
    if opt.rebuild || ~isfile(fullfile(root, [mdl '.slx']))
        build_P12_model();
    end
    load_system(fullfile(root, [mdl '.slx']));
    so = sim(mdl);
    out = struct('t', t, 'P_dem', P_dem);
    f = fieldnames(ref);
    for k = 1:numel(f)
        if any(strcmp(so.who, f{k}))
            v = so.get(f{k});
            out.(f{k}) = v(1:numel(t));
        end
    end
    out.H2_used = cumsum(out.H2_gps) * P.dt;
    dev = max(abs(out.P_batt - ref.P_batt)) + max(abs(out.SOC - ref.SOC)) + max(abs(out.H2_gps - ref.H2_gps));
    fprintf('Simulink vs plain MATLAB: max difference %.3g (should be ~0)\n', dev);
elseif strcmpi(opt.mode, 'simscape')
    mdl = 'P12_FCEV';
    if strcmpi(opt.scenario, '1kW'), mdl = 'P12_FCEV_1kW'; end
    if opt.rebuild || ~isfile(fullfile(root, [mdl '.slx']))
        build_P12_FCEV();
    end
    load_system(fullfile(root, [mdl '.slx']));
    so = sim(mdl);
    % logged once a second at k + 0.5 s (signals settled within step k)
    n = min(numel(so.get('SOC')), numel(t));
    out = struct('t', t(1:n));
    for f = {'P_dem','P_bus','I_bus','P_fc','I_fc','V_fc','H2_gps','H2_nlpm','D','I_dc','SOC','I_batt','V_batt','P_batt'}
        v = so.get(f{1});  out.(f{1}) = v(1:n);
    end
    for f = {'P_heat', 'p_tank', 'm_H2', 'tank_pct', 'v_ref', 'v', 'T_cmd', 'F_brake', 'w_motor'}   % extras
        if any(strcmp(so.who, f{1})), v = so.get(f{1}); out.(f{1}) = v(1:n); end
    end
    out.H2_used = cumsum(out.H2_gps) * P.dt;
    out.eta_fc = zeros(n, 1);
    on = out.H2_gps > 0;
    out.eta_fc(on) = out.V_fc(on) .* out.I_fc(on) ./ (out.H2_gps(on) * 119.96e3);
    out.unmet = zeros(n, 1);  out.curt = zeros(n, 1);   % the physical pack always supplies: check I_batt vs I_max
    h2s = sum(out.H2_gps);  h2r = sum(ref.H2_gps(1:n));
    fprintf('Simscape vs plain MATLAB: H2 %.3f g vs %.3f g (%.1f %%), SOC end %.2f vs %.2f %%, max |dSOC| %.2f %%\n', ...
        h2s, h2r, (h2s / h2r - 1) * 100, out.SOC(end), ref.SOC(n), max(abs(out.SOC - ref.SOC(1:n))));
    if isfield(out, 'v')
        fprintf('Car: speed error max %.2f m/s (rms %.2f), friction brakes %.0f Wh\n', max(abs(out.v - out.v_ref)), ...
            rms(out.v - out.v_ref), -sum(out.F_brake .* out.v) / 3600);
    end
    if isfield(out, 'p_tank')
        fprintf('H2 tank (Simscape Gas): %.1f -> %.1f bar, %.1f g left; FC heat to remove: max %.0f W\n', ...
            out.p_tank(1), out.p_tank(end), out.m_H2(end), max(out.P_heat));
    end
    lim = P.batt.I_max;
    if max(out.I_batt) > lim || min(out.SOC) < P.batt.SOC_min || max(out.SOC) > P.batt.SOC_max
        fprintf('  WARNING: battery outside its limits (I max %.1f A vs %g A, SOC %.1f-%.1f %%)\n', ...
            max(out.I_batt), lim, min(out.SOC), max(out.SOC));
    end
else
    out = ref;
end
out.mode = opt.mode;
out.cycle = name;
out.summary = summarise(P, out);
print_summary(P, out);

if opt.save
    ex = fullfile(root, '_exchange');
    if ~isfolder(ex), mkdir(ex); end
    res = out; params = P; %#ok<NASGU>
    v = 1;
    while isfile(fullfile(ex, sprintf('P12_System_output_v%d.mat', v))), v = v + 1; end
    fn = fullfile(ex, sprintf('P12_System_output_v%d.mat', v));
    save(fn, 'res', 'params');
    fprintf('Saved %s\n', fn);
end
if opt.plot, plot_results(P, out); end
end


function S = summarise(P, o)
dist = NaN;
S.duration_s = o.t(end);
S.E_traction_Wh = sum(max(o.P_dem, 0)) / 3600;
S.E_fc_Wh = sum(o.P_fc) / 3600;
S.P_fc_peak_W = max(o.P_fc);
S.I_fc_peak_A = max(o.I_fc);
S.V_fc_min_V = min(o.V_fc);
S.H2_g = sum(o.H2_gps) * P.dt;
S.H2_NL = S.H2_g / 2.016 * 22.414;
S.H2_tank_left_pct = (P.fc.m_tank - S.H2_g) / P.fc.m_tank * 100;
S.eta_fc_mean_pct = S.E_fc_Wh * 3600 / (S.H2_g * 119.96e3) * 100;
S.I_batt_max_A = max(o.I_batt);
S.I_batt_charge_A = -min(o.I_batt);
S.SOC_min_pct = min(o.SOC);
S.SOC_end_pct = o.SOC(end) - o.I_batt(end) / (P.batt.Q_pack * 3600) * 100;
S.unmet_Wh = sum(o.unmet) / 3600;
S.not_absorbed_Wh = sum(o.curt) / 3600;
S.I_bus_max_A = max(o.I_bus);
S.D_dcdc_mean = mean(o.D(o.P_fc > 1));
S.distance_km = dist;
end


function print_summary(P, o)
S = o.summary;
fprintf('\nP12 power system - %s, %d s, %s mode\n', o.cycle, S.duration_s, o.mode);
fprintf('  Fuel cell : peak %.0f W, %.1f A, min %.1f V, energy %.1f Wh, mean efficiency %.0f %% (LHV)\n', ...
    S.P_fc_peak_W, S.I_fc_peak_A, S.V_fc_min_V, S.E_fc_Wh, S.eta_fc_mean_pct);
fprintf('  Hydrogen  : %.2f g = %.1f NL, tank left %.1f %% of %g g\n', S.H2_g, S.H2_NL, S.H2_tank_left_pct, P.fc.m_tank);
fprintf('  DC/DC     : %s, %g V bus, mean duty %.2f\n', P.dcdc.mode, P.dcdc.Vbus, S.D_dcdc_mean);
fprintf('  Battery   : I max %.1f A (limit %g A), charge %.1f A, SOC min %.1f %%, end %.2f %%\n', ...
    S.I_batt_max_A, P.batt.I_max, S.I_batt_charge_A, S.SOC_min_pct, S.SOC_end_pct);
fprintf('  Bus       : I max %.1f A, demand not supplied %.2f Wh, braking not absorbed %.2f Wh\n', ...
    S.I_bus_max_A, S.unmet_Wh, S.not_absorbed_Wh);
if P.fc.V_test / P.fc.N_cell > 1.0
    fprintf(['  CHECK     : FC test point %.2f V / %d cells = %.3f V per cell (above ~1 V is not physical\n' ...
             '              for a loaded PEM cell; Eoc, A, Ri in FC_init.m are placeholders)\n'], ...
        P.fc.V_test, P.fc.N_cell, P.fc.V_test / P.fc.N_cell);
end
end


function plot_results(P, o)
c = struct('ink', [.09 .09 .11], 'fc', [.12 .37 .75], 'batt', [.09 .54 .29], 'dc', [.88 .48 .08], 'mot', [.81 .18 .16]);
fig = figure('Name', ['P12 - ' o.cycle], 'Color', 'w', 'Position', [80 80 1100 850]);
light_theme(fig);
tl = tiledlayout(4, 1, 'TileSpacing', 'compact');
title(tl, sprintf('P12 power system - %s (%s)', o.cycle, o.mode));
nexttile; hold on; grid on
plot(o.t, o.P_dem, 'Color', c.ink); plot(o.t, o.P_fc, 'Color', c.fc, 'LineWidth', 1.2); plot(o.t, o.P_batt, 'Color', c.batt);
ylabel('Power [W]'); legend('P_{motor demand}', 'P_{FC}', 'P_{batt}', 'Location', 'northeast', 'Orientation', 'horizontal');
nexttile; hold on; grid on
plot(o.t, o.SOC, 'Color', c.batt, 'LineWidth', 1.2); yline(P.ems.SOC_ref, '--', 'Color', [.4 .4 .4]);
ylabel('SOC [%]');
nexttile; hold on; grid on
plot(o.t, o.I_fc, 'Color', c.fc); plot(o.t, o.I_batt, 'Color', c.batt); plot(o.t, o.I_dc, 'Color', c.dc); plot(o.t, o.I_bus, 'Color', c.mot);
ylabel('Current [A]'); legend('I_{FC}', 'I_{batt}', 'I_{DC/DC out}', 'I_{bus motor}', 'Location', 'northeast', 'Orientation', 'horizontal');
nexttile; grid on
yyaxis left; plot(o.t, o.H2_used, 'Color', c.fc, 'LineWidth', 1.2); ylabel('H_2 used [g]');
yyaxis right; plot(o.t, o.H2_nlpm, 'Color', [.45 .45 .45]); ylabel('H_2 flow [NL/min]');
xlabel('Time [s]');
end
