function test_radar_logic()
%TEST_RADAR_LOGIC Automated unit tests for radar_controller.m
% Verifies normal speed, overspeed, timeout, noise rejection, and sensorless MODE_TEST.

fprintf("Running Radar Vitesse unit tests...\n");

% -------------------------------------------------------------------------
% TEST 1: Normal speed (1.80 km/h <= 3.0 km/h -> Green LED ON, Red & Buzzer OFF)
% Distance = 0.30 m, TS = 0.05 s -> 12 ticks = 0.60 s -> 0.30/0.60*3.6 = 1.80 km/h
% -------------------------------------------------------------------------
clear radar_controller;
[v, g, r, b, envoi, pkt] = radar_controller(0.10, 1.00, false); %#ok<ASGLU> % S1 triggered at tick 1
assert(~envoi && g == 0 && r == 0 && b == 0, "Test 1a failed: premature output on S1");

for k = 1:11
    [~, g, r, b, envoi, ~] = radar_controller(1.00, 1.00, false);
    assert(~envoi && g == 0 && r == 0 && b == 0, "Test 1b failed: output while waiting for S2");
end

% Tick 13 -> dt = 13 - 1 = 12 ticks = 0.60 s -> 1.80 km/h
[v, g, r, b, envoi, pkt] = radar_controller(1.00, 0.10, false);
assert(abs(v - 1.80) < 1e-6, "Test 1c failed: expected 1.80 km/h, got %.4f", v);
assert(g == 1 && r == 0 && b == 0, "Test 1d failed: expected Green=1, Red=0, Buzzer=0");
assert(envoi == true, "Test 1e failed: expected envoi=true on detection tick");
assert(pkt(1) == uint8(170), "Test 1f failed: wrong header byte");
decoded = double(bitor(bitshift(uint16(pkt(2)), 8), uint16(pkt(3)))) / 100.0;
assert(abs(decoded - 1.80) < 1e-6 && pkt(4) == uint8(0), "Test 1g failed: packet decode mismatch");

% Next 59 ticks: Green stays ON, envoi must be false
for k = 1:59
    [~, g, r, b, envoi, ~] = radar_controller(1.00, 1.00, false);
    assert(g == 1 && r == 0 && b == 0 && ~envoi, "Test 1h failed: LED hold mismatch at step %d", k);
end
% Tick after 3.0 s: LED turns OFF and resets to state 0
[~, g, r, b, envoi, ~] = radar_controller(1.00, 1.00, false);
assert(g == 0 && r == 0 && b == 0 && ~envoi, "Test 1i failed: LED did not turn off after 3.0 s");
fprintf("  [PASS] Test 1: Normal speed (1.80 km/h -> Green LED ON 3s, packet OK)\n");

% -------------------------------------------------------------------------
% TEST 2: Overspeed (3.60 km/h > 3.0 km/h -> Red LED ON + Buzzer ON, Green OFF)
% Distance = 0.30 m, TS = 0.05 s -> 6 ticks = 0.30 s -> 0.30/0.30*3.6 = 3.60 km/h
% -------------------------------------------------------------------------
clear radar_controller;
radar_controller(0.12, 1.50, false); % S1 at tick 1
for k = 1:5
    radar_controller(1.50, 1.50, false);
end
[v, g, r, b, envoi, pkt] = radar_controller(1.50, 0.12, false);
assert(abs(v - 3.60) < 1e-6, "Test 2a failed: expected 3.60 km/h, got %.4f", v);
assert(g == 0 && r == 1 && b == 1, "Test 2b failed: expected Green=0, Red=1, Buzzer=1");
assert(envoi == true, "Test 2c failed: expected envoi=true");
decoded = double(bitor(bitshift(uint16(pkt(2)), 8), uint16(pkt(3)))) / 100.0;
assert(abs(decoded - 3.60) < 1e-6 && pkt(4) == uint8(1), "Test 2d failed: packet decode mismatch");
fprintf("  [PASS] Test 2: Overspeed (3.60 km/h -> Red LED + Buzzer ON 3s, packet OK)\n");

% -------------------------------------------------------------------------
% TEST 3: Timeout (> 5.0 s without S2) resets cleanly
% -------------------------------------------------------------------------
clear radar_controller;
radar_controller(0.10, 1.00, false); % S1 triggered
for k = 1:105  % 5.25 s with no S2
    [~, g, r, b, envoi, ~] = radar_controller(1.00, 1.00, false);
    assert(g == 0 && r == 0 && b == 0 && ~envoi, "Test 3a failed: unexpected trigger during timeout");
end
% Now a new valid car should measure cleanly
radar_controller(0.10, 1.00, false); % S1
for k = 1:5
    radar_controller(1.00, 1.00, false);
end
[v, ~, r, b, envoi, ~] = radar_controller(1.00, 0.10, false);
assert(envoi && r == 1 && b == 1 && abs(v - 3.60) < 1e-6, "Test 3b failed: did not recover after timeout");
fprintf("  [PASS] Test 3: Sensor-2 timeout (> 5 s) resets cleanly\n");

% -------------------------------------------------------------------------
% TEST 4: Invalid ultrasonic readings (0, 0.01, 0.25, Inf, NaN) ignored
% -------------------------------------------------------------------------
clear radar_controller;
badReadings = [0.0, 0.01, 0.02, 0.20, 0.50, Inf, NaN];
for val = badReadings
    [~, g, r, b, envoi, ~] = radar_controller(val, val, false);
    assert(g == 0 && r == 0 && b == 0 && ~envoi, "Test 4 failed on reading %g", val);
end
fprintf("  [PASS] Test 4: Invalid/out-of-range ultrasonic readings rejected\n");

% -------------------------------------------------------------------------
% TEST 5: Sensorless bench test (mode_test = true)
% -------------------------------------------------------------------------
clear radar_controller;
events = [];
for step = 1:160
    [v, g, r, b, envoi, pkt] = radar_controller(Inf, Inf, true);
    if envoi
        decoded = double(bitor(bitshift(uint16(pkt(2)), 8), uint16(pkt(3)))) / 100.0;
        events = [events; step, v, double(g), double(r), double(b), decoded, double(pkt(4))]; %#ok<AGROW>
    end
end
assert(size(events, 1) == 2, "Test 5a failed: expected 2 test events in 160 ticks, got %d", size(events, 1));
assert(abs(events(1, 2) - 1.50) < 1e-6 && events(1, 3) == 1 && events(1, 4) == 0 && events(1, 5) == 0 && events(1, 7) == 0, ...
    "Test 5b failed: first test event should be NORMAL 1.50 km/h");
assert(abs(events(2, 2) - 3.60) < 1e-6 && events(2, 3) == 0 && events(2, 4) == 1 && events(2, 5) == 1 && events(2, 7) == 1, ...
    "Test 5c failed: second test event should be EXCES 3.60 km/h");
fprintf("  [PASS] Test 5: Sensorless MODE_TEST alternates 1.50 km/h (NORMAL) & 3.60 km/h (EXCES)\n");

fprintf("\nALL 5 UNIT TESTS PASSED!\n");
end
