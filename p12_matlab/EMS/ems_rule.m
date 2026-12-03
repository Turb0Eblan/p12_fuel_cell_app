function [P_fc, lpf] = ems_rule(P_bus, SOC, lpf_prev, P_fc_prev, e, eta_dc)
%EMS_RULE  Rule-based fuel cell / battery split, one time step (1 s).
%   [P_fc, lpf] = ems_rule(P_bus, SOC, lpf_prev, P_fc_prev, e, eta_dc)
%
%   The fuel cell follows the bus demand filtered over tau seconds, plus a
%   SOC correction, inside [P_fc_min, P_fc_max] and a ramp limit. The
%   battery covers the rest (see battery_pack).
%
%   lpf  = lpf_prev + (max(P_bus,0) - lpf_prev) / tau
%   ref  = lpf / eta_dc + k_soc * (SOC_ref - SOC), clipped to [P_fc_min, P_fc_max]
%   P_fc = P_fc_prev + clip(ref - P_fc_prev, -ramp, +ramp)
%
%   This strategy is an illustration for the app and this shell, not a
%   team decision. e = struct from P12_params (P.ems).

lpf = lpf_prev + (max(P_bus, 0) - lpf_prev) / max(e.tau, 1);
ref = lpf / eta_dc + e.k_soc * (e.SOC_ref - SOC);
ref = min(max(ref, e.P_fc_min), e.P_fc_max);
P_fc = P_fc_prev + min(max(ref - P_fc_prev, -e.ramp), e.ramp);
end
