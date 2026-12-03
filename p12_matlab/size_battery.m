function R = size_battery(varargin)
%SIZE_BATTERY  Smallest battery that lets the fuel cell run at a (nearly) constant power.
%   size_battery                          car scenario, FTP-75 + HWFET + US06
%   size_battery('cycles', {'US06'})
%   R = size_battery(...)                 results table
%
%   The professor's question: for the power demanded by the motor on the
%   profile, what is the smallest battery (in energy) that still lets the
%   fuel cell current stay almost constant?
%
%   The EMS (ems_rule.m) averages the bus demand over tau seconds and limits
%   the fuel cell power slope to ramp W/s: the larger tau and the smaller the
%   ramp, the steadier the fuel cell and the more the battery has to cover.
%   For each (tau, ramp) the pack (team cell, Ns in series from Car_init.m) gets more
%   parallel strings Np until, on every cycle, the whole demand is supplied
%   (no current, power or SOC limit is hit). Plain MATLAB runs (P12_sim_script).
%
%   Result: plot "battery size vs fuel cell steadiness" and a table; the value
%   for the (tau, ramp) used in Car_init.m is the recommended Np.

opt = struct('scenario', 'car', 'cycles', {{'FTP-75', 'HWFET', 'US06'}}, ...
             'tau', [5 30 120 300 1200], 'ramp', [20 100 500 2000 10000], 'Np_max', 80, 'plot', true);
for k = 1:2:numel(varargin), opt.(lower(varargin{k})) = varargin{k + 1}; end

root = fileparts(mfilename('fullpath'));
evalin('base', sprintf('P12_scenario = ''%s'';', opt.scenario));
evalin('base', sprintf('run(''%s'')', fullfile(root, 'P12_setup.m')));
P0 = evalin('base', 'P12_all');
prof = cell(size(opt.cycles));
for c = 1:numel(opt.cycles)
    [t, p] = P12_profile(P0, opt.cycles{c});
    prof{c} = struct('t', t, 'p', p);
end

[TT, RR] = ndgrid(opt.tau, opt.ramp);
n = numel(TT);
R = table(TT(:), RR(:), nan(n, 1), nan(n, 1), nan(n, 1), nan(n, 1), nan(n, 1), nan(n, 1), ...
    'VariableNames', {'tau_s', 'ramp_Wps', 'Np', 'E_kWh', 'E_used_kWh', 'P_batt_max_kW', 'I_fc_std_A', 'dIfc_max_As'});
fprintf('Battery sizing, %s scenario, cell %.2f V %.1f Ah %g A, %d in series, cycles: %s\n', ...
    opt.scenario, P0.batt.V_cell, P0.batt.Q_cell, P0.batt.I_cell_max, P0.batt.Ns, strjoin(opt.cycles, ', '));
fprintf('  %6s %7s | %4s %7s %9s %10s | %11s %10s\n', 'tau', 'ramp', 'Np', 'pack', 'E used', 'P batt max', 'I_fc std', 'dI_fc max');
for i = 1:n
    P = P0;  P.ems.tau = R.tau_s(i);  P.ems.ramp = R.ramp_Wps(i);
    for Np = 1:opt.Np_max
        P.batt = pack(P0.batt, Np);
        ok = true;  st = 0;  dI = 0;  pb = 0;  eu = 0;
        for c = 1:numel(prof)
            o = P12_sim_script(P, prof{c}.t, prof{c}.p);
            if sum(o.unmet) > 1e-6, ok = false; break; end
            st = max(st, std(o.I_fc));  dI = max(dI, max(abs(diff(o.I_fc))));
            pb = max(pb, max(o.P_batt));
            eu = max(eu, (max(o.SOC) - min(o.SOC)) / 100 * P.batt.E_kWh);   % energy window used
        end
        if ok, break; end
    end
    if ok
        R.Np(i) = Np;  R.E_kWh(i) = P.batt.E_kWh;  R.E_used_kWh(i) = eu;  R.P_batt_max_kW(i) = pb / 1e3;
        R.I_fc_std_A(i) = st;  R.dIfc_max_As(i) = dI;
    end
    fprintf('  %4g s %5g W/s | %4g %5.1f kWh %5.2f kWh %7.1f kW | %8.1f A %7.1f A/s\n', R.tau_s(i), R.ramp_Wps(i), ...
        R.Np(i), R.E_kWh(i), R.E_used_kWh(i), R.P_batt_max_kW(i), R.I_fc_std_A(i), R.dIfc_max_As(i));
end
k = find(R.tau_s == P0.ems.tau & R.ramp_Wps == P0.ems.ramp, 1);
if ~isempty(k)
    fprintf(['EMS in Car_init.m (tau %g s, ramp %g W/s) -> recommended batt.Np = %d: %.1f kWh, %d cells,\n' ...
             '  of which only %.2f kWh are actually cycled: the pack size is set by POWER (%.0f kW peak).\n'], ...
        P0.ems.tau, P0.ems.ramp, R.Np(k), R.E_kWh(k), R.Np(k) * P0.batt.Ns, R.E_used_kWh(k), R.P_batt_max_kW(k));
end

if opt.plot
    fig = figure('Name', 'P12 battery sizing', 'Position', [100 100 1000 430]);
    light_theme(fig);
    subplot(1, 2, 1); hold on; grid on;
    for r = opt.ramp
        q = R.ramp_Wps == r;
        plot(R.I_fc_std_A(q), R.E_kWh(q), 'o-', 'LineWidth', 1.4, 'DisplayName', sprintf('ramp %g W/s', r));
    end
    xlabel('fuel cell current std [A]  (left = steadier)'); ylabel('smallest battery [kWh]');
    title('Battery size vs fuel cell steadiness'); legend('Location', 'best');
    subplot(1, 2, 2); hold on; grid on;
    for r = opt.ramp
        q = R.ramp_Wps == r;
        plot(R.I_fc_std_A(q), R.E_used_kWh(q), 's--', 'LineWidth', 1.4, 'DisplayName', sprintf('ramp %g W/s', r));
    end
    xlabel('fuel cell current std [A]'); ylabel('energy actually cycled [kWh]');
    title(sprintf('Energy window used (%s)', strjoin(opt.cycles, ' + ')));
    ex = fullfile(root, '_exchange');
    if ~isfolder(ex), mkdir(ex); end
    exportgraphics(fig, fullfile(ex, 'size_battery.png'));
end
end


function b = pack(b, Np)
% battery pack with Np parallel strings of the cell in b
b.Np = Np;  b.E0 = b.Ns * b.V_cell;  b.Rpack = b.Ns * b.R_cell / Np;  b.Q_pack = Np * b.Q_cell;
b.I_max = Np * b.I_cell_max;  b.I_chg_max = Np * b.I_cell_chg_max;  b.E_kWh = b.E0 * b.Q_pack / 1000;
end
