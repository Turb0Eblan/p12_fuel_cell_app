function [P_b, I_b, V_b, SOC_next, unmet, curt] = battery_pack(P_req, SOC, b, dt)
%BATTERY_PACK  Rint battery pack with current and SOC limits, one time step.
%   [P_b, I_b, V_b, SOC_next, unmet, curt] = battery_pack(P_req, SOC, b, dt)
%
%   P_req  power asked from the pack [W] (+ discharge, - charge)
%   SOC    state of charge now [%]
%   b      struct from P12_params (P.batt)
%   dt     time step [s]
%
%   V = E0 - I*R,  P = V*I  ->  I = (E0 - sqrt(E0^2 - 4 R P)) / (2 R)
%   Limits: I <= I_max, -I <= I_chg_max (if given); no discharge at SOC_min, no charge at SOC_max.
%   unmet = demand the pack could not deliver [W], curt = braking power it
%   could not absorb [W].

E0 = b.E0; R = b.Rpack; Imax = b.I_max;
if SOC <= b.SOC_min
    p_dis = 0;
else
    p_dis = (E0 - Imax*R) * Imax;
end
Ichg = Imax;
if isfield(b, 'I_chg_max'), Ichg = b.I_chg_max; end
if SOC >= b.SOC_max
    p_chg = 0;
else
    p_chg = (E0 + Ichg*R) * Ichg;
end
P_b = min(max(P_req, -p_chg), p_dis);
I_b = (E0 - sqrt(max(E0^2 - 4*R*P_b, 0))) / (2*R);
V_b = E0 - I_b*R;
SOC_next = SOC - I_b * dt / (b.Q_pack * 3600) * 100;
unmet = max(P_req - P_b, 0);
curt = max(P_b - P_req, 0);
end
