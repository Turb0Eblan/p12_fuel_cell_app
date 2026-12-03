%% H2Tank_init.m — Project 12, hydrogen tank (shared)
% Parameters of H2Tank/P12_H2Tank.slx (Simscape Gas library):
% a constant-volume chamber filled with hydrogen, drained by the fuel cell
% consumption, with a pressure regulator that feeds the stack.
% The amount of usable hydrogen is m_tank in FC/FC_init.m; the tank volume
% follows from it: V = m R T / p.

p_tank0   = 200;       % bar  — initial tank pressure (compressed-gas cylinder, PLACEHOLDER)
T_tank    = 293.15;    % K    — tank temperature (tank kept at ambient)

% Hydrogen as a perfect gas (Gas Properties (G) block)
R_H2      = 4.1242;    % kJ/(kg*K) — specific gas constant
cp_H2     = 14.31;     % kJ/(kg*K) — specific heat at 20 C
mu_H2     = 8.8;       % uPa*s     — dynamic viscosity
k_H2      = 182;       % mW/(m*K)  — thermal conductivity
