function [P_out, I_out, D, I_in] = dcdc_avg(P_in, V_in, d)
%DCDC_AVG  Averaged DC/DC converter (constant efficiency, no switching).
%   [P_out, I_out, D, I_in] = dcdc_avg(P_in, V_in, d)
%
%   P_in  power from the fuel cell [W]
%   V_in  fuel cell voltage [V]
%   d     struct from P12_params (P.dcdc): eta, Vbus
%
%   P_out = eta * P_in,  I_out = P_out / Vbus,  I_in = P_in / V_in
%   Ideal duty cycle (continuous conduction):
%     buck  (Vbus < V_in): D = Vbus / V_in
%     boost (Vbus > V_in): D = 1 - V_in / Vbus

P_out = d.eta * P_in;
I_out = P_out / d.Vbus;
if V_in > 0
    I_in = P_in / V_in;
    if d.Vbus < V_in
        D = d.Vbus / V_in;
    else
        D = 1 - V_in / d.Vbus;
    end
else
    I_in = 0;
    D = 0;
end
end
