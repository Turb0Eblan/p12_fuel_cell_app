%% EMS_init.m — Project 12, energy management (fuel cell / battery split)
% Rule-based strategy used by run_P12 and the p12_fuel_cell_app (see ems_rule.m).
% Not a team decision yet: an illustration until the team fixes the EMS.

tau      = 20;    % s    — fuel cell follows the bus demand filtered over tau
P_fc_min = 40;    % W    — fuel cell never goes below (keeps the stack warm)
P_fc_max = 0;     % W    — 0 = rated point of the stack (V_test * I_test)
ramp     = 40;    % W/s  — fuel cell power ramp limit
k_soc    = 80;    % W/%  — SOC correction gain
SOC_ref  = 70;    % %    — SOC target
SOC_min  = 20;    % %    — battery is not discharged below
SOC_max  = 90;    % %    — battery is not charged above
