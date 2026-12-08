/*
 * Self-contained I2C 16x2 LCD (PCF8574 / HD44780) driver header for
 * Simulink Support Package for Arduino Hardware (Arduino Uno R3).
 *
 * Wiring on Arduino Uno R3:
 *   VCC -> 5V
 *   GND -> GND
 *   SDA -> A4 (or SDA pin)
 *   SCL -> A5 (or SCL pin)
 */

#ifndef _MW_I2C_LCD_H_
#define _MW_I2C_LCD_H_

#include "rtwtypes.h"

#if ( defined(MATLAB_MEX_FILE) || defined(RSIM_PARAMETER_LOADING) || defined(RSIM_WITH_SL_SOLVER) )

#define MW_I2C_LCD_Init(addr)             ((void)0)
#define MW_I2C_LCD_ShowSpeed(v, exces)    ((void)0)

#else

#ifdef __cplusplus
extern "C" {
#endif

void MW_I2C_LCD_Init(uint8_T i2cAddr);
void MW_I2C_LCD_ShowSpeed(real_T speedKmh, uint8_T isOverspeed);

#ifdef __cplusplus
}
#endif

#endif /* simulation vs target */
#endif /* _MW_I2C_LCD_H_ */
