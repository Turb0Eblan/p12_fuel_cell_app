function [P_bus, I_bus, P_mel] = motor_inverter(P_dem, m)
%MOTOR_INVERTER  Mapped motor/generator + inverter, driven by a power demand.
%   [P_bus, I_bus, P_mel] = motor_inverter(P_dem, m)
%
%   P_dem  shaft power demand [W] (+ traction, - regenerative braking)
%   m      struct from P12_params (P.mot): eta_inv, P_aux, Vbus
%
%   traction: P_mel = P_dem / eta_inv     regen: P_mel = P_dem * eta_inv
%   P_bus = P_mel + P_aux,  I_bus = P_bus / Vbus  (+ = drawn from the bus)

if P_dem >= 0
    P_mel = P_dem / m.eta_inv;
else
    P_mel = P_dem * m.eta_inv;
end
P_bus = P_mel + m.P_aux;
I_bus = P_bus / m.Vbus;
end
