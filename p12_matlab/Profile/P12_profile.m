function [t, P_dem, v, name] = P12_profile(P, cycle)
%P12_PROFILE  Motor shaft power demand, one value per second.
%   [t, P_dem, v, name] = P12_profile(P)          cycle from Profile_init.m
%   [t, P_dem, v, name] = P12_profile(P, cycle)   'FTP-75' | 'UDDS' | 'HWFET' | 'US06'
%                                                 or a .mat / .csv file (t [s], P [W])
%   v is the speed [m/s] for EPA cycles, [] for a power file.
%   1 kW scenario: the trace is scaled to P.mot.P_peak. Car scenario: real road-load
%   power of the car (P.veh) at the motor shaft. Regeneration is clipped at -P.mot.P_regen.

if nargin < 2 || isempty(cycle), cycle = P.prof.cycle; end
root = fileparts(fileparts(mfilename('fullpath')));      % p12_matlab
epa = fullfile(root, '..', 'profiles');                  % EPA schedules from the app repo
mph = 1.609344 / 3.6;
v = [];
switch upper(cycle)
    case 'FTP-75'
        u = read_epa(fullfile(epa, 'uddscol.txt'));
        v = [u; u(2:506)] * mph;
    case 'UDDS'
        v = read_epa(fullfile(epa, 'uddscol.txt')) * mph;
    case 'HWFET'
        v = read_epa(fullfile(epa, 'hwycol.txt')) * mph;
    case 'US06'
        v = read_epa(fullfile(epa, 'us06col.txt')) * mph;
    otherwise
        p = read_power(cycle);
end
if ~isempty(v)
    pr = P.prof;
    a = gradient(v);
    p = pr.mass*a.*v + pr.c_rr*pr.mass*9.81*v + 0.5*pr.rho*pr.CdA*v.^3;
end
if ~isfield(P.prof, 'scale') || P.prof.scale
    if max(p) > 0, p = p * P.mot.P_peak / max(p); end      % 1 kW lab system: shape only
elseif ~isempty(v)
    g = P.prof.eta_gear;                                   % car: real wheel power -> motor shaft
    p(p > 0) = p(p > 0) / g;  p(p < 0) = p(p < 0) * g;
end
P_dem = min(max(p(:), -P.mot.P_regen), P.mot.P_peak);
t = (0:numel(P_dem)-1)' * P.dt;
[~, name] = fileparts(cycle);
if ~isempty(v), name = upper(cycle); end
end


function v = read_epa(file)
% EPA dynamometer schedule: two header lines, then "time speed[mph]".
if ~isfile(file)
    error('P12:profile', 'EPA schedule not found: %s (it ships with the p12_fuel_cell_app repo)', file);
end
fid = fopen(file, 'r');
c = textscan(fid, '%f %f', 'HeaderLines', 2);
fclose(fid);
v = c{2};
end


function p = read_power(file)
% .mat with t and P (or one Nx2 matrix), or .csv/.txt with columns t [s], P [W]; resampled to 1 s.
[~, ~, ext] = fileparts(file);
if strcmpi(ext, '.mat')
    s = load(file);
    f = fieldnames(s);
    if isfield(s, 't') && isfield(s, 'P')
        d = [s.t(:) s.P(:)];
    else
        d = s.(f{1});
        if isa(d, 'timeseries'), d = [d.Time d.Data]; end
    end
else
    d = readmatrix(file);
end
d = d(all(isfinite(d(:, 1:2)), 2), 1:2);
tt = d(:, 1) - d(1, 1);
p = interp1(tt, d(:, 2), (0:floor(tt(end)))', 'linear');
end
