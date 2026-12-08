========================================================================
  RADAR VITESSE - STEP-BY-STEP GUIDE FOR WINDOWS PC (FROM USB STICK)
========================================================================

Files in this folder:
  - radar_vitesse_arduino.slx    : REAL model (2x HC-SR04 + I2C LCD + LEDs + Buzzer)
  - radar_vitesse_bench_test.slx : TEST model (works without sensors/LEDs)
  - radar_controller.m           : Speed radar logic (0.30 m, limit 3.0 km/h)
  - I2C_LCD_Display.m            : Simulink I2C 16x2 LCD System block
  - MW_I2C_LCD.h / .cpp          : Self-contained PCF8574 I2C LCD C++ driver
  - build_radar_arduino_model.m  : Rebuilds models if Windows has older MATLAB
  - radar_logger.m               : Reads Arduino USB Serial & saves database
  - test_radar_logic.m           : Offline unit tests in MATLAB
  - WIRING_GUIDE.txt             : Complete pinout & breadboard diagram

------------------------------------------------------------------------
STEP 1 - COPY FOLDER OFF THE USB STICK
------------------------------------------------------------------------
  1. Plug your USB stick into the Windows PC.
  2. Copy the ENTIRE `RadarVitesse_USB` folder onto the Desktop
     (for example: C:\Users\<YourName>\Desktop\RadarVitesse_USB).
  *** Do NOT build Simulink directly on the USB stick (it can be slow/fail). ***

------------------------------------------------------------------------
STEP 2 - WIRE THE ARDUINO UNO (FOR THE REAL MODEL)
------------------------------------------------------------------------
  Open `WIRING_GUIDE.txt` and connect:
    - HC-SR04 #1 (Entry)       : VCC->5V, GND->GND, TRIG->D2, ECHO->D3
    - HC-SR04 #2 (Exit, 30 cm) : VCC->5V, GND->GND, TRIG->D4, ECHO->D5
    - I2C 16x2 LCD             : VCC->5V, GND->GND, SDA->A4, SCL->A5
    - Green LED (+ 220 Ohm)    : (+) -> D8, (-) -> GND   (Normal <= 3.0 km/h)
    - Red LED   (+ 220 Ohm)    : (+) -> D9, (-) -> GND   (Overspeed > 3.0 km/h)
    - Active Buzzer (normal)   : (+) -> D10, (-) -> GND  (Overspeed > 3.0 km/h)
    - Leave D0 and D1 UNCONNECTED (used by USB Serial to MATLAB).

------------------------------------------------------------------------
STEP 3 - PLUG IN THE ARDUINO UNO & CHECK MATLAB SUPPORT PACKAGE
------------------------------------------------------------------------
  1. Plug the Arduino Uno USB cable into the Windows PC.
  2. Open MATLAB on the Windows PC.
  3. Navigate MATLAB's left panel (Current Folder) to the copied folder on
     your Desktop (or type: cd('C:\Users\<YourName>\Desktop\RadarVitesse_USB')).
  4. Check if the Arduino Simulink package is installed by typing:
       which arduinolib
     - If it prints a file path -> ALREADY INSTALLED! Go to Step 4.
     - If it says "not found" -> Click Home -> Add-Ons -> Get Hardware
       Support Packages -> install "Simulink Support Package for Arduino
       Hardware" (the SIMULINK one, NOT MATLAB Support Package).

------------------------------------------------------------------------
STEP 4 - OPEN THE MODEL (HANDLES OLDER MATLAB VERSIONS TOO!)
------------------------------------------------------------------------
  - For REAL sensors: double-click `radar_vitesse_arduino.slx` in the left panel.
  - For TEST without sensors: double-click `radar_vitesse_bench_test.slx`.

  *** IF MATLAB SAYS "saved in a newer version (R2026b)": ***
  No problem! Just run this in the MATLAB Command Window to rebuild the
  model natively for that Windows PC's MATLAB version:
       build_radar_arduino_model(false)    % creates radar_vitesse_arduino.slx
       build_radar_arduino_model(true)     % creates radar_vitesse_bench_test.slx

------------------------------------------------------------------------
STEP 5 - BUILD, DEPLOY & START (FLASH THE ARDUINO UNO)
------------------------------------------------------------------------
  (Make sure `radar_logger` is NOT running before flashing.)

  1. In the Simulink window top toolbar, click the HARDWARE tab.
     (If HARDWARE isn't visible: click APPS -> Run on Hardware Board.)
  2. Confirm Hardware Board says: Arduino Uno.
  3. Click DEPLOY -> "Build, Deploy & Start" (the icon with the green arrow).
     *** Do NOT click "Monitor & Tune" (it blocks the serial database). ***
  4. Wait ~1 minute until Diagnostic Viewer says:
       "Build process completed successfully" / "Deployed code to target successfully"

  (Troubleshooting COM port on Windows: if deploy asks for a COM port,
   open Windows Device Manager -> Ports (COM & LPT) to check "Arduino Uno (COMx)",
   then in Simulink go to HARDWARE -> Hardware Settings -> Hardware Implementation
   -> Target hardware resources -> Host-board connection -> set COM port to COMx.)

------------------------------------------------------------------------
STEP 6 - RUN THE DATABASE LOGGER IN MATLAB
------------------------------------------------------------------------
  1. Switch back to the main MATLAB Command Window (Alt+Tab or close Simulink).
  2. Type:
       radar_logger
     (It auto-detects your Windows COM port! If you have multiple COM ports
      and want to pick a specific one, e.g. COM4, run:  radar_logger("COM4") )
  3. Pass the toy car between HC-SR04 #1 and HC-SR04 #2 (30 cm apart):
       - Speed <= 3.0 km/h : GREEN LED ON (3 s), LCD shows NORMAL, logged as NORMAL
       - Speed >  3.0 km/h : RED LED + BUZZER ON (3 s), LCD shows EXCES, logged as EXCES
  4. Inspect the database anytime:
       - Live table in Workspace : double-click `radar_db`
       - Files in left panel     : `radar_database.csv` and `radar_database.mat`
  5. Press Ctrl+C in MATLAB Command Window to stop logging cleanly.
     (Always stop radar_logger with Ctrl+C before flashing the Arduino again!)
