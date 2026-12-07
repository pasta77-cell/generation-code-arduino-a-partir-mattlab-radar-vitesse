function radar_logger(port, baudRate, limitKmh, maxRecords)
%RADAR_LOGGER Receives speed measurements from Arduino Uno over USB Serial
% and saves them into a live MATLAB Workspace table (`radar_db`) plus
% `radar_database.csv` and `radar_database.mat` in the Current Folder.
%
% Usage:
%   radar_logger                        % Auto-detects Arduino port (Windows COMx or Linux /dev/ttyACMx)
%   radar_logger("COM4")                % Specify Windows COM port manually
%   radar_logger("/dev/ttyACM0", 9600)  % Custom port / baud
%   radar_logger("", 9600, 2.0, 5)      % Auto-detect port, stop after 5 detections
%
% Press Ctrl+C in the MATLAB Command Window to stop logging cleanly.

if nargin < 1 || strlength(string(port)) == 0
    port = detectArduinoPort();
else
    port = string(port);
end

if nargin < 2 || isempty(baudRate)
    baudRate = 9600;
end
if nargin < 3 || isempty(limitKmh)
    limitKmh = 2.0;
end
if nargin < 4 || isempty(maxRecords)
    maxRecords = inf;
end

% Save database files in the folder containing this script (also visible in left panel)
outDir  = fileparts(mfilename("fullpath"));
if isempty(outDir)
    outDir = pwd;
end
csvPath = fullfile(outDir, "radar_database.csv");
matPath = fullfile(outDir, "radar_database.mat");

% Load existing database if present, otherwise initialize empty table
if isfile(matPath)
    loaded = load(matPath, "radar_db");
    if isfield(loaded, "radar_db") && istable(loaded.radar_db)
        radar_db = loaded.radar_db;
    else
        radar_db = makeEmptyTable();
    end
else
    radar_db = makeEmptyTable();
end

% Publish immediately to MATLAB Workspace & disk so files appear in left panel
assignin("base", "radar_db", radar_db);
saveDatabase(radar_db, csvPath, matPath);

fprintf("============================================================\n");
fprintf("  RADAR VITESSE - MATLAB Serial Database Logger\n");
fprintf("============================================================\n");
fprintf("Port      : %s @ %d baud\n", port, baudRate);
fprintf("CSV file  : %s\n", csvPath);
fprintf("MAT file  : %s\n", matPath);
fprintf("Existing  : %d recorded pass(es)\n", height(radar_db));
fprintf("Connecting to Arduino Uno (waiting 2s for reset)...\n");

sp = serialport(port, baudRate, "Timeout", 1);
cleanupObj = onCleanup(@() closePort(sp)); %#ok<NASGU>

pause(2.0);
flush(sp);

fprintf("Listening for detections... (Press Ctrl+C to stop cleanly)\n\n");
fprintf("%-4s | %-19s | %10s | %-7s | %-6s | %-6s\n", ...
    "ID", "Timestamp", "Speed", "Status", "LED", "Buzzer");
fprintf("%s\n", repmat('-', 1, 68));

receivedCount = 0;
while receivedCount < maxRecords
    if sp.NumBytesAvailable >= 1
        hdr = read(sp, 1, "uint8");
        if hdr == uint8(170)   % 0xAA sync header
            % Wait briefly for remaining 3 payload bytes: [hi, lo, exces]
            tWait = tic;
            while sp.NumBytesAvailable < 3 && toc(tWait) < 0.5
                pause(0.01);
            end
            if sp.NumBytesAvailable < 3
                continue;
            end
            payload = read(sp, 3, "uint8");
            hiByte  = uint16(payload(1));
            loByte  = uint16(payload(2));
            exces   = payload(3) > uint8(0);

            speedKmh = double(bitor(bitshift(hiByte, 8), loByte)) / 100.0;
            nextId   = uint32(height(radar_db) + 1);
            nowTime  = datetime("now", "Format", "yyyy-MM-dd HH:mm:ss");

            if exces
                statut = "EXCES";
                ledStr = "ROUGE";
                buzStr = "ON";
            else
                statut = "NORMAL";
                ledStr = "VERTE";
                buzStr = "OFF";
            end

            newRow = table(nextId, nowTime, speedKmh, limitKmh, statut, ledStr, buzStr, ...
                'VariableNames', {'ID', 'Timestamp', 'Vitesse_kmh', 'Limite_kmh', 'Statut', 'LED', 'Buzzer'});
            radar_db = [radar_db; newRow]; %#ok<AGROW>

            % Update MATLAB base Workspace and save CSV + MAT immediately
            assignin("base", "radar_db", radar_db);
            saveDatabase(radar_db, csvPath, matPath);

            fprintf("%-4d | %-19s | %6.2f km/h | %-7s | %-6s | %-6s\n", ...
                nextId, string(nowTime), speedKmh, statut, ledStr, buzStr);
            receivedCount = receivedCount + 1;
        end
    else
        pause(0.02);
    end
end
end

function port = detectArduinoPort()
avail = serialportlist("available");
if isempty(avail)
    error("RadarVitesse:NoSerialPort", ...
        "No available serial/COM port found.\n" + ...
        "Check that the Arduino Uno USB cable is plugged in and not used by another app.\n" + ...
        "On Windows, check Device Manager -> Ports (COM & LPT), then run: radar_logger(""COMx"")");
end

fprintf("Detected available serial ports: %s\n", strjoin(avail, ", "));

if ispc
    % On Windows, Arduino Uno is usually COM3+ (COM1 is often an internal motherboard port)
    nonCom1 = avail(~strcmpi(avail, "COM1"));
    if ~isempty(nonCom1)
        port = nonCom1(end);
    else
        port = avail(1);
    end
else
    % On Linux/macOS, prefer Arduino USB CDC / serial adapters
    idx = find(contains(avail, "ttyACM") | contains(avail, "ttyUSB") | ...
               contains(avail, "usbmodem") | contains(avail, "usbserial"), 1);
    if ~isempty(idx)
        port = avail(idx);
    else
        port = avail(1);
    end
end
end

function tbl = makeEmptyTable()
tbl = table('Size', [0, 7], ...
    'VariableTypes', {'uint32', 'datetime', 'double', 'double', 'string', 'string', 'string'}, ...
    'VariableNames', {'ID', 'Timestamp', 'Vitesse_kmh', 'Limite_kmh', 'Statut', 'LED', 'Buzzer'});
tbl.Timestamp.Format = "yyyy-MM-dd HH:mm:ss";
end

function saveDatabase(radar_db, csvPath, matPath)
writetable(radar_db, csvPath);
save(matPath, "radar_db");
end

function closePort(sp)
fprintf("\nClosing serial port cleanly...\n");
clear sp; %#ok<CLVAR>
fprintf("Database saved. Check `radar_db` in Workspace and `radar_database.csv` / `.mat` in left panel.\n");
end
