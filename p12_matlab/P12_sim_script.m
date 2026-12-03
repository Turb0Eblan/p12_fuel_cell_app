function out = P12_sim_script(P, t, P_dem)
%P12_SIM_SCRIPT  The whole power system in plain MATLAB (no Simulink), 1 s steps.
%   out = P12_sim_script(P, t, P_dem)
%
%   Calls the same part functions as the Simulink model P12_System.slx:
%   motor_inverter -> ems_rule -> fc_stack -> dcdc_avg -> battery_pack.
%   Use it as the reference to check the Simulink run, or when Simulink is
%   not available.

n = numel(P_dem);
names = {'P_bus','I_bus','P_fc','I_fc','V_fc','H2_gps','H2_nlpm','eta_fc','P_dc','I_dc','D', ...
         'P_batt','I_batt','V_batt','SOC','unmet','curt'};
for k = 1:numel(names), out.(names{k}) = zeros(n, 1); end
soc = P.batt.SOC0;  lpf = 0;  pfc = P.ems.P_fc_min;
for i = 1:n
    [pbus, ibus] = motor_inverter(P_dem(i), P.mot);
    [pfc, lpf] = ems_rule(pbus, soc, lpf, pfc, P.ems, P.dcdc.eta);
    [ifc, vfc, g, nl, eta] = fc_stack(pfc, P.fc);
    [pdc, idc, D] = dcdc_avg(pfc, vfc, P.dcdc);
    [pb, ib, vb, soc_next, un, cu] = battery_pack(pbus - pdc, soc, P.batt, P.dt);
    vals = {pbus, ibus, pfc, ifc, vfc, g, nl, eta, pdc, idc, D, pb, ib, vb, soc, un, cu};
    for k = 1:numel(names), out.(names{k})(i) = vals{k}; end
    soc = soc_next;
end
out.t = t(:);
out.P_dem = P_dem(:);
out.H2_used = cumsum(out.H2_gps) * P.dt;
end
