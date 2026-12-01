"""Fuel cell stack: polarisation curve and hydrogen use.

Stack voltage (same form as the Simscape Fuel Cell block, plus a concentration term
so the voltage collapses at i_lim):

    V(I) = N * [E_oc - A * ln(I / i0) + B * ln(1 - I / i_lim)] - R_i * I      (I >= i0)

Hydrogen (Faraday):  n_H2 = N * I / (2 F) / U_f   [mol/s]
"""
import math

import numpy as np

F = 96485.0        # C/mol
M_H2 = 2.016       # g/mol
VM = 22.414        # L/mol at 0 C, 1 atm (normal litres)
LHV = 119.96       # kJ/g, lower heating value of H2


def _cell_losses(I, A, i0, B, i_lim):
    I = np.asarray(I, float)
    act = A * np.log(np.maximum(I, i0) / i0)
    x = np.clip(I / i_lim, 0.0, 0.999999)
    conc = -B * np.log(1.0 - x)
    return act + conc


def fit_eoc(N, A, i0, R_i, B, i_lim, I, V):
    """E_oc per cell so that V(I) equals the given rated / measured point."""
    return (V + R_i * I) / N + float(_cell_losses(I, A, i0, B, i_lim))


def h2_gps(N, I, U_f=1.0):
    """Hydrogen mass flow in g/s."""
    return N * np.asarray(I, float) / (2 * F) * M_H2 / max(U_f, 1e-6)


def nlpm(N, I, U_f=1.0):
    """Hydrogen flow in normal litres per minute (0 C, 1 atm)."""
    return N * np.asarray(I, float) / (2 * F) / max(U_f, 1e-6) * VM * 60


class Curve:
    def __init__(self, N, E_oc, A, i0, R_i, B, i_lim):
        self.N, self.E_oc, self.A, self.i0, self.R_i, self.B, self.i_lim = N, E_oc, A, i0, R_i, B, i_lim
        I = np.linspace(0.0, i_lim * 0.999, 1500)
        V = np.maximum(self.v(I), 0.0)
        P = V * I
        k = int(np.argmax(P))
        self.I, self.V, self.P = I, V, P
        self.k = max(k, 1)
        self.p_max = float(P[k])
        self.i_pmax = float(I[k])

    def v(self, I):
        I = np.asarray(I, float)
        out = self.N * (self.E_oc - _cell_losses(I, self.A, self.i0, self.B, self.i_lim)) - self.R_i * I
        return float(out) if out.ndim == 0 else out

    def current(self, P):
        """Stack current for the requested power (rising branch of the P-I curve).
        Power above the curve maximum is clipped to it."""
        P = np.clip(np.asarray(P, float), 0.0, self.p_max)
        return np.interp(P, self.P[:self.k + 1], self.I[:self.k + 1])

    def efficiency(self, I, U_f=1.0):
        """Stack efficiency on LHV: P / (m_H2 * LHV)."""
        I = np.asarray(I, float)
        g = h2_gps(self.N, I, U_f)
        with np.errstate(divide="ignore", invalid="ignore"):
            e = np.where(g > 0, self.v(I) * I / (g * LHV * 1000), 0.0)
        return e


def describe(N, E_oc, A, i0, R_i, B, i_lim):
    return (f"V = {N} x [{E_oc:.4g} - {A:g} ln(I/{i0:g}) + {B:g} ln(1 - I/{i_lim:g})] - {R_i:g} I")


if __name__ == "__main__":
    c = Curve(48, 1.3, 0.03, 0.005, 0.01, 0.03, 74)
    print(c.p_max, c.i_pmax, math.isfinite(c.v(10)))
