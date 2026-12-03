%% P12_setup.m — puts everything P12_System.slx needs into the base workspace.
% Runs automatically when the model starts (Model Properties -> Callbacks ->
% InitFcn), and from run_P12. Set P12_scenario ('car' default | '1kW') and
% P12_cycle in the base workspace first to
% choose another profile ('FTP-75', 'UDDS', 'HWFET', 'US06' or a .mat/.csv).

p12_root__ = fileparts(mfilename('fullpath'));
addpath(p12_root__, fullfile(p12_root__, 'FC'), fullfile(p12_root__, 'Battery'), ...
        fullfile(p12_root__, 'DC-DC'), fullfile(p12_root__, 'Motor'), ...
        fullfile(p12_root__, 'EMS'), fullfile(p12_root__, 'Profile'), fullfile(p12_root__, 'H2Tank'), fullfile(p12_root__, 'Car'), fullfile(p12_root__, 'Vehicle'));
if ~exist('P12_scenario', 'var') || isempty(P12_scenario), P12_scenario = 'car'; end
P12_all = P12_params(P12_scenario);
if ~exist('P12_cycle', 'var') || isempty(P12_cycle), P12_cycle = P12_all.prof.cycle; end
[P12_t__, P12_Pdem__, P12_v__, P12_name] = P12_profile(P12_all, P12_cycle);
P12_profile_ts = [P12_t__ P12_Pdem__];     % From Workspace block: [t P_dem]
if isempty(P12_v__), P12_v__ = zeros(size(P12_t__)); end
P12_speed_ts = [P12_t__ P12_v__];          % From Workspace block: [t v] (car model)
P12_T = P12_t__(end);                      % stop time [s]
% Numeric-only copy for the MATLAB Function blocks
P12 = struct('dt', P12_all.dt, 'fc', P12_all.fc, 'batt', P12_all.batt, ...
             'dcdc', rmfield(P12_all.dcdc, 'mode'), 'mot', P12_all.mot, 'ems', P12_all.ems, ...
             'fclib', P12_all.fclib, 'tank', P12_all.tank, 'veh', P12_all.veh);
clear p12_root__ P12_t__ P12_Pdem__ P12_v__
