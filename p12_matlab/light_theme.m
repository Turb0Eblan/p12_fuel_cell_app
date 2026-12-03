function light_theme(fig)
%LIGHT_THEME  Light figure theme (R2025a+ follows the desktop dark theme otherwise).
if nargin < 1, fig = gcf; end
try
    theme(fig, 'light');
catch
end
end
