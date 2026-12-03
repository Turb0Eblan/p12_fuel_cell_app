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
%     Electric plant (Simscape network of library blocks):
%        H2 tank (Gas: chamber + regulator) -> Fuel Cell (ee_lib, detailed)
%        Fuel Cell --- Average-Value DC-DC Converter (buck, current ref) --- 36 V bus
%        Battery (ee_lib) --- DC-DC Converter (bidirectional, holds 36 V) --- bus
%        Motor & Drive (System Level) --- bus
%
%   Every part is a subsystem file in its own folder (Subsystem Reference),
%   so each person edits only their file:
%     FC/P12_FC.slx  H2Tank/P12_H2Tank.slx  DC-DC/P12_DCDC.slx
%     Battery/P12_Battery.slx  Motor/P12_Motor.slx  EMS/P12_EMS.slx
%   and has a test model next to it (P12_<part>_test.slx, run test_P12_blocks).
%   All physical parts are standard library blocks (no custom code).
%   Parameters: struct P12 from P12_setup.m (each part's *_init.m).

if nargin < 1, what = 'all'; end
ws = warning('off', 'all');  cl = onCleanup(@() warning(ws));   % arrangeSystem layout notes
root = fileparts(mfilename('fullpath'));
setup = @(sc) evalin('base', sprintf('P12_scenario = ''%s''; run(''%s'')', sc, fullfile(root, 'P12_setup.m')));
setup('1kW');
if any(strcmp(what, {'all', 'parts'}))
    part_fc(root); part_tank(root); part_dcdc(root, 'P12_DCDC', 'buck'); part_dcdc(root, 'P12_DCDC_boost', 'boost');
    part_battery(root); part_motor(root); part_motor_car(root); part_vehicle(root); part_ems(root);
    test_models(root);
    setup('car');  test_models_car(root);
end
if any(strcmp(what, {'all', 'system'}))
    setup('car');  system_model(root, 'car');
    setup('1kW');  system_model(root, '1kW');
end
setup('car');
end


% ===================================================================== parts
% Every part is made of standard library blocks (Simscape Foundation,
% Simscape Electrical ee_lib, Simscape Gas); parameters point into struct P12.

function part_fc(root)
m = start_sub('P12_FC');
fc = [m '/Fuel Cell'];
add_block('ee_lib/Sources/Fuel Cell', fc, 'Position', [260 100 400 300]);
prm = {'Eoc','Eoc'; 'A','A'; 'ri','Ri'; 'i0','i0'; 'i_lim','i_lim'; 'N_cell','N_cell'; ...
       'number_unit','number_unit'; 'pH2_nom','pH2_nom'; 'pO2_nom','pO2_nom'; 'xH2','conc_H2_fuel'; ...
       'xO2','conc_O2_air'; 'xW','conc_vap_air'; 'Tnom','T_nom'; 'thermal_mass','thermal_mass'};
for k = 1:size(prm, 1), set_param(fc, prm{k, 1}, ['P12.fclib.' prm{k, 2}]); end
set_param(fc, 'temperature_specify', 'on', 'temperature', 'P12.fclib.T_nom', 'temperature_priority', 'High', ...
    'iFC_specify', 'on', 'iFC', 'max(P12.ems.P_fc_min, 1)/P12.fc.V_test', 'iFC_priority', 'Low');   % start away from I = 0
% supply pressures (PS Constant, as in FC.slx)
add_block('fl_lib/Physical Signals/Sources/PS Constant', [m '/Pressure_H2'], 'constant', 'P12.fclib.pH2_supply', ...
    'constant_unit', 'bar', 'Position', [100 130 140 160]);
add_block('fl_lib/Physical Signals/Sources/PS Constant', [m '/Pressure_Air'], 'constant', 'P12.fclib.pAir_supply', ...
    'constant_unit', 'bar', 'Position', [100 180 140 210]);
% fuel flow follows the stack current (Faraday), air = stoichiometric ratio * fuel
add_block('fl_lib/Physical Signals/Functions/PS Gain', [m '/H2 flow (Faraday)'], 'Position', [140 350 190 380], ...
    'gain', 'P12.fclib.N_cell/(2*96485)*22.414*60/P12.fclib.U_f', 'gain_unit', 'lpm/A', 'Orientation', 'left');
add_block('fl_lib/Physical Signals/Nonlinear Operators/PS Saturation', [m '/Flow limits'], 'Position', [60 300 100 330], ...
    'upper_limit', 'P12.fclib.qfuel_limit_hi', 'upper_limit_unit', 'lpm', 'lower_limit', 'P12.fclib.Qfuel0', ...
    'lower_limit_unit', 'lpm', 'Orientation', 'up');
add_block('fl_lib/Physical Signals/Functions/PS Gain', [m '/stoichiometric ratio'], 'gain', 'P12.fclib.stoich_ratio', ...
    'Position', [140 270 190 300]);
% stack held at its operating temperature by the cooling system
add_block('fl_lib/Thermal/Thermal Sources/Temperature Source', [m '/Cooling (T_nom)'], 'temperature', 'P12.fclib.T_nom', ...
    'Position', [150 40 190 80]);
add_block('fl_lib/Electrical/Electrical Sensors/Current Sensor', [m '/Current Sensor'], 'Position', [470 110 510 150]);
add_block('fl_lib/Electrical/Electrical Sensors/Voltage Sensor', [m '/Voltage Sensor'], 'Position', [560 180 600 240]);
cport([m '/+'], 1, 'Right', [700 120 730 140]);
cport([m '/-'], 2, 'Right', [700 280 730 300]);
ps2s([m '/I'], 'A', [560 60 590 80]);
ps2s([m '/V'], 'V', [650 200 680 220]);
h = @(b) get_param([m '/' b], 'PortHandles');
f = h('Fuel Cell'); is = h('Current Sensor'); vs = h('Voltage Sensor');
P(m, f.LConn(1), h('Cooling (T_nom)').LConn(1));
P(m, f.LConn(2), h('Pressure_H2').RConn(1)); P(m, f.LConn(3), h('Pressure_Air').RConn(1));
P(m, is.RConn(1), h('H2 flow (Faraday)').LConn(1)); P(m, h('H2 flow (Faraday)').RConn(1), h('Flow limits').LConn(1));
P(m, h('Flow limits').RConn(1), f.LConn(4)); P(m, h('Flow limits').RConn(1), h('stoichiometric ratio').LConn(1));
P(m, h('stoichiometric ratio').RConn(1), f.LConn(5));
P(m, f.RConn(1), is.LConn(1)); P(m, is.RConn(2), h('+').RConn(1)); P(m, f.RConn(2), h('-').RConn(1));
P(m, vs.LConn(1), is.RConn(2)); P(m, vs.RConn(2), f.RConn(2));
P(m, is.RConn(1), h('I').LConn(1)); P(m, vs.RConn(1), h('V').LConn(1));
% hydrogen consumed and heat to remove
add_block('simulink/Math Operations/Gain', [m '/H2 used (Faraday)'], 'Position', [700 380 800 410], ...
    'Gain', 'P12.fclib.N_cell/(2*96485)*2.016/P12.fclib.U_f');
add_block('simulink/Math Operations/Gain', [m '/to NL//min'], 'Position', [850 420 920 450], 'Gain', '22.414/2.016*60');
add_block('simulink/User-Defined Functions/Fcn', [m '/heat (LHV)'], 'Position', [700 470 840 500], ...
    'Expr', 'u(1)*(1.254*P12.fclib.N_cell - u(2))');
add_block('simulink/Signal Routing/Mux', [m '/IV'], 'Inputs', '2', 'Position', [660 470 665 500]);
outs = {'I_fc', 'V_fc', 'H2_gps', 'H2_nlpm', 'P_heat'};
for k = 1:numel(outs)
    add_block('simulink/Ports & Subsystems/Out1', [m '/' outs{k}], 'Position', [980 40+60*k 1010 54+60*k]);
end
L(m, 'I/1', 'I_fc/1'); L(m, 'V/1', 'V_fc/1'); L(m, 'I/1', 'H2 used (Faraday)/1');
L(m, 'H2 used (Faraday)/1', 'H2_gps/1'); L(m, 'H2 used (Faraday)/1', 'to NL//min/1'); L(m, 'to NL//min/1', 'H2_nlpm/1');
L(m, 'I/1', 'IV/1'); L(m, 'V/1', 'IV/2'); L(m, 'IV/1', 'heat (LHV)/1'); L(m, 'heat (LHV)/1', 'P_heat/1');
note(m, ['Library Fuel Cell block (Simscape Electrical, detailed), set up as in FC.slx with FC_init.m. ' ...
         'H2 flow follows the current (Faraday / U_f), air = stoich_ratio * H2; the stack is held at T_nom by the cooling.']);
finish(root, 'FC', m);
end


function part_tank(root)
m = start_sub('P12_H2Tank');
add_block('simulink/Ports & Subsystems/In1', [m '/H2_gps'], 'Position', [30 60 60 74]);
s2ps([m '/to PS'], 'g/s', [100 57 130 77]);
add_block('fl_lib/Gas/Utilities/Gas Properties (G)', [m '/Hydrogen'], 'Position', [120 250 170 300]);
set_param([m '/Hydrogen'], 'gas_spec', 'foundation.enum.gas_spec.perfect_gas', 'R', 'P12.tank.R_H2', 'Z', '1', ...
    'T_ref', 'P12.tank.T_tank', 'cp_ref', 'P12.tank.cp_H2', 'h_ref', 'P12.tank.cp_H2*P12.tank.T_tank', ...
    'mu_ref', 'P12.tank.mu_H2', 'k_ref', 'P12.tank.k_H2');
add_block('fl_lib/Gas/Elements/Constant Volume Chamber (G)', [m '/Tank'], 'Position', [220 150 320 230]);
set_param([m '/Tank'], 'volume', 'P12.tank.V', 'p_I_specify', 'on', 'p_I', 'P12.tank.p_tank0', 'p_I_unit', 'bar', ...
    'T_I_specify', 'on', 'T_I', 'P12.tank.T_tank');
add_block('fl_lib/Thermal/Thermal Sources/Temperature Source', [m '/Ambient'], 'temperature', 'P12.tank.T_tank', ...
    'Position', [330 60 370 100]);
add_block('fl_lib/Gas/Sources/Flow Rate Source (G)', [m '/Fuel cell draw'], 'Position', [380 160 440 220]);
set_param([m '/Fuel cell draw'], 'source_type', 'foundation.enum.constant_controlled.controlled', ...
    'flow_type', 'foundation.enum.mass_volumetric_flow.mass', 'power_spec', 'foundation.enum.power_spec.none');
add_block('fl_lib/Gas/Elements/Reservoir (G)', [m '/Regulator (to FC)'], 'Position', [500 170 540 210]);
set_param([m '/Regulator (to FC)'], 'pressure_spec', 'foundation.enum.pressure_spec.specified', ...
    'reservoir_pressure', 'P12.tank.p_reg', 'reservoir_pressure_unit', 'bar', 'reservoir_temperature', 'P12.tank.T_tank');
add_block('fl_lib/Gas/Sensors/Pressure & Temperature Sensor (G)', [m '/Pressure sensor'], 'Position', [220 300 280 360]);
add_block('nesl_utility/Solver Configuration', [m '/Solver (gas)'], 'Position', [40 300 80 330]);
ps2s([m '/p'], 'bar', [330 320 360 340]);
add_block('simulink/User-Defined Functions/Fcn', [m '/mass (pV = mRT)'], 'Position', [420 310 560 350], ...
    'Expr', 'u(1)*1e5*P12.tank.V/(P12.tank.R_H2*1000*P12.tank.T_tank)*1000');
add_block('simulink/Math Operations/Gain', [m '/% of full'], 'Gain', '100/P12.tank.m0', 'Position', [620 370 680 400]);
add_block('simulink/Continuous/Integrator', [m '/H2 used'], 'Position', [420 420 450 450]);
outs = {'p_tank_bar', 'm_H2_g', 'tank_pct', 'H2_used_g'};
for k = 1:numel(outs)
    add_block('simulink/Ports & Subsystems/Out1', [m '/' outs{k}], 'Position', [760 260+50*k 790 274+50*k]);
end
h = @(b) get_param([m '/' b], 'PortHandles');
t = h('Tank'); fs = h('Fuel cell draw');
L(m, 'H2_gps/1', 'to PS/1');
P(m, h('to PS').RConn(1), fs.LConn(2));
P(m, t.LConn(1), fs.LConn(1)); P(m, fs.RConn(1), h('Regulator (to FC)').LConn(1));
P(m, t.LConn(2), h('Ambient').LConn(1));
P(m, h('Hydrogen').RConn(1), t.LConn(1)); P(m, h('Solver (gas)').RConn(1), t.LConn(1));
P(m, h('Pressure sensor').LConn(1), t.LConn(1)); P(m, h('Pressure sensor').RConn(1), h('p').LConn(1));
L(m, 'p/1', 'p_tank_bar/1'); L(m, 'p/1', 'mass (pV = mRT)/1'); L(m, 'mass (pV = mRT)/1', 'm_H2_g/1');
L(m, 'mass (pV = mRT)/1', '% of full/1'); L(m, '% of full/1', 'tank_pct/1');
L(m, 'H2_gps/1', 'H2 used/1'); L(m, 'H2 used/1', 'H2_used_g/1');
note(m, ['Hydrogen tank (Simscape Gas): constant-volume chamber with H2 (perfect gas), drained by the fuel cell ' ...
         'consumption through a regulator at the stack supply pressure. Parameters: H2Tank_init.m, m_tank in FC_init.m']);
finish(root, 'H2Tank', m);
end


function part_dcdc(root, name, type)
% type 'buck' (1 kW: 52 V stack -> 36 V bus) or 'boost' (car: ~200-350 V stack -> 650 V bus)
m = start_sub(name);
add_block('simulink/Ports & Subsystems/In1', [m '/P_ref'], 'Position', [30 40 60 54]);
c = [m '/' upper(type(1)) type(2:end) ' converter'];
add_block([conv_lib() sprintf('Average-Value DC-DC\nConverter')], c, 'Position', [300 60 440 220]);
set_param(c, 'converter_type', ['ee.enum.converters.dcdctype.' type], ...
    'control_option', 'ee.enum.converters.controlinput.current', 'efficiency_fixed', '100*P12.dcdc.eta');
add_block('fl_lib/Electrical/Electrical Sensors/Voltage Sensor', [m '/V in'], 'Position', [150 150 190 210]);
add_block('fl_lib/Electrical/Electrical Sensors/Voltage Sensor', [m '/V bus'], 'Position', [560 160 600 220]);
add_block('fl_lib/Electrical/Electrical Sensors/Current Sensor', [m '/I out'], 'Position', [480 80 520 120]);
cport([m '/in+'], 1, 'Left', [30 120 60 140]);
cport([m '/in-'], 2, 'Left', [30 240 60 260]);
cport([m '/out+'], 3, 'Right', [700 90 730 110]);
cport([m '/out-'], 4, 'Right', [700 240 730 260]);
ps2s([m '/Vin'], 'V', [220 300 250 320]); ps2s([m '/Vbus'], 'V', [640 300 670 320]); ps2s([m '/Iout'], 'A', [560 30 590 50]);
% current reference: output current that delivers eta * P_ref to the bus
% (the battery converter holds the bus at Vbus, so the nominal value is used: no algebraic loop)
add_block('simulink/Math Operations/Gain', [m '/current reference'], 'Position', [100 20 240 50], ...
    'Gain', 'P12.dcdc.eta/P12.dcdc.Vbus');
add_block('simulink/Discontinuities/Saturation', [m '/Vbus >= 1 V'], 'UpperLimit', 'inf', 'LowerLimit', '1', 'Position', [680 250 710 280]);
add_block('simulink/Discontinuities/Saturation', [m '/Vin >= 1 V'], 'UpperLimit', 'inf', 'LowerLimit', '1', 'Position', [260 250 290 280]);
s2ps([m '/Iref'], 'A', [260 25 290 45]);
add_block('simulink/User-Defined Functions/Fcn', [m '/duty cycle'], 'Position', [720 300 820 330], 'Expr', '(u(2) < u(1))*u(2)/u(1) + (u(2) >= u(1))*(1 - u(1)/u(2))');   % buck or boost duty
add_block('simulink/Signal Routing/Mux', [m '/mx2'], 'Inputs', '2', 'Position', [700 300 705 330]);
add_block('simulink/Ports & Subsystems/Out1', [m '/Duty'], 'Position', [880 300 910 314]);
add_block('simulink/Ports & Subsystems/Out1', [m '/I_out'], 'Position', [880 30 910 44]);
h = @(b) get_param([m '/' b], 'PortHandles');
c = h([upper(type(1)) type(2:end) ' converter']); vi = h('V in'); vb = h('V bus'); io = h('I out');
P(m, h('Iref').RConn(1), c.LConn(1));
P(m, h('in+').RConn(1), c.LConn(2)); P(m, h('in-').RConn(1), c.LConn(3));
P(m, c.RConn(1), io.LConn(1)); P(m, io.RConn(2), h('out+').RConn(1)); P(m, c.RConn(2), h('out-').RConn(1));
P(m, vi.LConn(1), c.LConn(2)); P(m, vi.RConn(2), c.LConn(3)); P(m, vi.RConn(1), h('Vin').LConn(1));
P(m, vb.LConn(1), io.RConn(2)); P(m, vb.RConn(2), c.RConn(2)); P(m, vb.RConn(1), h('Vbus').LConn(1));
P(m, io.RConn(1), h('Iout').LConn(1));
L(m, 'Vbus/1', 'Vbus >= 1 V/1'); L(m, 'Vin/1', 'Vin >= 1 V/1');
L(m, 'P_ref/1', 'current reference/1'); L(m, 'current reference/1', 'Iref/1');
L(m, 'Vin >= 1 V/1', 'mx2/1'); L(m, 'Vbus >= 1 V/1', 'mx2/2'); L(m, 'mx2/1', 'duty cycle/1'); L(m, 'duty cycle/1', 'Duty/1');
L(m, 'Iout/1', 'I_out/1');
note(m, ['Library Average-Value DC-DC Converter (' type ', current controlled): delivers eta*P_ref from the fuel cell ' ...
         'to the DC bus. Parameters: DCDC_init.m (car: Car_init.m)']);
finish(root, 'DC-DC', m);
end


function part_battery(root)
m = start_sub('P12_Battery');
b = [m '/Battery'];
add_block('ee_lib/Sources/Battery', b, 'Position', [60 80 180 240]);
set_param(b, 'Vnom', 'P12.batt.E0', 'R1', 'P12.batt.Rpack', 'prm_AH', 'simscape.enum.battery.prm_AH.finite', ...
    'AH', 'P12.batt.Q_pack', 'V1', 'P12.batt.V1', 'AH1', 'P12.batt.AH1', ...
    'charge_measurement_port', 'simscape.enum.battery.enable.yes', ...
    'charge_specify', 'on', 'charge_priority', 'High', 'charge', 'P12.batt.SOC0/100*P12.batt.Q_pack', 'charge_unit', 'A*hr');
c = [m '/Battery DC-DC'];
add_block([conv_lib() 'DC-DC Converter'], c, 'Position', [380 80 500 220]);
set_param(c, 'v_ref', 'P12.dcdc.Vbus', 'P_rated', '3*P12.mot.P_peak', 'droop_enabled', 'false', 'P_fixed', '0.01', ...
    'reversible', 'ee.enum.converters.directionality.bidirectional', 'eff_rated', 'min(100*P12.batt.eta_conv, 99.99)', ...
    'v_ini', 'P12.dcdc.Vbus');
add_block('fl_lib/Electrical/Electrical Sensors/Current Sensor', [m '/Current Sensor'], 'Position', [250 60 290 100]);
add_block('fl_lib/Electrical/Electrical Sensors/Voltage Sensor', [m '/Voltage Sensor'], 'Position', [250 150 290 210]);
add_block('fl_lib/Electrical/Electrical Elements/Electrical Reference', [m '/Ref'], 'Position', [330 280 350 300]);
cport([m '/bus+'], 1, 'Right', [600 90 630 110]);
cport([m '/bus-'], 2, 'Right', [600 190 630 210]);
ps2s([m '/charge'], 'A*hr', [100 330 130 350]); ps2s([m '/I'], 'A', [320 20 350 40]); ps2s([m '/V'], 'V', [320 360 350 380]);
add_block('simulink/Math Operations/Gain', [m '/to %'], 'Gain', '100/P12.batt.Q_pack', 'Position', [180 325 230 355]);
add_block('simulink/Math Operations/Product', [m '/P = V*I'], 'Position', [420 380 450 420]);
outs = {'SOC_pct', 'I_batt', 'V_batt', 'P_batt'};
for k = 1:numel(outs)
    add_block('simulink/Ports & Subsystems/Out1', [m '/' outs{k}], 'Position', [560 280+50*k 590 294+50*k]);
end
h = @(x) get_param([m '/' x], 'PortHandles');
bb = h('Battery'); cc = h('Battery DC-DC'); is = h('Current Sensor'); vs = h('Voltage Sensor');
P(m, bb.LConn(1), is.LConn(1)); P(m, is.RConn(2), cc.LConn(1)); P(m, bb.RConn(1), cc.LConn(2));
P(m, cc.LConn(2), h('Ref').LConn(1));
P(m, vs.LConn(1), bb.LConn(1)); P(m, vs.RConn(2), bb.RConn(1));
P(m, cc.RConn(1), h('bus+').RConn(1)); P(m, cc.RConn(2), h('bus-').RConn(1));
P(m, bb.LConn(2), h('charge').LConn(1)); P(m, is.RConn(1), h('I').LConn(1)); P(m, vs.RConn(1), h('V').LConn(1));
L(m, 'charge/1', 'to %/1'); L(m, 'to %/1', 'SOC_pct/1'); L(m, 'I/1', 'I_batt/1'); L(m, 'V/1', 'V_batt/1');
L(m, 'V/1', 'P = V*I/1'); L(m, 'I/1', 'P = V*I/2'); L(m, 'P = V*I/1', 'P_batt/1');
note(m, ['Library Battery block (Simscape Electrical, finite capacity) + library DC-DC Converter (bidirectional) ' ...
         'that holds the 36 V bus. Parameters: Battery_init.m']);
finish(root, 'Battery', m);
end


function part_motor(root)
m = start_sub('P12_Motor');
add_block('simulink/Ports & Subsystems/In1', [m '/P_dem'], 'Position', [30 80 60 94]);
add_block('simulink/Math Operations/Gain', [m '/torque = P // w'], 'Gain', '1/P12.mot.w', 'Position', [100 75 170 100]);
s2ps([m '/Tr'], 'N*m', [210 77 240 97]);
mo = [m '/Motor & Drive'];
add_block('ee_lib/Electromechanical/Motor & Drive (System Level)', mo, 'Position', [300 60 420 200]);
Tmax = '1.5*P12.mot.P_peak/P12.mot.w';
set_param(mo, 'torque_speed_param', 'ee.enum.electromech.envelope.torque_power', ...
    'torque_max', Tmax, 'power_max', '1.5*P12.mot.P_peak', 'losses_param', '3', ...
    'w_eff_vec', '[-2 -1 0 1 2]*P12.mot.w', 'w_eff_vec_unit', 'rad/s', 'T_eff_vec', ['[0 1 2 3]/3*' Tmax], ...
    'efficiency_mat', '100*P12.mot.eta_inv*ones(5, 4)', 'speed0', 'P12.mot.w', 'speed0_unit', 'rad/s');
add_block('fl_lib/Mechanical/Mechanical Sources/Ideal Angular Velocity Source', [m '/Shaft speed'], 'Position', [470 240 530 300]);
add_block('fl_lib/Physical Signals/Sources/PS Constant', [m '/w'], 'constant', 'P12.mot.w', 'constant_unit', 'rad/s', ...
    'Position', [380 330 420 360]);
add_block('fl_lib/Mechanical/Rotational Elements/Mechanical Rotational Reference', [m '/Mech ref'], 'Position', [560 340 600 380]);
add_block('fl_lib/Electrical/Electrical Sensors/Current Sensor', [m '/Current Sensor'], 'Position', [520 40 560 80]);
add_block('fl_lib/Electrical/Electrical Sensors/Voltage Sensor', [m '/Voltage Sensor'], 'Position', [600 100 640 160]);
cport([m '/+'], 1, 'Right', [760 50 790 70]);
cport([m '/-'], 2, 'Right', [760 200 790 220]);
ps2s([m '/I'], 'A', [640 20 670 40]); ps2s([m '/V'], 'V', [700 140 730 160]); ps2s([m '/speed'], 'rpm', [300 260 330 280]);
add_block('simulink/Sinks/Terminator', [m '/t'], 'Position', [360 260 380 280]);
add_block('simulink/Math Operations/Product', [m '/P = V*I'], 'Position', [780 300 810 340]);
add_block('simulink/Ports & Subsystems/Out1', [m '/P_bus'], 'Position', [880 310 910 324]);
add_block('simulink/Ports & Subsystems/Out1', [m '/I_bus'], 'Position', [880 360 910 374]);
h = @(x) get_param([m '/' x], 'PortHandles');
mm = h('Motor & Drive'); sp = h('Shaft speed'); is = h('Current Sensor'); vs = h('Voltage Sensor');
L(m, 'P_dem/1', 'torque = P // w/1'); L(m, 'torque = P // w/1', 'Tr/1');
P(m, h('Tr').RConn(1), mm.LConn(2));
P(m, mm.LConn(3), sp.LConn(1)); P(m, h('w').RConn(1), sp.RConn(1));
P(m, mm.RConn(3), h('Mech ref').LConn(1)); P(m, sp.RConn(2), h('Mech ref').LConn(1));
P(m, mm.RConn(2), h('speed').LConn(1)); L(m, 'speed/1', 't/1');
P(m, h('+').RConn(1), is.LConn(1)); P(m, is.RConn(2), mm.LConn(1)); P(m, mm.RConn(1), h('-').RConn(1));
P(m, vs.LConn(1), h('+').RConn(1)); P(m, vs.RConn(2), h('-').RConn(1));
P(m, is.RConn(1), h('I').LConn(1)); P(m, vs.RConn(1), h('V').LConn(1));
L(m, 'I/1', 'P = V*I/1'); L(m, 'V/1', 'P = V*I/2'); L(m, 'P = V*I/1', 'P_bus/1'); L(m, 'I/1', 'I_bus/1');
note(m, ['Library Motor & Drive (System Level) block: motor + inverter with an efficiency map (eta_inv), ' ...
         'torque command = P_demand / w at a constant shaft speed n_motor. Parameters: Motor_init.m']);
finish(root, 'Motor', m);
end


function part_ems(root)
m = start_sub('P12_EMS');
add_block('simulink/Ports & Subsystems/In1', [m '/P_bus'], 'Position', [30 60 60 74]);
add_block('simulink/Ports & Subsystems/In1', [m '/SOC'], 'Position', [30 120 60 134]);
add_block('simulink/Discrete/Memory', [m '/SOC memory'], 'InitialCondition', 'P12.batt.SOC0', 'Position', [70 160 100 190]);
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
L(m, 'P_bus/1', 'ZOH1/1');
L(m, 'SOC/1', 'SOC memory/1'); L(m, 'SOC memory/1', 'ZOH2/1');
L(m, 'ZOH1/1', 'Rule-based split/1'); L(m, 'ZOH2/1', 'Rule-based split/2');
L(m, 'lpf state/1', 'Rule-based split/3'); L(m, 'P_fc state/1', 'Rule-based split/4');
L(m, 'Rule-based split/2', 'lpf state/1'); L(m, 'Rule-based split/1', 'P_fc state/1');
L(m, 'Rule-based split/1', 'P_fc_ref/1');
note(m, ['Energy management, 1 s steps (ems_rule.m): fuel cell follows the filtered bus demand + SOC correction, ' ...
         'ramp limited. The SOC memory takes the value of the previous solver step (no algebraic loop through the network). ' ...
         'Parameters: EMS_init.m']);
finish(root, 'EMS', m);
end


function part_motor_car(root)
% Car: the same library Motor & Drive block, now on a real shaft (no speed source).
m = start_sub('P12_Motor_car');
add_block('simulink/Ports & Subsystems/In1', [m '/T_cmd'], 'Position', [30 80 60 94]);
s2ps([m '/Tr'], 'N*m', [210 77 240 97]);
mo = [m '/Motor & Drive'];
add_block('ee_lib/Electromechanical/Motor & Drive (System Level)', mo, 'Position', [300 60 420 200]);
wmax = '1.1*P12.veh.v_max/P12.veh.r_wheel*P12.veh.gear';
set_param(mo, 'torque_speed_param', 'ee.enum.electromech.envelope.torque_power', ...
    'torque_max', 'P12.mot.T_max', 'power_max', 'P12.mot.P_peak', 'losses_param', '3', ...
    'w_eff_vec', ['[-1 -0.5 0 0.5 1]*' wmax], 'w_eff_vec_unit', 'rad/s', 'T_eff_vec', '[0 1 2 3]/3*P12.mot.T_max', ...
    'efficiency_mat', '100*P12.mot.eta_inv*P12.veh.eta_gear*ones(5, 4)', 'J', '0.05', 'speed0', '0');
add_block('fl_lib/Mechanical/Rotational Elements/Mechanical Rotational Reference', [m '/Mech ref'], 'Position', [560 340 600 380]);
add_block('fl_lib/Electrical/Electrical Sensors/Current Sensor', [m '/Current Sensor'], 'Position', [520 40 560 80]);
add_block('fl_lib/Electrical/Electrical Sensors/Voltage Sensor', [m '/Voltage Sensor'], 'Position', [600 100 640 160]);
% auxiliaries (pumps, fans, 12 V): constant current load P_aux / Vbus
add_block('fl_lib/Electrical/Electrical Sources/Controlled Current Source', [m '/Auxiliaries'], 'Position', [680 180 720 240]);
add_block('fl_lib/Physical Signals/Sources/PS Constant', [m '/I_aux'], 'constant', 'P12.mot.P_aux/P12.dcdc.Vbus', ...
    'constant_unit', 'A', 'Position', [600 260 640 290]);
cport([m '/+'], 1, 'Right', [800 50 830 70]);
cport([m '/-'], 2, 'Right', [800 200 830 220]);
cport([m '/shaft'], 3, 'Right', [800 300 830 320]);
ps2s([m '/I'], 'A', [640 20 670 40]); ps2s([m '/V'], 'V', [700 140 730 160]); ps2s([m '/w'], 'rad/s', [300 260 330 280]);
add_block('simulink/Math Operations/Product', [m '/P = V*I'], 'Position', [780 380 810 420]);
outs = {'P_bus', 'I_bus', 'w_motor'};
for k = 1:numel(outs)
    add_block('simulink/Ports & Subsystems/Out1', [m '/' outs{k}], 'Position', [900 340+50*k 930 354+50*k]);
end
h = @(x) get_param([m '/' x], 'PortHandles');
mm = h('Motor & Drive'); is = h('Current Sensor'); vs = h('Voltage Sensor'); ax = h('Auxiliaries');
L(m, 'T_cmd/1', 'Tr/1');
P(m, h('Tr').RConn(1), mm.LConn(2));
P(m, mm.LConn(3), h('shaft').RConn(1)); P(m, mm.RConn(3), h('Mech ref').LConn(1));
P(m, mm.RConn(2), h('w').LConn(1));
P(m, h('+').RConn(1), is.LConn(1)); P(m, is.RConn(2), mm.LConn(1)); P(m, mm.RConn(1), h('-').RConn(1));
P(m, is.RConn(2), ax.RConn(2)); P(m, ax.LConn(1), h('-').RConn(1)); P(m, h('I_aux').RConn(1), ax.RConn(1));
P(m, vs.LConn(1), h('+').RConn(1)); P(m, vs.RConn(2), h('-').RConn(1));
P(m, is.RConn(1), h('I').LConn(1)); P(m, vs.RConn(1), h('V').LConn(1));
L(m, 'I/1', 'P = V*I/1'); L(m, 'V/1', 'P = V*I/2'); L(m, 'P = V*I/1', 'P_bus/1'); L(m, 'I/1', 'I_bus/1'); L(m, 'w/1', 'w_motor/1');
note(m, ['Car: library Motor & Drive (System Level) on the drive shaft (torque command from the driver), ' ...
         'efficiency eta_inv*eta_gear, plus the auxiliary load P_aux. Parameters: Car_init.m']);
finish(root, 'Motor', m);
end


function part_vehicle(root)
% Car: driver (speed controller) + reduction gear + wheel + body with road load and friction brakes.
m = start_sub('P12_Vehicle');
add_block('simulink/Ports & Subsystems/In1', [m '/v_ref'], 'Position', [30 60 60 74]);
add_block('simulink/Ports & Subsystems/In1', [m '/w_motor'], 'Position', [30 200 60 214]);
add_block('simulink/Continuous/Derivative', [m '/a_ref'], 'Position', [100 100 140 130]);
add_block('simulink/Math Operations/Sum', [m '/speed error'], 'Inputs', '+-', 'Position', [100 30 120 50]);
add_block('simulink/Continuous/PID Controller', [m '/Driver PI'], 'Controller', 'PI', ...
    'P', '2*P12.veh.mass', 'I', '0.2*P12.veh.mass', 'Position', [160 25 220 55]);
fcn([m '/Driver: force + torque split'], [300 40 480 220], { ...
    'function [T_cmd, F_brake] = drive(v_ref, a_ref, F_pi, w, v, P12)'
    '% Force needed = road load at v_ref + m*a_ref (feed-forward) + PI correction.'
    '% The motor gives what it can (torque, power and regen limits); the rest of'
    '% the braking force goes to the friction brakes.'
    'c = P12.veh;  g = 9.81;'
    'F = c.mass*a_ref + c.c_rr*c.mass*g*tanh(v_ref/0.1) + 0.5*c.rho*c.CdA*v_ref^2 + F_pi;'
    'T = F*c.r_wheel/c.gear;                               % motor torque wanted'
    'wm = max(abs(w), 10);'
    'T_up = min(P12.mot.T_max, P12.mot.P_peak/wm);'
    'T_dn = min(P12.mot.T_max, P12.mot.P_regen/wm) * min(max(v, 0), 1);   % no regen at standstill'
    'T_cmd = min(max(T, -T_dn), T_up);'
    'F_brake = min(F - T_cmd*c.gear/c.r_wheel, 0);          % < 0: friction brakes'
    'if v_ref < 0.05 && v < 0.3, T_cmd = 0; F_brake = -c.mass; end   % hold the car at a stop'});
cport([m '/shaft'], 1, 'Left', [30 300 60 320]);
add_block('fl_lib/Mechanical/Mechanisms/Gear Box', [m '/Reduction gear'], 'ratio', 'P12.veh.gear', 'Position', [120 290 200 330]);
add_block('fl_lib/Mechanical/Mechanisms/Wheel and Axle', [m '/Wheel'], 'R', 'P12.veh.r_wheel', 'Position', [260 290 340 330]);
add_block('fl_lib/Mechanical/Translational Elements/Mass', [m '/Car body'], 'mass', 'P12.veh.mass', 'Position', [420 260 460 300]);
add_block('fl_lib/Mechanical/Mechanical Sensors/Ideal Translational Motion Sensor', [m '/Speed sensor'], 'Position', [420 340 480 400]);
add_block('fl_lib/Mechanical/Mechanical Sources/Ideal Force Source', [m '/Road load + brakes'], 'Position', [540 280 600 340]);
add_block('fl_lib/Mechanical/Translational Elements/Mechanical Translational Reference', [m '/Ground'], 'Position', [560 420 600 460]);
ps2s([m '/speed'], 'm/s', [520 360 550 380]);
% 20 ms lag on the measured speeds (sensor): breaks the loop speed -> driver -> force -> speed
add_block('simulink/Continuous/Transfer Fcn', [m '/speed memory'], 'Denominator', '[0.02 1]', 'Position', [570 360 610 390]);
add_block('simulink/Continuous/Transfer Fcn', [m '/w memory'], 'Denominator', '[0.02 1]', 'Position', [100 195 140 220]);
add_block('simulink/User-Defined Functions/Fcn', [m '/resistance'], 'Position', [600 460 800 490], ...
    'Expr', '-(P12.veh.c_rr*P12.veh.mass*9.81*tanh(u(1)/0.1) + 0.5*P12.veh.rho*P12.veh.CdA*u(1)*abs(u(1))) + u(2)*tanh(u(1)/0.2)');
add_block('simulink/Signal Routing/Mux', [m '/vF'], 'Inputs', '2', 'Position', [570 460 575 490]);
s2ps([m '/F'], 'N', [830 465 860 485]);
outs = {'T_cmd', 'v', 'F_brake'};
for k = 1:numel(outs)
    add_block('simulink/Ports & Subsystems/Out1', [m '/' outs{k}], 'Position', [900 30+60*k 930 44+60*k]);
end
h = @(x) get_param([m '/' x], 'PortHandles');
L(m, 'speed/1', 'speed memory/1');
L(m, 'v_ref/1', 'speed error/1'); L(m, 'speed memory/1', 'speed error/2'); L(m, 'speed error/1', 'Driver PI/1');
L(m, 'v_ref/1', 'a_ref/1');
L(m, 'v_ref/1', 'Driver: force + torque split/1'); L(m, 'a_ref/1', 'Driver: force + torque split/2');
L(m, 'Driver PI/1', 'Driver: force + torque split/3'); L(m, 'w_motor/1', 'w memory/1'); L(m, 'w memory/1', 'Driver: force + torque split/4');
L(m, 'speed memory/1', 'Driver: force + torque split/5');
L(m, 'Driver: force + torque split/1', 'T_cmd/1'); L(m, 'Driver: force + torque split/2', 'F_brake/1');
L(m, 'speed/1', 'v/1');
P(m, h('shaft').RConn(1), h('Reduction gear').LConn(1)); P(m, h('Reduction gear').RConn(1), h('Wheel').LConn(1));
P(m, h('Wheel').RConn(1), h('Car body').LConn(1)); P(m, h('Wheel').RConn(1), h('Speed sensor').LConn(1));
P(m, h('Speed sensor').RConn(1), h('Ground').LConn(1)); P(m, h('Speed sensor').RConn(2), h('speed').LConn(1));
P(m, h('Road load + brakes').LConn(1), h('Wheel').RConn(1)); P(m, h('Road load + brakes').RConn(2), h('Ground').LConn(1));
L(m, 'speed memory/1', 'vF/1'); L(m, 'Driver: force + torque split/2', 'vF/2'); L(m, 'vF/1', 'resistance/1'); L(m, 'resistance/1', 'F/1');
P(m, h('F').RConn(1), h('Road load + brakes').RConn(1));
note(m, ['Car (Mirai class): driver = speed PI + feed-forward, torque split motor / friction brakes; ' ...
         'reduction gear, wheel, body mass, rolling resistance + aerodynamic drag. Parameters: Car_init.m (veh)']);
finish(root, 'Vehicle', m);
end


function test_models_car(root)
% Car driven over the cycle on an ideal 650 V bus: speed tracking and bus power
m = start_model('P12_Vehicle_test', 'P12_T', true, 'car');
add_block('simulink/Sources/From Workspace', [m '/Drive cycle'], 'VariableName', 'P12_speed_ts', ...
    'Interpolate', 'on', 'OutputAfterFinalValue', 'Holding final value', 'Position', [40 90 120 120]);
ref(m, 'P12_Vehicle', 'Vehicle', [200 70 320 230]);
ref(m, 'P12_Motor_car', 'Motor', [420 70 540 230]);
vsrc(m, 'Bus', 'P12.dcdc.Vbus', [640 100 680 140]);
gnd(m, [650 280]);
h = @(b) get_param([m '/' b], 'PortHandles');
L(m, 'Drive cycle/1', 'Vehicle/1'); L(m, 'Motor/3', 'Vehicle/2'); L(m, 'Vehicle/1', 'Motor/1');
P(m, h('Motor').RConn(1), h('Bus').LConn(1)); P(m, h('Motor').RConn(2), h('Bus').RConn(1));
P(m, h('Motor').RConn(3), h('Vehicle').LConn(1));
P(m, h('Bus').RConn(1), h('Ref').LConn(1)); P(m, h('Solver').RConn(1), h('Ref').LConn(1));
lg = {'v_ref', 'Drive cycle/1'; 'v', 'Vehicle/2'; 'T_cmd', 'Vehicle/1'; 'F_brake', 'Vehicle/3'; 'P_bus', 'Motor/1'; 'w_motor', 'Motor/3'};
for k = 1:size(lg, 1)
    add_block('simulink/Sinks/To Workspace', [m '/log ' lg{k, 1}], 'VariableName', lg{k, 1}, 'SaveFormat', 'Array', ...
        'SampleTime', '[1 0.5]', 'Position', [760 40+40*k 840 58+40*k]);
    L(m, lg{k, 2}, ['log ' lg{k, 1} '/1']);
end
add_block('simulink/Sinks/Scope', [m '/Scope'], 'NumInputPorts', '2', 'Position', [760 340 810 400]);
add_block('simulink/Signal Routing/Mux', [m '/mx'], 'Inputs', '2', 'Position', [720 330 725 370]);
L(m, 'Drive cycle/1', 'mx/1'); L(m, 'Vehicle/2', 'mx/2'); L(m, 'mx/1', 'Scope/1'); L(m, 'Motor/1', 'Scope/2');
finish(root, 'Vehicle', m);
end


% ===================================================================== test models
function test_models(root)
% FC on the 2.5 Ohm test load (same test as FC.slx): expect ~52.1 V, 20.8 A
m = start_model('P12_FC_test', '5');
ref(m, 'P12_FC', 'FC', [200 100 320 260]);
add_block('fl_lib/Electrical/Electrical Elements/Resistor', [m '/R load'], 'R', 'P12.fclib.Rload', ...
    'Position', [420 150 460 190], 'Orientation', 'down');
gnd(m, [420 260]);
h = @(b) get_param([m '/' b], 'PortHandles');
P(m, h('FC').RConn(1), h('R load').LConn(1)); P(m, h('FC').RConn(2), h('R load').RConn(1));
P(m, h('FC').RConn(2), h('Ref').LConn(1)); P(m, h('Solver').RConn(1), h('Ref').LConn(1));
logs(m, 'FC', {'I_fc', 'V_fc', 'H2_gps'}, [1 2 3]);
finish(root, 'FC', m);

% H2 tank drained at the rated stack consumption for 10 minutes
m = start_model('P12_H2Tank_test', '600', false);
set_param(m, 'SolverType', 'Variable-step', 'Solver', 'daessc', 'MaxStep', '1');
add_block('simulink/Sources/Constant', [m '/H2 flow'], 'Value', 'P12.fclib.N_cell*P12.fc.I_test/(2*96485)*2.016', ...
    'Position', [60 80 160 110]);
ref(m, 'P12_H2Tank', 'H2 Tank', [220 60 340 200]);
L(m, 'H2 flow/1', 'H2 Tank/1');
logs(m, 'H2 Tank', {'p_tank', 'm_H2', 'H2_used'}, [1 2 4]);
finish(root, 'H2Tank', m);

% DC-DC between the FC test-point voltage and a 36 V bus, P_ref = rated power
m = start_model('P12_DCDC_test', '5');
add_block('simulink/Sources/Constant', [m '/P_ref'], 'Value', 'P12.fc.P_rated', 'Position', [60 80 120 110]);
ref(m, 'P12_DCDC', 'DC-DC', [220 60 340 220]);
vsrc(m, 'FC side', 'P12.fc.V_test', [100 160 140 200]);
vsrc(m, 'Bus', 'P12.dcdc.Vbus', [460 160 500 200]);
gnd(m, [470 300]);
add_block('fl_lib/Electrical/Electrical Elements/Electrical Reference', [m '/Ref FC side'], 'Position', [100 260 120 280]);
h = @(b) get_param([m '/' b], 'PortHandles');
d = h('DC-DC');
L(m, 'P_ref/1', 'DC-DC/1');
P(m, h('FC side').LConn(1), d.LConn(1)); P(m, h('FC side').RConn(1), d.LConn(2));
P(m, d.RConn(1), h('Bus').LConn(1)); P(m, d.RConn(2), h('Bus').RConn(1));
P(m, h('FC side').RConn(1), h('Ref FC side').LConn(1));
P(m, h('Bus').RConn(1), h('Ref').LConn(1)); P(m, h('Solver').RConn(1), h('Ref').LConn(1));
logs(m, 'DC-DC', {'I_dc', 'D'}, [2 1]);
finish(root, 'DC-DC', m);

% Battery + its converter feeding a 1 kW resistive load on the 36 V bus
m = start_model('P12_Battery_test', '60');
ref(m, 'P12_Battery', 'Battery', [200 100 320 260]);
add_block('fl_lib/Electrical/Electrical Elements/Resistor', [m '/R 1 kW'], 'R', 'P12.dcdc.Vbus^2/1000', ...
    'Position', [420 150 460 190], 'Orientation', 'down');
gnd(m, [420 260]);
h = @(b) get_param([m '/' b], 'PortHandles');
P(m, h('Battery').RConn(1), h('R 1 kW').LConn(1)); P(m, h('Battery').RConn(2), h('R 1 kW').RConn(1));
P(m, h('Battery').RConn(2), h('Ref').LConn(1)); P(m, h('Solver').RConn(1), h('Ref').LConn(1));
logs(m, 'Battery', {'SOC', 'I_batt', 'V_batt', 'P_batt'}, [1 2 3 4]);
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
P(m, h('Motor').RConn(1), h('Bus').LConn(1)); P(m, h('Motor').RConn(2), h('Bus').RConn(1));
P(m, h('Bus').RConn(1), h('Ref').LConn(1)); P(m, h('Solver').RConn(1), h('Ref').LConn(1));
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
function system_model(root, scen)
car = strcmp(scen, 'car');
% Layout after the FCEV reference application: inputs on the left, controller on
% top, the electric plant (Simscape network) in the middle, logging on the right.
% Signals go through Goto/From tags so the plant wiring stays readable.
Vbus = evalin('base', 'P12.dcdc.Vbus');
if car, name = 'P12_FCEV'; else, name = 'P12_FCEV_1kW'; end
m = start_model(name, 'P12_T', true, scen);
if car
    area(m, 'Drive cycle (speed) + power reference', [20 50 230 200]);
else
    area(m, 'Power profile', [20 50 230 200]);
end
area(m, 'Controllers', [260 50 620 200]);
if car, ttl = sprintf('Electric plant + car (H2 tank | FC side | %g V DC bus | battery | motor -> gear -> wheel -> body)', Vbus);
else, ttl = sprintf('Electric plant (Simscape network: H2 tank | FC side | %g V DC bus | battery side)', Vbus); end
area(m, ttl, [20 230 1000 860]);
area(m, 'Logging and visualization', [1030 50 1330 1300 + 300 * car]);

add_block('simulink/Sources/From Workspace', [m '/Power Profile'], 'VariableName', 'P12_profile_ts', ...
    'Interpolate', 'off', 'OutputAfterFinalValue', 'Holding final value', 'Position', [50 110 150 140]);
goto(m, 'P_dem', [170 115 210 135]); L(m, 'Power Profile/1', 'Goto P_dem/1');
if car
    set_param([m '/Power Profile'], 'Position', [50 150 150 180]);
    add_block('simulink/Sources/From Workspace', [m '/Drive Cycle'], 'VariableName', 'P12_speed_ts', ...
        'Interpolate', 'on', 'OutputAfterFinalValue', 'Holding final value', 'Position', [50 80 150 110]);
    goto(m, 'v_ref', [170 85 210 105]); L(m, 'Drive Cycle/1', 'Goto v_ref/1');
end

ref(m, 'P12_EMS', 'EMS (controller)', [400 90 520 170]);
from(m, 'P_bus', [280 100 320 120]); from(m, 'SOC', [300 140 340 160]);
% P_bus is measured on the network: take the previous solver step (breaks the loop network -> EMS -> network)
add_block('simulink/Discrete/Memory', [m '/P_bus memory'], 'Position', [330 97 360 123]);
L(m, 'From P_bus/1', 'P_bus memory/1'); L(m, 'P_bus memory/1', 'EMS (controller)/1'); L(m, 'From SOC/1', 'EMS (controller)/2');
goto(m, 'P_fc', [550 120 590 140]); L(m, 'EMS (controller)/1', 'Goto P_fc/1');

% plant
ref(m, 'P12_FC', 'Fuel Cell', [40 300 150 500]);
ref(m, 'P12_H2Tank', 'H2 Tank', [60 640 170 760]);
xy = get_param(get_param([m '/H2 Tank'], 'PortHandles').Inport(1), 'Position');
from(m, 'H2_gps', [xy(1) - 60 xy(2) - 9 xy(1) - 10 xy(2) + 9]); L(m, 'From H2_gps/1', 'H2 Tank/1');
if car, ref(m, 'P12_DCDC_boost', 'DC-DC (FC)', [330 310 470 450]);
else, ref(m, 'P12_DCDC', 'DC-DC (FC)', [330 310 470 450]); end
ref(m, 'P12_Battery', 'Battery', [620 470 740 600]);
if car
    ref(m, 'P12_Motor_car', 'Motor', [800 300 900 420]);
    ref(m, 'P12_Vehicle', 'Vehicle', [780 560 900 680]);
    from(m, 'T_cmd', [740 330 780 350]); L(m, 'From T_cmd/1', 'Motor/1');
    xy = get_param(get_param([m '/Vehicle'], 'PortHandles').Inport(1), 'Position');
    from(m, 'v_ref', [xy(1) - 60 xy(2) - 9 xy(1) - 10 xy(2) + 9]); L(m, 'From v_ref/1', 'Vehicle/1');
    xy = get_param(get_param([m '/Vehicle'], 'PortHandles').Inport(2), 'Position');
    from(m, 'w_motor', [xy(1) - 60 xy(2) - 9 xy(1) - 10 xy(2) + 9]); L(m, 'From w_motor/1', 'Vehicle/2');
else
    ref(m, 'P12_Motor', 'Motor', [800 300 900 420]);
end
from(m, 'P_fc', [260 320 300 340]); L(m, 'From P_fc/1', 'DC-DC (FC)/1');
if ~car, from(m, 'P_dem', [740 330 780 350]); L(m, 'From P_dem/1', 'Motor/1'); end
add_block('fl_lib/Electrical/Electrical Elements/Electrical Reference', [m '/Ref FC side'], 'Position', [250 560 270 580]);
add_block('fl_lib/Electrical/Electrical Elements/Electrical Reference', [m '/Ref'], 'Position', [560 780 580 800]);
set_param([m '/Solver'], 'Position', [480 780 520 810]);   % added by start_model
h = @(b) get_param([m '/' b], 'PortHandles');
f = h('Fuel Cell'); d = h('DC-DC (FC)'); b = h('Battery'); mo = h('Motor');
add_line(m, f.RConn(1), d.LConn(1), 'autorouting', 'smart'); add_line(m, f.RConn(2), d.LConn(2), 'autorouting', 'smart');
add_line(m, f.RConn(2), h('Ref FC side').LConn(1), 'autorouting', 'smart');
add_line(m, d.RConn(1), mo.RConn(1), 'autorouting', 'smart'); add_line(m, d.RConn(2), mo.RConn(2), 'autorouting', 'smart');
add_line(m, b.RConn(1), d.RConn(1), 'autorouting', 'smart'); add_line(m, b.RConn(2), d.RConn(2), 'autorouting', 'smart');
if car, add_line(m, mo.RConn(3), h('Vehicle').LConn(1), 'autorouting', 'smart'); end   % drive shaft
% DC-link capacitor: gives the bus voltage a state, so the two converters (FC side: current controlled,
% battery side: voltage source) start from a consistent bus voltage
add_block('fl_lib/Electrical/Electrical Elements/Capacitor', [m '/DC link'], 'c', '1e-3', 'Position', [560 330 600 390]);
set_param([m '/DC link'], 'vc_specify', 'on', 'vc', 'P12.dcdc.Vbus', 'vc_unit', 'V', 'vc_priority', 'High');
cl = h('DC link');
add_line(m, cl.LConn(1), b.RConn(1), 'autorouting', 'smart'); add_line(m, cl.RConn(1), b.RConn(2), 'autorouting', 'smart');
add_line(m, h('Ref').LConn(1), d.RConn(2), 'autorouting', 'smart'); add_line(m, h('Solver').RConn(1), d.RConn(1), 'autorouting', 'smart');
% outputs of the parts -> tags
tags = {'Fuel Cell', {'I_fc', 'V_fc', 'H2_gps', 'H2_nlpm', 'P_heat'}, [220 300];
        'H2 Tank', {'p_tank', 'm_H2', 'tank_pct', 'H2_used'}, [200 640];
        'DC-DC (FC)', {'D', 'I_dc'}, [490 320];
        'Battery', {'SOC', 'I_batt', 'V_batt', 'P_batt'}, [720 480];
        'Motor', {'P_bus', 'I_bus'}, [960 310]};
if car
    tags(end, :) = {'Motor', {'P_bus', 'I_bus', 'w_motor'}, [960 310]};
    tags(end + 1, :) = {'Vehicle', {'T_cmd', 'v', 'F_brake'}, [960 560]};
end
for r = 1:size(tags, 1)
    for k = 1:numel(tags{r, 2})
        pp = get_param([m '/' tags{r, 1}], 'PortHandles');
        xy = get_param(pp.Outport(k), 'Position');          % place the tag at its port
        goto(m, tags{r, 2}{k}, [xy(1) + 30 xy(2) - 9 xy(1) + 100 xy(2) + 9]);
        L(m, sprintf('%s/%d', tags{r, 1}, k), ['Goto ' tags{r, 2}{k} '/1']);
    end
end

% logging: names as in P12_sim_script, sampled at k + 0.5 s
lg = {'P_dem','P_bus','I_bus','P_fc','I_fc','V_fc','H2_gps','H2_nlpm','P_heat','H2_used','p_tank','m_H2','tank_pct', ...
      'D','I_dc','SOC','I_batt','V_batt','P_batt'};
if car, lg = [lg, {'v_ref', 'v', 'T_cmd', 'F_brake', 'w_motor'}]; end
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
grp = {{'P_dem', 'P_fc', 'P_batt'}, {'SOC'}, {'I_fc', 'I_batt', 'I_bus'}, {'p_tank'}};
if car, grp = [{{'v_ref', 'v'}}, grp]; end
y_end = 80 + 34 * numel(lg) + 20;
add_block('simulink/Sinks/Scope', [m '/Visualization'], 'NumInputPorts', num2str(numel(grp)), ...
    'Position', [1240 y_end 1300 y_end + 72 * numel(grp)]);
for g = 1:numel(grp)
    y0 = y_end + 72 * (g - 1);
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
    ['P12 fuel cell + battery hybrid power system (' scen ' scenario) built from Simscape library blocks. ' ...
     'Layout after the MathWorks FCEV reference application. Each block is a file in its part folder; run with run_P12(''mode'',''simscape'', ''scenario'', ''' scen ''').']);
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

function m = start_model(name, stop, physical, scen)
if nargin < 3, physical = true; end
if nargin < 4, scen = '1kW'; end
if bdIsLoaded(name), close_system(name, 0); end
new_system(name);
m = name;
set_param(m, 'StopTime', stop, 'InitFcn', sprintf('P12_scenario = ''%s''; P12_setup', scen), 'ReturnWorkspaceOutputs', 'on');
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

function P(m, a, b)
% physical connection between two port handles
add_line(m, a, b, 'autorouting', 'smart');
end

function c = conv_lib()
c = sprintf('ee_lib/Semiconductors &\nConverters/Converters/');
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
