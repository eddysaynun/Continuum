#ifndef CONTINUUM_HID_SENSORS_H
#define CONTINUUM_HID_SENSORS_H

#include <stddef.h>

typedef struct {
    char name[64];
    double celsius;
} ContinuumTemperatureReading;

typedef struct {
    double percent;
    int on_ac_power;
} ContinuumPowerReading;

int continuum_read_temperatures(ContinuumTemperatureReading *readings, size_t capacity);
double continuum_hottest_temperature(void);
int continuum_read_power(ContinuumPowerReading *reading);

#endif
