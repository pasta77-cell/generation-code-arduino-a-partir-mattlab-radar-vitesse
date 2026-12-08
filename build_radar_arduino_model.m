function mdlName = build_radar_arduino_model(modeTest, serialPort)
%BUILD_RADAR_ARDUINO_MODEL Programmatically builds the Simulink Arduino Uno model:
%   modeTest = false -> `radar_vitesse_arduino.slx` (real 2x HC-SR04 sensors)
%   modeTest = true  -> `radar_vitesse_bench_test.slx` (sensorless live bench test)
%
% Cross-platform (Windows & Linux) & cross-version friendly:
%   - Defaults to Automatic COM port detection (works on Windows COMx and Linux /dev/ttyACMx).
%   - Pass serialPort (e.g. "COM4" or "/dev/ttyACM0") only if you want a manual port override.
%
% Pinout (Arduino Uno R3, 9600 baud):
%   HC-SR04 #1 (Entry) : TRIG D2, ECHO D3
%   HC-SR04 #2 (Exit)  : TRIG D4, ECHO D5 (30 cm spacing)
%   Green LED (Normal) : D8  (<= 3.0 km/h)
%   Red LED (Overspeed): D9  (>  3.0 km/h)
%   Active Buzzer      : D10 (>  3.0 km/h, digital 5V, no PWM)
%   Onboard Uno LED    : D13 (mirrors Red LED / overspeed)
%   I2C 16x2 LCD       : VCC 5V, GND GND, SDA A4, SCL A5 (auto 0x27 / 0x3F)
%   USB Serial Port 0  : D0/D1 (do not wire) -> sends 4-byte packet to MATLAB
%
% Requires: Simulink Support Package for Arduino Hardware.

if nargin < 1 || isempty(modeTest)
    modeTest = false;
end
if nargin < 2
    serialPort = "";
else
    serialPort = string(serialPort);
end

% Verify Simulink Support Package for Arduino Hardware is installed
if isempty(which("arduinolib"))
    error("RadarVitesse:MissingArduinoSupportPackage", ...
        "Simulink Support Package for Arduino Hardware is not installed yet.\n" + ...
        "In MATLAB: Home -> Add-Ons -> Get Hardware Support Packages -> " + ...
        "install 'Simulink Support Package for Arduino Hardware', then re-run this script.");
end

projDir = fileparts(mfilename("fullpath"));
if isempty(projDir)
    projDir = pwd;
end

if logical(modeTest)
    mdlName = "radar_vitesse_bench_test";
else
    mdlName = "radar_vitesse_arduino";
end
mdlPath = fullfile(projDir, mdlName + ".slx");

% Close existing model if open
if bdIsLoaded(mdlName)
    close_system(mdlName, 0);
end

% Load Arduino Simulink libraries (supports both newer and older MATLAB releases)
load_system("arduinolib");
hasSensorLib = ~isempty(which("arduinosensorlib"));
if hasSensorLib
    load_system("arduinosensorlib");
end

blkUltrasonic = findArduinoBlock({"arduinosensorlib", "arduinolib"}, "Ultrasonic");
blkDigitalOut = findArduinoBlock({"arduinolib"}, "Digital Output");
blkSerialTx   = findArduinoBlock({"arduinolib", "arduinocommunicationlib"}, "Serial Transmit");

% Create fresh Simulink model
new_system(mdlName);
if usejava("desktop")
    open_system(mdlName);
end

% ---------- Hardware & Solver Configuration (Arduino Uno) ----------
set_param(mdlName, "HardwareBoard", "Arduino Uno");
set_param(mdlName, "SolverType", "Fixed-step");
set_param(mdlName, "Solver", "FixedStepDiscrete");
set_param(mdlName, "FixedStep", "0.05");
set_param(mdlName, "StopTime", "inf");

% Configure serial port (Automatic by default for Windows & Linux portability) & 9600 baud
try
    ct = get_param(mdlName, "CoderTargetData");
    if isstruct(ct)
        if isfield(ct, "HostBoardConnection")
            if strlength(serialPort) == 0
                if isfield(ct.HostBoardConnection, "AppDownload_port_source")
                    ct.HostBoardConnection.AppDownload_port_source = "Automatically";
                end
            else
                if isfield(ct.HostBoardConnection, "AppDownload_port_source")
                    ct.HostBoardConnection.AppDownload_port_source = "Manually Specify";
                end
                if isfield(ct.HostBoardConnection, "AppDownload_COMPort_specify")
                    ct.HostBoardConnection.AppDownload_COMPort_specify = char(serialPort);
                end
            end
        end
        if isfield(ct, "Serial") && isfield(ct.Serial, "Serial0_baud_rate")
            ct.Serial.Serial0_baud_rate = "9600";
        end
        set_param(mdlName, "CoderTargetData", ct);
    end
