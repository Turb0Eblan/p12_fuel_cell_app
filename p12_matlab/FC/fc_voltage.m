function V = fc_voltage(I, fc)
%FC_VOLTAGE  Stack voltage on the polarisation curve (vectorised).
%   V = N*[E_oc - A*ln(max(I,i0)/i0) + B*ln(1 - I/i_lim)] - Ri*I
%   or, if fc has a measured curve (fields I_curve, V_curve), interpolation in it.
if isfield(fc, 'I_curve') && ~isempty(fc.I_curve)
    V = interp1(fc.I_curve, fc.V_curve, min(max(I, 0), fc.I_curve(end)), 'pchip');
    return
end
x = min(I ./ fc.i_lim, 0.999999);
act = fc.A * log(max(I, fc.i0) ./ fc.i0);
conc = -fc.B_conc * log(1 - x);
V = fc.N_cell .* (fc.E_oc - act - conc) - fc.Ri .* I;
end
