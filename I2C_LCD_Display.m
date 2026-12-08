classdef I2C_LCD_Display < matlab.System & coder.ExternalDependency
    %I2C_LCD_DISPLAY Simulink Arduino System block for a 16x2 I2C LCD (PCF8574).
    %
    % Wiring on Arduino Uno R3:
    %   VCC -> 5V
    %   GND -> GND
    %   SDA -> A4 (or SDA pin)
    %   SCL -> A5 (or SCL pin)
    %
    % Set I2CAddress = 0 to auto-detect 0x27 or 0x3F at startup.

    %#codegen

    properties (Nontunable)
        %I2CAddress 7-bit I2C address (0 = auto-detect 0x27 / 0x3F)
        I2CAddress (1, 1) uint8 = 0
    end

    methods
        function obj = I2C_LCD_Display(varargin)
            setProperties(obj, nargin, varargin{:});
        end
    end

    methods (Access = protected)
        function setupImpl(obj)
            if ~coder.target('MATLAB')
                coder.cinclude('MW_I2C_LCD.h');
                coder.ceval('MW_I2C_LCD_Init', uint8(obj.I2CAddress));
            end
        end

        function stepImpl(~, speedKmh, isOverspeed, trigger)
            if ~coder.target('MATLAB')
                coder.cinclude('MW_I2C_LCD.h');
                if logical(trigger)
                    coder.ceval('MW_I2C_LCD_ShowSpeed', double(speedKmh), uint8(isOverspeed));
                end
            end
        end

        function num = getNumInputsImpl(~)
            num = 3;
        end

        function num = getNumOutputsImpl(~)
            num = 0;
        end

        function varargout = getInputNamesImpl(~)
            varargout = {'vmes', 'exces', 'trigger'};
        end

        function flag = isInputSizeMutableImpl(~, ~)
            flag = false;
        end

        function icon = getIconImpl(~)
            icon = {'I2C LCD 16x2', 'SDA:A4 SCL:A5'};
        end
    end

    methods (Static, Access = protected)
        function simMode = getSimulateUsingImpl(~)
            simMode = 'Interpreted execution';
        end

        function isVisible = showSimulateUsingImpl
            isVisible = false;
        end

        function header = getHeaderImpl()
            header = matlab.system.display.Header(mfilename('class'), ...
                'ShowSourceLink', false, ...
                'Title', 'I2C 16x2 LCD Display', ...
                'Text', 'Displays measured speed (km/h) and status on a 16x2 PCF8574 I2C LCD (SDA=A4, SCL=A5).');
        end
    end

    methods (Static)
        function name = getDescriptiveName(~)
            name = 'I2C 16x2 LCD Display (PCF8574)';
        end

        function tf = isSupportedContext(context)
            tf = context.isCodeGenTarget('rtw') || context.isCodeGenTarget('sfun');
        end

        function updateBuildInfo(buildInfo, context)
            if context.isCodeGenTarget('rtw') || context.isCodeGenTarget('sfun')
                % Register Arduino I2C / Wire library via official Simulink hook
                codertarget.arduinobase.internal.arduinoI2CWrite.updateBuildInfo(buildInfo, context);

                srcDir = fileparts(mfilename('fullpath'));
                addIncludePaths(buildInfo, srcDir);
                addIncludeFiles(buildInfo, 'MW_I2C_LCD.h', srcDir);

                if context.isCodeGenTarget('rtw')
                    addSourcePaths(buildInfo, srcDir);
                    addSourceFiles(buildInfo, 'MW_I2C_LCD.cpp', srcDir, 'BlockModules');
                end
            end
        end
    end
end
