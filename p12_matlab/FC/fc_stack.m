function [I, V, h2_gps, h2_nlpm, eta] = fc_stack(P_fc, fc)
%FC_STACK  Fuel cell stack operating point and hydrogen use for a requested power.
%   [I, V, h2_gps, h2_nlpm, eta] = fc_stack(P_fc, fc)
%
%   P_fc  requested stack power [W]
%   fc    struct from P12_params (P.fc)
%
%   Polarisation curve (same form as the Simscape Fuel Cell block, plus a
%   concentration term so the voltage collapses at i_lim):
%       V(I) = N*[E_oc - A*ln(I/i0) + B*ln(1 - I/i_lim)] - Ri*I
%   The current is read from the rising branch of the P-I table built in
%   P12_params (fc.I_tab, fc.P_tab). Hydrogen from Faraday's law:
%       n_H2 = N*I/(2F)/U_f   [mol/s]
%   Works in MATLAB and inside a Simulink MATLAB Function block.

F = 96485; M_H2 = 2.016; VM = 22.414; LHV = 119.96e3;   % C/mol, g/mol, L/mol, J/g

P = min(max(P_fc, 0), fc.P_curve_max);
I = interp1(fc.P_tab, fc.I_tab, P, 'linear');
V = fc_voltage(I, fc);
h2_mol = fc.N_cell * I / (2*F) / fc.U_f;
h2_gps = h2_mol * M_H2;
h2_nlpm = h2_mol * VM * 60;
if h2_gps > 0
    eta = V * I / (h2_gps * LHV);
else
    eta = 0;
end
end
