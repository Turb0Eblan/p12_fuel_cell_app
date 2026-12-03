function V = fc_voltage(I, fc)
%FC_VOLTAGE  Stack voltage on the polarisation curve (vectorised).
%   V = N*[E_oc - A*ln(max(I,i0)/i0) + B*ln(1 - I/i_lim)] - Ri*I
x = min(I ./ fc.i_lim, 0.999999);
act = fc.A * log(max(I, fc.i0) ./ fc.i0);
conc = -fc.B_conc * log(1 - x);
V = fc.N_cell .* (fc.E_oc - act - conc) - fc.Ri .* I;
end