catch ME
    warning("RadarVitesse:CoderTargetConfig", ...
        "Could not pre-set CoderTargetData serial fields (%s). Using Arduino Uno defaults.", ME.message);
end

% ---------- Add Input Blocks ----------
if logical(modeTest)
    % Sensorless bench-test inputs (avoids 1s pulseIn() stall on floating ECHO pins)
    in1Name = "SimSensor1_Stub";
    in2Name = "SimSensor2_Stub";
    add_block("simulink/Sources/Constant", mdlName + "/" + in1Name, ...
        "Position", [55, 75, 165, 110], ...
        "Value", "0", "OutDataTypeStr", "double", "SampleTime", "0.05");
    add_block("simulink/Sources/Constant", mdlName + "/" + in2Name, ...
        "Position", [55, 165, 165, 200], ...
        "Value", "0", "OutDataTypeStr", "double", "SampleTime", "0.05");
else
    % Real HC-SR04 Ultrasonic Sensor blocks (2 signal pins: TRIG + ECHO)
    in1Name = "HC_SR04_1_Entry";
    in2Name = "HC_SR04_2_Exit";
    us1 = mdlName + "/" + in1Name;
    add_block(blkUltrasonic, us1, "Position", [40, 65, 185, 120]);
    configureUltrasonicBlock(us1, "2", "3", "0.05");

    us2 = mdlName + "/" + in2Name;
    add_block(blkUltrasonic, us2, "Position", [40, 155, 185, 210]);
    configureUltrasonicBlock(us2, "4", "5", "0.05");
end

% MODE_TEST constant block
mtBlk = mdlName + "/MODE_TEST";
add_block("simulink/Sources/Constant", mtBlk, ...
    "Position", [75, 250, 150, 285], ...
    "Value", string(logical(modeTest)), ...
    "OutDataTypeStr", "boolean", ...
    "SampleTime", "0.05");

% ---------- Add MATLAB Function Block (RadarController) ----------
ctrlBlk = mdlName + "/RadarController";
add_block("simulink/User-Defined Functions/MATLAB Function", ctrlBlk, ...
    "Position", [275, 65, 460, 305]);

% Load script text from radar_controller.m into the Stateflow EMChart
scriptPath = fullfile(projDir, "radar_controller.m");
scriptText = fileread(scriptPath);
rt = sfroot;
emChart = rt.find("-isa", "Stateflow.EMChart", "Path", char(ctrlBlk));
if isempty(emChart)
    error("RadarVitesse:MissingEMChart", "Could not locate MATLAB Function chart at %s", ctrlBlk);
end
emChart.Script = scriptText;

% ---------- Add Output Blocks ----------
% I2C 16x2 LCD Display (SDA=A4, SCL=A5, auto-detects 0x27 / 0x3F)
lcdBlk = mdlName + "/LCD_I2C_16x2";
add_block("simulink/User-Defined Functions/MATLAB System", lcdBlk, ...
    "Position", [565, 25, 710, 95], ...
    "System", "I2C_LCD_Display");

% Green LED (Normal <= 3.0 km/h) -> D8
gLed = mdlName + "/LED_Verte_D8";
add_block(blkDigitalOut, gLed, "Position", [565, 115, 695, 155]);
configureDigitalOutBlock(gLed, "8");

% Red LED (Overspeed > 3.0 km/h) -> D9
rLed = mdlName + "/LED_Rouge_D9";
add_block(blkDigitalOut, rLed, "Position", [565, 175, 695, 215]);
configureDigitalOutBlock(rLed, "9");

% Built-in Arduino Uno LED (mirrors Red LED / overspeed for sensorless test) -> D13
unoLed = mdlName + "/LED_Uno_D13";
add_block(blkDigitalOut, unoLed, "Position", [565, 235, 695, 275]);
configureDigitalOutBlock(unoLed, "13");

% Active Buzzer (Overspeed > 3.0 km/h, normal digital 5V, no PWM) -> D10
buzBlk = mdlName + "/Buzzer_D10";
add_block(blkDigitalOut, buzBlk, "Position", [565, 295, 695, 335]);
configureDigitalOutBlock(buzBlk, "10");

% ---------- Add Enabled Subsystem for Serial Transmit (Port 0) ----------
subBlk = mdlName + "/SendToLaptop";
add_block("simulink/Ports & Subsystems/Enabled Subsystem", subBlk, ...
    "Position", [565, 360, 710, 425]);

