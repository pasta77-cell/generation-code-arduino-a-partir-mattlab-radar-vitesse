/*
 * Self-contained I2C 16x2 LCD (PCF8574 / HD44780 4-bit) driver for Arduino Uno.
 * Uses Arduino's built-in <Wire.h> library (no external libraries required).
 * Auto-detects standard I2C addresses 0x27 and 0x3F when i2cAddr == 0.
 */

#include "MW_I2C_LCD.h"

#if !( defined(MATLAB_MEX_FILE) || defined(RSIM_PARAMETER_LOADING) || defined(RSIM_WITH_SL_SOLVER) )

#include <Arduino.h>
#include <Wire.h>
#include <stdio.h>

/* Standard PCF8574 backpack pin mapping (YwRobot / LCM1602 / FC-113) */
static const uint8_t LCD_RS = 0x01;
static const uint8_t LCD_EN = 0x04;
static const uint8_t LCD_BL = 0x08;

static uint8_t g_lcdAddr  = 0x27;
static uint8_t g_lcdReady = 0;

static uint8_t lcdProbeAddress(uint8_t addr)
{
    Wire.beginTransmission(addr);
    return (Wire.endTransmission() == 0) ? 1U : 0U;
}

static void lcdWriteExpander(uint8_t data)
{
    Wire.beginTransmission(g_lcdAddr);
    Wire.write((uint8_t)(data | LCD_BL));
    Wire.endTransmission();
}

static void lcdPulseEnable(uint8_t data)
{
    lcdWriteExpander((uint8_t)(data | LCD_EN));
    delayMicroseconds(2);
    lcdWriteExpander((uint8_t)(data & (uint8_t)(~LCD_EN)));
    delayMicroseconds(50);
}

static void lcdWrite4Bits(uint8_t value)
{
    lcdWriteExpander(value);
    lcdPulseEnable(value);
}

static void lcdSendByte(uint8_t val, uint8_t mode)
{
    uint8_t hi = (uint8_t)((val & 0xF0U) | mode);
    uint8_t lo = (uint8_t)(((val << 4) & 0xF0U) | mode);
    lcdWrite4Bits(hi);
    lcdWrite4Bits(lo);
}

static void lcdCommand(uint8_t cmd)
{
    lcdSendByte(cmd, 0x00U);
}

static void lcdWriteChar(char c)
{
    lcdSendByte((uint8_t)c, LCD_RS);
}

static void lcdPrintRow(uint8_t row, const char *text)
{
    lcdCommand(row == 0U ? 0x80U : 0xC0U);
    uint8_t ended = 0U;
    for (uint8_t i = 0U; i < 16U; ++i) {
        char ch = ' ';
        if (!ended) {
            if (text[i] == '\0') {
                ended = 1U;
            } else {
                ch = text[i];
            }
        }
        lcdWriteChar(ch);
    }
}

extern "C" void MW_I2C_LCD_Init(uint8_T i2cAddr)
{
    Wire.begin();
    Wire.setClock(100000UL);

    g_lcdReady = 0U;
    if (i2cAddr != 0U) {
        if (lcdProbeAddress((uint8_t)i2cAddr)) {
            g_lcdAddr  = (uint8_t)i2cAddr;
            g_lcdReady = 1U;
        }
    } else {
        if (lcdProbeAddress(0x27U)) {
            g_lcdAddr  = 0x27U;
            g_lcdReady = 1U;
        } else if (lcdProbeAddress(0x3FU)) {
            g_lcdAddr  = 0x3FU;
            g_lcdReady = 1U;
        }
    }

    if (!g_lcdReady) {
        return;
    }

    /* HD44780 4-bit power-on initialization sequence */
    delay(50);
    lcdWriteExpander(0x00U);
    delay(10);

    lcdWrite4Bits(0x30U);
    delayMicroseconds(4500);
    lcdWrite4Bits(0x30U);
    delayMicroseconds(4500);
    lcdWrite4Bits(0x30U);
    delayMicroseconds(150);

    /* Switch to 4-bit interface */
    lcdWrite4Bits(0x20U);
    delayMicroseconds(150);

    /* 4-bit, 2 lines, 5x8 font */
    lcdCommand(0x28U);
    /* Display ON, cursor OFF, blink OFF */
    lcdCommand(0x0CU);
    /* Entry mode: increment cursor, no display shift */
    lcdCommand(0x06U);
    /* Clear display */
    lcdCommand(0x01U);
    delay(2);

    lcdPrintRow(0U, "RADAR VITESSE   ");
    lcdPrintRow(1U, "Lim: 3.0 km/h   ");
}

extern "C" void MW_I2C_LCD_ShowSpeed(real_T speedKmh, uint8_T isOverspeed)
{
    if (!g_lcdReady) {
        return;
    }

    double clamped = (double)speedKmh;
    if (clamped < 0.0) {
        clamped = 0.0;
    } else if (clamped > 999.99) {
        clamped = 999.99;
    }

    /* Use pure integer formatting (avr-gcc disables %f in snprintf by default) */
    uint32_t sx100     = (uint32_t)(clamped * 100.0 + 0.5);
    unsigned int whole = (unsigned int)(sx100 / 100UL);
    unsigned int frac  = (unsigned int)(sx100 % 100UL);

    char line1[17];
    snprintf(line1, sizeof(line1), "Vit:%3u.%02u km/h ", whole, frac);

    lcdPrintRow(0U, line1);
    if (isOverspeed != 0U) {
        lcdPrintRow(1U, "EXCES! >3.0 km/h");
    } else {
        lcdPrintRow(1U, "Statut: NORMAL  ");
    }
}

#endif /* simulation vs target */
