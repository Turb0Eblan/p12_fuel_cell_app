function build_P12_FCEV(what)
%BUILD_P12_FCEV  Builds the Simscape models of the P12 power system.
%   build_P12_FCEV            everything
%   build_P12_FCEV('parts')   only the part subsystems and their test models
%   build_P12_FCEV('system')  only the assembled system P12_FCEV.slx
%
%   Organised like the MathWorks "Fuel Cell Electric Vehicle Reference
%   Application", reduced to what Project 12 models (no vehicle: the
%   supervisor dropped it, the input is a power profile):
%
%     Power Profile -> Motor (power load on the bus)
%     EMS (controller) -> DC-DC power command
%     Electric plant (Simscape electrical network):
%        FC stack --- DC-DC (averaged, power controlled) --- 36 V DC bus
%        Battery (Rint) --- battery DC-DC (holds the bus voltage) --- bus
%        Motor + inverter (power load) --- bus
%
%   Every part is a subsystem file in its own folder (Subsystem Reference),
%   so each person edits only their file:
%     FC/P12_FC.slx  DC-DC/P12_DCDC.slx  Battery/P12_Battery.slx
%     Motor/P12_Motor.slx  EMS/P12_EMS.slx
%   and has a test model next to it (P12_<part>_test.slx, run test_P12_blocks).
%   Physical components are Simscape files (*.ssc) in the same folders.
%   Parameters: struct P12 from P12_setup.m (each part's *_init.m).

if nargin < 1, what = 'all'; end
ws = warning('off', 'all');  cl = onCleanup(@() warning(ws));   % arrangeSystem layout notes
root = fileparts(mfilename('fullpath'));
evalin('base', sprintf('run(''%s'')', fullfile(root, 'P12_setup.m')));
if any(strcmp(what, {'all', 'parts'}))
    part_fc(root); part_dcdc(root); part_battery(root); part_motor(root); part_ems(root);
    test_models(root);
end
if any(strcmp(what, {'all', 'system'}))
    system_model(root);
end
end


% ===================================================================== parts
function part_fc(root)
m = start_sub('P12_FC');
ssc([m '/FC stack'], 'p12_fc_stack', [300 80 420 200], struct( ...
    'N', 'P12.fc.N_cell', 'Eoc', 'P12.fc.E_oc', 'A', 'P12.fc.A', 'i0', 'P12.fc.i0', ...
    'Ri', 'P12.fc.Ri', 'B', 'P12.fc.B_conc', 'ilim', 'P12.fc.i_lim'));
cport([m '/+'], 1, 'Right', [520 80 550 100]);
cport([m '/-'], 2, 'Right', [520 180 550 200]);
ps2s([m '/I'], 'A', [200 90 230 110]);
ps2s([m '/V'], 'V', [200 160 230 180]);
add_block('simulink/Math Operations/Gain', [m '/H2 rate (Faraday)'], 'Position', [280 250 400 280], ...
    'Gain', 'P12.fc.N_cell/(2*96485)*2.016/P12.fc.U_f');
add_block('simulink/Continuous/Integrator', [m '/H2 used'], 'Position', [450 250 480 280]);
add_block('simulink/Math Operations/Gain', [m '/to NL//min'], 'Position', [450 310 520 340], ...
    'Gain', '22.414/2.016*60');
add_block('simulink/User-Defined Functions/Fcn', [m '/tank level'], 'Position', [530 250 640 280], ...
    'Expr', '100*(1 - u(1)/P12.fc.m_tank)');
outs = {'I_fc', 'V_fc', 'H2_gps', 'H2_used_g', 'H2_nlpm', 'tank_pct'};
for k = 1:numel(outs)
    add_block('simulink/Ports & Subsystems/Out1', [m '/' outs{k}], 'Position', [720 40+60*k 750 54+60*k]);
end
h = @(b) get_param([m '/' b], 'PortHandles');
s = h('FC stack');
add_line(m, s.LConn(1), h('I').LConn(1)); add_line(m, s.LConn(2), h('V').LConn(1));
add_line(m, s.RConn(1), h('+').RConn(1)); add_line(m, s.RConn(2), h('-').RConn(1));
L(m, 'I/1', 'I_fc/1'); L(m, 'V/1', 'V_fc/1'); L(m, 'I/1', 'H2 rate (Faraday)/1');
L(m, 'H2 rate (Faraday)/1', 'H2 used/1'); L(m, 'H2 rate (Faraday)/1', 'H2_gps/1');
L(m, 'H2 rate (Faraday)/1', 'to NL//min/1'); L(m, 'to NL//min/1', 'H2_nlpm/1');
L(m, 'H2 used/1', 'H2_used_g/1'); L(m, 'H2 used/1', 'tank level/1'); L(m, 'tank level/1', 'tank_pct/1');
note(m, 'PEM stack (p12_fc_stack.ssc): polarisation curve fitted to the FC.slx test point. Parameters: FC_init.m');
finish(root, 'FC', m);
end


function part_dcdc(root)
m = start_sub('P12_DCDC');
add_block('simulink/Ports & Subsystems/In1', [m '/P_ref'], 'Position', [40 40 70 54]);
s2ps([m '/P cmd'], 'W', [110 37 140 57]);
ssc([m '/Averaged DC-DC'], 'p12_dcdc_avg', [250 40 380 200], struct('eta', 'P12.dcdc.eta'));
cport([m '/in+'], 1, 'Left', [40 110 70 130]);
cport([m '/in-'], 2, 'Left', [40 170 70 190]);
cport([m '/out+'], 3, 'Right', [560 140 590 160]);
cport([m '/out-'], 4, 'Right', [560 190 590 210]);
ps2s([m '/D'], '1', [450 40 480 60]);
ps2s([m '/Iout'], 'A', [450 90 480 110]);
add_block('simulink/Ports & Subsystems/Out1', [m '/Duty'], 'Position', [560 40 590 54]);
add_block('simulink/Ports & Subsystems/Out1', [m '/I_out'], 'Position', [560 90 590 104]);
h = @(b) get_param([m '/' b], 'PortHandles');
c = h('Averaged DC-DC');
L(m, 'P_ref/1', 'P cmd/1');
add_line(m, h('P cmd').RConn(1), c.LConn(1));
add_line(m, h('in+').RConn(1), c.LConn(2)); add_line(m, h('in-').RConn(1), c.LConn(3));
add_line(m, c.RConn(1), h('D').LConn(1)); add_line(m, c.RConn(2), h('Iout').LConn(1));
add_line(m, c.RConn(3), h('out+').RConn(1)); add_line(m, c.RConn(4), h('out-').RConn(1));
L(m, 'D/1', 'Duty/1'); L(m, 'Iout/1', 'I_out/1');
note(m, 'Averaged DC-DC (p12_dcdc_avg.ssc): draws P_ref from the FC, gives eta*P_ref to the bus. Parameters: DCDC_init.m');
finish(root, 'DC-DC', m);
end


function part_battery(root)
m = start_sub('P12_Battery');
ssc([m '/Battery pack'], 'p12_battery_rint', [80 60 200 200], struct( ...
    'E0', 'P12.batt.E0', 'R', 'P12.batt.Rpack', 'Q', 'P12.batt.Q_pack', 'SOC0', 'P12.batt.SOC0'));
ssc([m '/Battery DC-DC'], 'p12_bus_converter', [330 80 450 180], struct( ...
    'Vbus', 'P12.dcdc.Vbus', 'eta', 'P12.batt.eta_conv'));
add_block('fl_lib/Electrical/Electrical Elements/Electrical Reference', [m '/Ref'], 'Position', [270 230 290 250]);
cport([m '/bus+'], 1, 'Right', [560 90 590 110]);
cport([m '/bus-'], 2, 'Right', [560 160 590 180]);
ps2s([m '/SOC'], '1', [250 290 280 310]);
ps2s([m '/I'], 'A', [250 340 280 360]);
ps2s([m '/V'], 'V', [250 390 280 410]);
add_block('simulink/Math Operations/Product', [m '/P = V*I'], 'Position', [350 360 380 400]);
outs = {'SOC_pct', 'I_batt', 'V_batt', 'P_batt'};
for k = 1:numel(outs)
    add_block('simulink/Ports & Subsystems/Out1', [m '/' outs{k}], 'Position', [480 250+50*k 510 264+50*k]);
end
h = @(b) get_param([m '/' b], 'PortHandles');
b = h('Battery pack'); c = h('Battery DC-DC');
add_line(m, b.LConn(1), c.LConn(1)); add_line(m, b.LConn(2), c.LConn(2));
add_line(m, c.LConn(2), h('Ref').LConn(1));
add_line(m, c.RConn(1), h('bus+').RConn(1)); add_line(m, c.RConn(2), h('bus-').RConn(1));
add_line(m, b.RConn(1), h('SOC').LConn(1)); add_line(m, b.RConn(2), h('I').LConn(1)); add_line(m, b.RConn(3), h('V').LConn(1));
L(m, 'SOC/1', 'SOC_pct/1'); L(m, 'I/1', 'I_batt/1'); L(m, 'V/1', 'V_batt/1');
L(m, 'V/1', 'P = V*I/1'); L(m, 'I/1', 'P = V*I/2'); L(m, 'P = V*I/1', 'P_batt/1');
note(m, 'Rint pack (p12_battery_rint.ssc) + its own bidirectional DC-DC that holds the bus voltage (p12_bus_converter.ssc). Parameters: Battery_init.m');
finish(root, 'Battery', m);
end


function part_motor(root)
m = start_sub('P12_Motor');
add_block('simulink/Ports & Subsystems/In1', [m '/P_dem'], 'Position', [30 80 60 94]);
fcn([m '/Motor + inverter map'], [110 60 280 120], { ...
    'function [P_bus, I_nom] = map(P_dem, P12)'
    '% Efficiency map: Motor/motor_inverter.m'
    '[P_bus, I_nom] = motor_inverter(P_dem, P12.mot);'});
s2ps([m '/P bus'], 'W', [330 65 360 85]);
ssc([m '/Bus load'], 'p12_power_load', [420 40 540 140], struct());
cport([m '/+'], 1, 'Right', [640 50 670 70]);
cport([m '/-'], 2, 'Right', [640 110 670 130]);
ps2s([m '/I'], 'A', [420 180 450 200]);
add_block('simulink/Ports & Subsystems/Out1', [m '/P_bus_out'], 'Position', [640 170 670 184]);
add_block('simulink/Ports & Subsystems/Out1', [m '/I_bus'], 'Position', [640 220 670 234]);
set_param([m '/P_bus_out'], 'Name', 'P_bus');
h = @(b) get_param([m '/' b], 'PortHandles');
l = h('Bus load');
L(m, 'P_dem/1', 'Motor + inverter map/1'); L(m, 'Motor + inverter map/1', 'P bus/1');
L(m, 'Motor + inverter map/1', 'P_bus/1');
add_line(m, h('P bus').RConn(1), l.LConn(1)); add_line(m, l.LConn(2), h('I').LConn(1));
add_line(m, l.RConn(1), h('+').RConn(1)); add_line(m, l.RConn(2), h('-').RConn(1));
L(m, 'I/1', 'I_bus/1');
note(m, 'Motor/generator + inverter, driven by the power demand (no vehicle model). Map: motor_inverter.m, load: p12_power_load.ssc. Parameters: Motor_init.m');
finish(root, 'Motor', m);
end


function part_ems(root)
m = start_sub('P12_EMS');
add_block('simulink/Ports & Subsystems/In1', [m '/P_bus'], 'Position', [30 60 60 74]);
add_block('simulink/Ports & Subsystems/In1', [m '/SOC'], 'Position', [30 120 60 134]);
add_block('simulink/Discrete/Zero-Order Hold', [m '/ZOH1'], 'SampleTime', '1', 'Position', [100 55 130 85]);
add_block('simulink/Discrete/Zero-Order Hold', [m '/ZOH2'], 'SampleTime', '1', 'Position', [100 115 130 145]);
fcn([m '/Rule-based split'], [200 40 380 200], { ...
    'function [P_fc, lpf] = split(P_bus, SOC, lpf_prev, P_fc_prev, P12)'
    '% Fuel cell / battery split: EMS/ems_rule.m'
    '[P_fc, lpf] = ems_rule(P_bus, SOC, lpf_prev, P_fc_prev, P12.ems, P12.dcdc.eta);'});
add_block('simulink/Discrete/Unit Delay', [m '/lpf state'], 'InitialCondition', '0', 'SampleTime', '1', ...
    'Position', [250 240 290 270], 'Orientation', 'left');
add_block('simulink/Discrete/Unit Delay', [m '/P_fc state'], 'InitialCondition', 'P12.ems.P_fc_min', ...
    'SampleTime', '1', 'Position', [250 300 290 330], 'Orientation', 'left');
add_block('simulink/Ports & Subsystems/Out1', [m '/P_fc_ref'], 'Position', [480 70 510 84]);
add_block('simulink/Discrete/Memory', [m '/SOC memory'], 'InitialCondition', 'P12.batt.SOC0', 'Position', [70 160 100 190]);
L(m, 'P_bus/1', 'ZOH1/1'); L(m, 'SOC/1', 'SOC memory/1'); L(m, 'SOC memory/1', 'ZOH2/1');
L(m, 'ZOH1/1', 'Rule-based split/1'); L(m, 'ZOH2/1', 'Rule-based split/2');
L(m, 'lpf state/1', 'Rule-based split/3'); L(m, 'P_fc state/1', 'Rule-based split/4');
L(m, 'Rule-based split/2', 'lpf state/1'); L(m, 'Rule-based split/1', 'P_fc state/1');
L(m, 'Rule-based split/1', 'P_fc_ref/1');
note(m, 'SOC memory: value of the previous solver step, breaks the loop network -> EMS -> network. Energy management, 1 s steps: fuel cell follows the filtered bus demand + SOC correction, ramp limited (ems_rule.m). Parameters: EMS_init.m');
finish(root, 'EMS', m);
end


% ===================================================================== test models
function test_models(root)
% FC on the 2.5 Ohm test load (same test as FC.slx): expect 52.08 V, 20.84 A
m = start_model('P12_FC_test', '5');
ref(m, 'P12_FC', 'FC', [200 100 320 260]);
add_block('fl_lib/Electrical/Electrical Elements/Resistor', [m '/R load'], 'R', '2.5', ...
    'Position', [420 150 460 190], 'Orientation', 'down');
gnd(m, [420 260]);
h = @(b) get_param([m '/' b], 'PortHandles');
add_line(m, h('FC').RConn(1), h('R load').LConn(1)); add_line(m, h('FC').RConn(2), h('R load').RConn(1));
add_line(m, h('FC').RConn(2), h('Ref').LConn(1)); add_line(m, h('Solver').RConn(1), h('Ref').LConn(1));
logs(m, 'FC', {'I_fc', 'V_fc', 'H2_gps'}, [1 2 3]);
finish(root, 'FC', m);

% DC-DC between a 52.08 V source and a 36 V bus, P_ref = 1085 W: expect I_out 28.6 A, D 0.69
m = start_model('P12_DCDC_test', '5');
add_block('simulink/Sources/Constant', [m '/P_ref'], 'Value', 'P12.fc.P_rated', 'Position', [60 80 120 110]);
ref(m, 'P12_DCDC', 'DC-DC', [220 60 340 220]);
vsrc(m, 'FC side', 'P12.fc.V_test', [100 160 140 200]);
vsrc(m, 'Bus', 'P12.dcdc.Vbus', [460 160 500 200]);
gnd(m, [300 300]);
h = @(b) get_param([m '/' b], 'PortHandles');
d = h('DC-DC');
L(m, 'P_ref/1', 'DC-DC/1');
add_line(m, h('FC side').LConn(1), d.LConn(1)); add_line(m, h('FC side').RConn(1), d.LConn(2));
add_line(m, d.RConn(1), h('Bus').LConn(1)); add_line(m, d.RConn(2), h('Bus').RConn(1));
add_block('fl_lib/Electrical/Electrical Elements/Electrical Reference', [m '/Ref FC side'], 'Position', [100 260 120 280]);
add_line(m, h('FC side').RConn(1), get_param([m '/Ref FC side'], 'PortHandles').LConn(1));
add_line(m, h('Bus').RConn(1), h('Ref').LConn(1));
add_line(m, h('Solver').RConn(1), h('Ref').LConn(1));
logs(m, 'DC-DC', {'D', 'I_dc'}, [1 2]);
finish(root, 'DC-DC', m);

% Battery + its converter feeding a 1 kW resistive load on the 36 V bus
m = start_model('P12_Battery_test', '60');
ref(m, 'P12_Battery', 'Battery', [200 100 320 260]);
add_block('fl_lib/Electrical/Electrical Elements/Resistor', [m '/R 1 kW'], 'R', 'P12.dcdc.Vbus^2/1000', ...
    'Position', [420 150 460 190], 'Orientation', 'down');
gnd(m, [420 260]);
h = @(b) get_param([m '/' b], 'PortHandles');
add_line(m, h('Battery').RConn(1), h('R 1 kW').LConn(1)); add_line(m, h('Battery').RConn(2), h('R 1 kW').RConn(1));
add_line(m, h('Battery').RConn(2), h('Ref').LConn(1)); add_line(m, h('Solver').RConn(1), h('Ref').LConn(1));
logs(m, 'Battery', {'SOC', 'I_batt', 'V_batt'}, [1 2 3]);
finish(root, 'Battery', m);

% Motor on an ideal 36 V bus, driven by the power profile
m = start_model('P12_Motor_test', 'P12_T');
add_block('simulink/Sources/From Workspace', [m '/Profile'], 'VariableName', 'P12_profile_ts', ...
    'Interpolate', 'off', 'OutputAfterFinalValue', 'Holding final value', 'Position', [40 90 120 120]);
ref(m, 'P12_Motor', 'Motor', [200 70 320 230]);
vsrc(m, 'Bus', 'P12.dcdc.Vbus', [460 160 500 200]);
gnd(m, [470 280]);
h = @(b) get_param([m '/' b], 'PortHandles');
L(m, 'Profile/1', 'Motor/1');
add_line(m, h('Motor').RConn(1), h('Bus').LConn(1)); add_line(m, h('Motor').RConn(2), h('Bus').RConn(1));
add_line(m, h('Bus').RConn(1), h('Ref').LConn(1)); add_line(m, h('Solver').RConn(1), h('Ref').LConn(1));
logs(m, 'Motor', {'P_bus', 'I_bus'}, [1 2]);
finish(root, 'Motor', m);

% EMS: 0 -> 800 W -> 0 bus step at the SOC target
m = start_model('P12_EMS_test', '200', false);
add_block('simulink/Sources/Repeating Sequence Stair', [m '/P_bus step'], 'OutValues', '[0 800 800 800 800 800 0 0 0 0]', ...
    'tsamp', '20', 'Position', [40 60 110 90]);
add_block('simulink/Sources/Constant', [m '/SOC'], 'Value', 'P12.ems.SOC_ref', 'Position', [40 130 100 160]);
ref(m, 'P12_EMS', 'EMS', [200 60 320 170]);
L(m, 'P_bus step/1', 'EMS/1'); L(m, 'SOC/1', 'EMS/2');
logs(m, 'EMS', {'P_fc'}, 1);
L(m, 'P_bus step/1', 'Scope/2');
finish(root, 'EMS', m);
end


% ===================================================================== system
function system_model(root)
% Layout after the FCEV reference application: inputs on the left, controller on
% top, the electric plant (Simscape network) in the middle, logging on the right.
% Signals go through Goto/From tags so the plant wiring stays readable.
m = start_model('P12_FCEV', 'P12_T');
area(m, 'Power profile', [20 50 230 200]);
area(m, 'Controllers', [260 50 620 200]);
area(m, 'Electric plant (Simscape network: FC side | 36 V DC bus | battery side)', [20 230 1000 620]);
area(m, 'Logging and visualization', [1030 50 1330 940]);

add_block('simulink/Sources/From Workspace', [m '/Power Profile'], 'VariableName', 'P12_profile_ts', ...
    'Interpolate', 'off', 'OutputAfterFinalValue', 'Holding final value', 'Position', [50 110 150 140]);
goto(m, 'P_dem', [170 115 210 135]); L(m, 'Power Profile/1', 'Goto P_dem/1');

ref(m, 'P12_EMS', 'EMS (controller)', [400 90 520 170]);
from(m, 'P_bus', [300 100 340 120]); from(m, 'SOC', [300 140 340 160]);
L(m, 'From P_bus/1', 'EMS (controller)/1'); L(m, 'From SOC/1', 'EMS (controller)/2');
goto(m, 'P_fc', [550 120 590 140]); L(m, 'EMS (controller)/1', 'Goto P_fc/1');

% plant
ref(m, 'P12_FC', 'Fuel Cell', [40 300 150 500]);
ref(m, 'P12_DCDC', 'DC-DC (FC)', [330 310 470 450]);
ref(m, 'P12_Battery', 'Battery', [620 470 740 600]);
ref(m, 'P12_Motor', 'Motor', [800 300 900 420]);
from(m, 'P_fc', [260 320 300 340]); L(m, 'From P_fc/1', 'DC-DC (FC)/1');
from(m, 'P_dem', [740 330 780 350]); L(m, 'From P_dem/1', 'Motor/1');
add_block('fl_lib/Electrical/Electrical Elements/Electrical Reference', [m '/Ref FC side'], 'Position', [250 560 270 580]);
add_block('fl_lib/Electrical/Electrical Elements/Electrical Reference', [m '/Ref'], 'Position', [560 780 580 800]);
set_param([m '/Solver'], 'Position', [480 780 520 810]);   % added by start_model
h = @(b) get_param([m '/' b], 'PortHandles');
f = h('Fuel Cell'); d = h('DC-DC (FC)'); b = h('Battery'); mo = h('Motor');
add_line(m, f.RConn(1), d.LConn(1), 'autorouting', 'smart'); add_line(m, f.RConn(2), d.LConn(2), 'autorouting', 'smart');
add_line(m, f.RConn(2), h('Ref FC side').LConn(1), 'autorouting', 'smart');
add_line(m, d.RConn(1), mo.RConn(1), 'autorouting', 'smart'); add_line(m, d.RConn(2), mo.RConn(2), 'autorouting', 'smart');
add_line(m, b.RConn(1), d.RConn(1), 'autorouting', 'smart'); add_line(m, b.RConn(2), d.RConn(2), 'autorouting', 'smart');
add_line(m, h('Ref').LConn(1), d.RConn(2), 'autorouting', 'smart'); add_line(m, h('Solver').RConn(1), d.RConn(1), 'autorouting', 'smart');
% outputs of the parts -> tags
tags = {'Fuel Cell', {'I_fc', 'V_fc', 'H2_gps', 'H2_used', 'H2_nlpm', 'tank_pct'}, [220 300];
        'DC-DC (FC)', {'D', 'I_dc'}, [490 320];
        'Battery', {'SOC', 'I_batt', 'V_batt', 'P_batt'}, [720 480];
        'Motor', {'P_bus', 'I_bus'}, [960 310]};
for r = 1:size(tags, 1)
    for k = 1:numel(tags{r, 2})
        pp = get_param([m '/' tags{r, 1}], 'PortHandles');
        xy = get_param(pp.Outport(k), 'Position');          % place the tag at its port
        goto(m, tags{r, 2}{k}, [xy(1) + 30 xy(2) - 9 xy(1) + 100 xy(2) + 9]);
        L(m, sprintf('%s/%d', tags{r, 1}, k), ['Goto ' tags{r, 2}{k} '/1']);
    end
end

% logging: names as in P12_sim_script, sampled at k + 0.5 s
lg = {'P_dem','P_bus','I_bus','P_fc','I_fc','V_fc','H2_gps','H2_used','H2_nlpm','tank_pct','D','I_dc', ...
      'SOC','I_batt','V_batt','P_batt'};
for k = 1:numel(lg)
    y = 80 + 34 * (k - 1);
    add_block('simulink/Signal Routing/From', [m '/Log from ' lg{k}], 'GotoTag', lg{k}, 'ShowName', 'off', ...
        'Position', [1045 y 1115 y + 18]);
    add_block('simulink/Sinks/To Workspace', [m '/log ' lg{k}], 'VariableName', lg{k}, ...
        'SaveFormat', 'Array', 'SampleTime', '[1 0.5]', 'Position', [1130 y 1210 y + 18]);
    add_line(m, get_param([m '/Log from ' lg{k}], 'PortHandles').Outport(1), ...
        get_param([m '/log ' lg{k}], 'PortHandles').Inport(1));
end
% scope: powers, SOC, currents, hydrogen
add_block('simulink/Sinks/Scope', [m '/Visualization'], 'NumInputPorts', '4', 'Position', [1240 650 1300 930]);
grp = {{'P_dem', 'P_fc', 'P_batt'}, {'SOC'}, {'I_fc', 'I_batt', 'I_bus'}, {'H2_used'}};
for g = 1:4
    y0 = 650 + 72 * (g - 1);
    n = numel(grp{g});
    if n > 1
        mx = sprintf('%s/Mux %d', m, g);
        add_block('simulink/Signal Routing/Mux', mx, 'Inputs', num2str(n), 'ShowName', 'off', 'Position', [1170 y0 1175 y0 + 60]);
    end
    for k = 1:n
        nm = sprintf('%s/F%d_%d', m, g, k);
        add_block('simulink/Signal Routing/From', nm, 'GotoTag', grp{g}{k}, 'ShowName', 'off', ...
            'Position', [1045 y0 + 22 * (k - 1) 1115 y0 + 22 * (k - 1) + 16]);
        if n > 1
            add_line(m, get_param(nm, 'PortHandles').Outport(1), get_param(mx, 'PortHandles').Inport(k), 'autorouting', 'smart');
        else
            add_line(m, get_param(nm, 'PortHandles').Outport(1), get_param([m '/Visualization'], 'PortHandles').Inport(g), 'autorouting', 'smart');
        end
    end
    if n > 1
        add_line(m, get_param(mx, 'PortHandles').Outport(1), get_param([m '/Visualization'], 'PortHandles').Inport(g), 'autorouting', 'smart');
    end
end
add_block('built-in/Note', [m '/About'], 'Position', [20 15], 'Text', ...
    ['P12 fuel cell + battery hybrid power system (Simscape). Layout after the MathWorks FCEV reference application, ' ...
     'without the vehicle model. Each block is a file in its part folder; run with run_P12(''mode'',''simscape'').']);
save_system(m, fullfile(root, [m '.slx']));
close_system(m, 0);
fprintf('  saved %s\n', [m '.slx']);
end


function goto(m, tag, pos)
add_block('simulink/Signal Routing/Goto', [m '/Goto ' tag], 'GotoTag', tag, 'ShowName', 'off', ...
    'TagVisibility', 'local', 'Position', pos);
end

function from(m, tag, pos)
add_block('simulink/Signal Routing/From', [m '/From ' tag], 'GotoTag', tag, 'ShowName', 'off', 'Position', pos + [-30 0 0 0]);
end

function area(m, txt, pos)
add_block('built-in/Area', [m '/' txt], 'Position', pos);
end


% ===================================================================== helpers
function m = start_sub(name)
if bdIsLoaded(name), close_system(name, 0); end
new_system(name, 'Subsystem');
m = name;
end

function m = start_model(name, stop, physical)
if nargin < 3, physical = true; end
if bdIsLoaded(name), close_system(name, 0); end
new_system(name);
m = name;
set_param(m, 'StopTime', stop, 'InitFcn', 'P12_setup', 'ReturnWorkspaceOutputs', 'on');
if physical
    set_param(m, 'SolverType', 'Variable-step', 'Solver', 'daessc', 'MaxStep', '0.5');
    add_block('nesl_utility/Solver Configuration', [m '/Solver'], 'Position', [40 300 80 330]);
else
    set_param(m, 'SolverType', 'Fixed-step', 'Solver', 'FixedStepDiscrete', 'FixedStep', '1');
end
end

function finish(root, folder, m)
file = fullfile(root, folder, [m '.slx']);
if isfile(file), delete(file); end
try, Simulink.BlockDiagram.arrangeSystem(m); catch, end   % tidy layout
save_system(m, file);
close_system(m, 0);
fprintf('  saved %s\n', fullfile(folder, [m '.slx']));
end

function L(m, a, b)
add_line(m, a, b, 'autorouting', 'smart');
end

function ssc(blk, file, pos, prm)
add_block('nesl_utility/Simscape Component', blk, 'Position', pos);
set_param(blk, 'SourceFile', file);
f = fieldnames(prm);
for k = 1:numel(f), set_param(blk, f{k}, prm.(f{k})); end
end

function cport(blk, n, side, pos)
add_block('nesl_utility/Connection Port', blk, 'Port', num2str(n), 'Side', side, 'Position', pos);
end

function s2ps(blk, unit, pos)
add_block('nesl_utility/Simulink-PS Converter', blk, 'Unit', unit, 'Position', pos, ...
    'FilteringAndDerivatives', 'filter', 'InputFilterTimeConstant', '0.05');
end

function ps2s(blk, unit, pos)
add_block('nesl_utility/PS-Simulink Converter', blk, 'Unit', unit, 'Position', pos);
end

function ref(m, file, name, pos)
add_block('simulink/Ports & Subsystems/Subsystem Reference', [m '/' name], ...
    'ReferencedSubsystem', file, 'Position', pos);
end

function gnd(m, xy)
add_block('fl_lib/Electrical/Electrical Elements/Electrical Reference', [m '/Ref'], ...
    'Position', [xy(1) xy(2) xy(1)+20 xy(2)+20]);
end

function vsrc(m, name, v, pos)
add_block('fl_lib/Electrical/Electrical Sources/DC Voltage Source', [m '/' name], 'v0', v, ...
    'Position', pos, 'Orientation', 'down');
end

function logs(m, blk, names, ports)
% sample once a second, half way through the step (the physical signals have settled)
ts = '[1 0.5]';
if strcmp(get_param(m, 'SolverType'), 'Fixed-step'), ts = '1'; end
add_block('simulink/Sinks/Scope', [m '/Scope'], 'NumInputPorts', num2str(max(numel(names), 2)), ...
    'Position', [600 60 650 200]);
for k = 1:numel(names)
    add_block('simulink/Sinks/To Workspace', [m '/log ' names{k}], 'VariableName', names{k}, ...
        'SaveFormat', 'Array', 'SampleTime', ts, 'Position', [600 240+40*k 680 258+40*k]);
    L(m, sprintf('%s/%d', blk, ports(k)), ['log ' names{k} '/1']);
    if k <= 2 || numel(names) > 2
        L(m, sprintf('%s/%d', blk, ports(k)), sprintf('Scope/%d', k));
    end
end
end

function fcn(blk, pos, code)
add_block('simulink/User-Defined Functions/MATLAB Function', blk, 'Position', pos);
ch = find(sfroot, '-isa', 'Stateflow.EMChart', 'Path', blk);
ch.Script = strjoin(code, newline);
d = find(ch, '-isa', 'Stateflow.Data', 'Name', 'P12');
d.Scope = 'Parameter';
d.Tunable = false;
end

function note(m, txt)
add_block('built-in/Note', [m '/About'], 'Position', [20 15], 'Text', txt);
end
