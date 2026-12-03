%% Profile_init.m — Project 12, power demand profile
% The real power profile from the supervisor has not arrived yet. Until then
% the profile is an EPA speed schedule (../profiles, from the app repo) turned
% into wheel power with a generic road-load model, scaled to the motor peak
% and with regeneration clipped at P_regen_peak (Motor_init.m).
% Or set cycle to a .mat/.csv file with columns t [s], P [W].

cycle  = 'FTP-75';   % 'FTP-75' | 'UDDS' | 'HWFET' | 'US06' | path to .mat/.csv
mass   = 1200;       % kg     — only shapes the trace (no vehicle model)
c_rr   = 0.012;      % -      — rolling resistance
CdA    = 0.65;       % m2     — drag area
rho    = 1.2;        % kg/m3  — air density
