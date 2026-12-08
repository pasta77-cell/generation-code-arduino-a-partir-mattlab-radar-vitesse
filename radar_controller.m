function [vmes, vert, rouge, buzzer, envoi, packet] = radar_controller(d1, d2, mode_test)
%RADAR_CONTROLLER Speed radar state machine for Arduino Uno (2x HC-SR04).
%#codegen
%
% Inputs:
%   d1        : Distance from HC-SR04 #1 (entry sensor) in meters (double)
%   d2        : Distance from HC-SR04 #2 (exit sensor, 0.30 m apart) in meters (double)
%   mode_test : boolean/uint8 - false = real ultrasonic sensors,
%                               true  = sensorless bench test (alternates 1.50 & 3.60 km/h)
%
% Outputs:
%   vmes   : Last measured speed in km/h (double)
%   vert   : Green LED command (uint8: 1 = ON when normal <= 3.0 km/h, 0 = OFF)
%   rouge  : Red LED command   (uint8: 1 = ON when overspeed > 3.0 km/h, 0 = OFF)
%   buzzer : Active buzzer cmd (uint8: 1 = ON when overspeed > 3.0 km/h, 0 = OFF)
%   envoi  : Serial trigger    (boolean: true for 1 step when a car is measured)
%   packet : 1x4 uint8 frame   [170, hi_byte, lo_byte, exces]
%            where speed_x100 = uint16(hi_byte)*256 + uint16(lo_byte) -> km/h = speed_x100 / 100

% ---------- Parameters ----------
TS        = 0.05;   % Fixed sample time (s) = 20 Hz
D         = 0.30;   % Distance between the 2 HC-SR04 sensors (m) = 30 cm
LIMITE    = 3.0;    % Speed limit (km/h)
SEUIL     = 0.20;   % Object detected if distance < 0.20 m (20 cm)
D_MIN     = 0.02;   % Readings <= 0.02 m (2 cm) are invalid/noise
T_LED     = 3.0;    % LED and buzzer hold duration (s)
T_TIMEOUT = 5.0;    % Abort waiting for sensor 2 after 5 s

% ---------- Persistent State ----------
persistent etat n n1 vit reste_led exces n_test test_toggle
if isempty(etat)
    etat        = uint8(0);
    n           = uint32(0);
    n1          = uint32(0);
    vit         = 0.0;
    reste_led   = uint32(0);
    exces       = false;
    n_test      = uint32(40);   % First test event after 2.0 s, then every 4.0 s
    test_toggle = false;
end

n = n + uint32(1);
envoi = false;

if logical(mode_test)
    % ---------- Sensorless Bench-Test Mode ----------
    % Alternates a normal pass (1.50 km/h) and an overspeed pass (3.60 km/h) every 4.0 s
    n_test = n_test + uint32(1);
    if n_test >= uint32(80)     % 80 * 0.05 s = 4.0 s
        n_test = uint32(0);
        if ~test_toggle
            vit   = 1.50;       % Normal speed (<= 3.0 km/h -> Green LED)
            exces = false;
        else
            vit   = 3.60;       % Overspeed (> 3.0 km/h -> Red LED + Buzzer + D13)
            exces = true;
        end
        test_toggle = ~test_toggle;
        reste_led   = uint32(round(T_LED / TS));
        envoi       = true;
    end
else
    % ---------- Normal Ultrasonic Radar Mode ----------
    s1 = (d1 > D_MIN) && (d1 < SEUIL);
    s2 = (d2 > D_MIN) && (d2 < SEUIL);

    switch etat
        case uint8(0)
            % Wait for car to pass entry sensor (HC-SR04 #1)
            if s1
                n1   = n;
                etat = uint8(1);
            end

        case uint8(1)
            % Wait for car to pass exit sensor (HC-SR04 #2)
            if s2
                dt        = double(n - n1);
                vit       = (D / (max(dt, 1.0) * TS)) * 3.6;
                exces     = vit > LIMITE;
                reste_led = uint32(round(T_LED / TS));
                envoi     = true;
                etat      = uint8(2);
            elseif double(n - n1) * TS > T_TIMEOUT
                % Car never reached sensor 2 -> reset
                etat = uint8(0);
            end

        case uint8(2)
            % Hold result until LED timer expires AND both sensors are clear
            if (reste_led == uint32(0)) && ~s1 && ~s2
                etat = uint8(0);
            end

        otherwise
            etat = uint8(0);
    end
end

% ---------- LED & Buzzer Timer ----------
led_on = reste_led > uint32(0);
if led_on
    reste_led = reste_led - uint32(1);
end

% ---------- Outputs ----------
vmes   = vit;
vert   = uint8(led_on && ~exces);   % Normal speed -> Green LED ON
rouge  = uint8(led_on && exces);    % Overspeed    -> Red LED ON
buzzer = uint8(led_on && exces);    % Overspeed    -> Buzzer ON

% ---------- 4-byte Serial Packet [0xAA, hi, lo, exces] ----------
speed_clamped = min(655.35, max(0.0, vit));
speed_x100    = uint16(round(speed_clamped * 100.0));
hi_byte       = uint8(bitshift(speed_x100, -8));
lo_byte       = uint8(bitand(speed_x100, uint16(255)));
packet        = uint8([170, hi_byte, lo_byte, uint8(exces)]);
end