delete_line(subBlk, "In1/1", "Out1/1");
delete_block(subBlk + "/Out1");
set_param(subBlk + "/In1", "Name", "packet", "Position", [40, 80, 70, 94]);

txBlk = subBlk + "/SerialTransmit_Port0";
add_block(blkSerialTx, txBlk, "Position", [175, 62, 310, 112]);
configureSerialTxBlock(txBlk, "0");
add_line(subBlk, "packet/1", "SerialTransmit_Port0/1", "autorouting", "on");

% ---------- Wire Top-Level Signals ----------
add_line(mdlName, in1Name + "/1",  "RadarController/1", "autorouting", "on");
add_line(mdlName, in2Name + "/1",  "RadarController/2", "autorouting", "on");
add_line(mdlName, "MODE_TEST/1",   "RadarController/3", "autorouting", "on");

add_line(mdlName, "RadarController/1", "LCD_I2C_16x2/1",      "autorouting", "on");
add_line(mdlName, "RadarController/3", "LCD_I2C_16x2/2",      "autorouting", "on");
add_line(mdlName, "RadarController/5", "LCD_I2C_16x2/3",      "autorouting", "on");
add_line(mdlName, "RadarController/2", "LED_Verte_D8/1",      "autorouting", "on");
add_line(mdlName, "RadarController/3", "LED_Rouge_D9/1",      "autorouting", "on");
add_line(mdlName, "RadarController/3", "LED_Uno_D13/1",       "autorouting", "on");
add_line(mdlName, "RadarController/4", "Buzzer_D10/1",        "autorouting", "on");
add_line(mdlName, "RadarController/5", "SendToLaptop/Enable", "autorouting", "on");
add_line(mdlName, "RadarController/6", "SendToLaptop/1",      "autorouting", "on");

% Save final model
save_system(mdlName, mdlPath);
fprintf("\nModel created and saved: %s\n", mdlPath);
fprintf("MODE_TEST is currently : %s\n", string(logical(modeTest)));
fprintf("Host COM port mode     : %s\n", ternary(strlength(serialPort) == 0, "Automatically", serialPort));
end

% =========================================================================
% Cross-release Helper Functions
% =========================================================================
function blkPath = findArduinoBlock(libList, namePattern)
for k = 1:numel(libList)
    lib = libList{k};
    if isempty(which(lib))
        continue;
    end
    if ~bdIsLoaded(lib)
        load_system(lib);
    end
    matches = find_system(lib, "LookUnderMasks", "none", "Regexp", "on", "Name", namePattern);
    valid = {};
    for i = 1:numel(matches)
        b = matches{i};
        if ~strcmp(b, lib)
            bType = get_param(b, "BlockType");
            if ~strcmp(bType, "SubSystem") || ~isempty(get_param(b, "MaskType"))
                valid{end+1} = b; %#ok<AGROW>
            end
        end
    end
    if ~isempty(valid)
        [~, idx] = min(cellfun(@length, valid));
        blkPath = valid{idx};
        return;
    end
end
error("RadarVitesse:BlockNotFound", "Could not find block matching '%s' in Arduino libraries.", namePattern);
end

function configureUltrasonicBlock(blk, trigPin, echoPin, sampleTime)
dp = get_param(blk, "DialogParameters");
names = fieldnames(dp);
setIfPresent(blk, names, {"NumSignalPins"}, "2");
setIfPresent(blk, names, {"TrigPin", "TriggerPin", "trigPin"}, trigPin);
setIfPresent(blk, names, {"EchoPin", "echoPin"}, echoPin);
setIfPresent(blk, names, {"SampleTime_", "SampleTime", "sampleTime"}, sampleTime);
end

function configureDigitalOutBlock(blk, pinNum)
dp = get_param(blk, "DialogParameters");
names = fieldnames(dp);
setIfPresent(blk, names, {"pinNumber", "Pin", "PinNumber"}, pinNum);
end

function configureSerialTxBlock(blk, portNum)
dp = get_param(blk, "DialogParameters");
names = fieldnames(dp);
setIfPresent(blk, names, {"portNumber", "Port", "SerialPort"}, portNum);
setIfPresent(blk, names, {"sendmode"}, "write");
setIfPresent(blk, names, {"header"}, "[]");
setIfPresent(blk, names, {"terminator"}, "[]");
end

function setIfPresent(blk, dialogNames, candidates, val)
for i = 1:numel(candidates)
    c = candidates{i};
    if any(strcmp(dialogNames, c))
        set_param(blk, c, val);
        return;
    end
end
end

function out = ternary(cond, a, b)
if cond
    out = a;
else
    out = b;
end
end
