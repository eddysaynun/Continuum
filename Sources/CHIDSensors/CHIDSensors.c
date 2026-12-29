#include "CHIDSensors.h"

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/ps/IOPowerSources.h>
#include <IOKit/ps/IOPSKeys.h>
#include <math.h>
#include <stdint.h>
#include <string.h>

typedef struct __IOHIDEventSystemClient *IOHIDEventSystemClientRef;
typedef struct __IOHIDServiceClient *IOHIDServiceClientRef;
typedef struct __IOHIDEvent *IOHIDEventRef;

extern IOHIDEventSystemClientRef IOHIDEventSystemClientCreate(CFAllocatorRef allocator);
extern int IOHIDEventSystemClientSetMatching(IOHIDEventSystemClientRef client, CFDictionaryRef matching);
extern CFArrayRef IOHIDEventSystemClientCopyServices(IOHIDEventSystemClientRef client);
extern IOHIDEventRef IOHIDServiceClientCopyEvent(IOHIDServiceClientRef service, int64_t type, int32_t options, int64_t timeout);
extern CFTypeRef IOHIDServiceClientCopyProperty(IOHIDServiceClientRef service, CFStringRef property);
extern double IOHIDEventGetFloatValue(IOHIDEventRef event, int32_t field);

enum {
    kTemperatureUsagePage = 0xff00,
    kTemperatureUsage = 5,
    kTemperatureEventType = 15,
    kTemperatureEventField = kTemperatureEventType << 16
};

static CFDictionaryRef temperature_matching(void) {
    int page = kTemperatureUsagePage;
    int usage = kTemperatureUsage;
    CFNumberRef pageNumber = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &page);
    CFNumberRef usageNumber = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &usage);
    const void *keys[] = { CFSTR("PrimaryUsagePage"), CFSTR("PrimaryUsage") };
    const void *values[] = { pageNumber, usageNumber };
    CFDictionaryRef result = CFDictionaryCreate(
        kCFAllocatorDefault,
        keys,
        values,
        2,
        &kCFTypeDictionaryKeyCallBacks,
        &kCFTypeDictionaryValueCallBacks
    );
    CFRelease(pageNumber);
    CFRelease(usageNumber);
    return result;
}

// The protection loop needs one scalar. Name lookup is required only by the
// diagnostic probe and by sensors whose fixed-point values need conversion.
static int read_temperatures(ContinuumTemperatureReading *readings, size_t capacity, double *hottest) {
    IOHIDEventSystemClientRef client = IOHIDEventSystemClientCreate(kCFAllocatorDefault);
    if (client == NULL) return -1;

    CFDictionaryRef matching = temperature_matching();
    IOHIDEventSystemClientSetMatching(client, matching);
    CFRelease(matching);

    CFArrayRef services = IOHIDEventSystemClientCopyServices(client);
    if (services == NULL) {
        CFRelease(client);
        return -1;
    }

    CFIndex serviceCount = CFArrayGetCount(services);
    size_t outputCount = 0;
    for (CFIndex index = 0; index < serviceCount && outputCount < capacity; index++) {
        IOHIDServiceClientRef service = (IOHIDServiceClientRef)CFArrayGetValueAtIndex(services, index);
        IOHIDEventRef event = IOHIDServiceClientCopyEvent(service, kTemperatureEventType, 0, 0);
        if (event == NULL) continue;

        double value = IOHIDEventGetFloatValue(event, kTemperatureEventField);
        CFRelease(event);
        if (!isfinite(value) || value <= 0) continue;

        char name[sizeof(readings[0].name)] = "Unknown sensor";
        if (readings != NULL || value > 130.0) {
            CFStringRef product = (CFStringRef)IOHIDServiceClientCopyProperty(service, CFSTR("Product"));
            if (product != NULL) {
                if (CFGetTypeID(product) == CFStringGetTypeID() &&
                    !CFStringGetCString(product, name, sizeof(name), kCFStringEncodingUTF8)) {
                    strcpy(name, "Unknown sensor");
                }
                CFRelease(product);
            }
        }

        if (strstr(name, "tdev") != NULL && value > 130.0) value /= 256.0;
        if (value > 130.0) continue;

        if (hottest != NULL && value > *hottest) *hottest = value;
        if (readings != NULL) {
            memcpy(readings[outputCount].name, name, sizeof(name));
            readings[outputCount].celsius = value;
        }
        outputCount++;
    }

    CFRelease(services);
    CFRelease(client);
    return (int)outputCount;
}

int continuum_read_temperatures(ContinuumTemperatureReading *readings, size_t capacity) {
    if (readings == NULL || capacity == 0) return 0;
    return read_temperatures(readings, capacity, NULL);
}

double continuum_hottest_temperature(void) {
    double hottest = 0;
    return read_temperatures(NULL, SIZE_MAX, &hottest) > 0 ? hottest : 0;
}

int continuum_read_power(ContinuumPowerReading *reading) {
    if (reading == NULL) return -1;

    CFTypeRef info = IOPSCopyPowerSourcesInfo();
    if (info == NULL) return -1;
    CFArrayRef sources = IOPSCopyPowerSourcesList(info);
    if (sources == NULL) {
        CFRelease(info);
        return -1;
    }

    int result = -1;
    CFIndex count = CFArrayGetCount(sources);
    for (CFIndex index = 0; index < count; index++) {
        CFTypeRef source = CFArrayGetValueAtIndex(sources, index);
        CFDictionaryRef description = IOPSGetPowerSourceDescription(info, source);
        if (description == NULL) continue;

        // Ignore external UPS units and accessories listed alongside the Mac battery.
        CFTypeRef type = CFDictionaryGetValue(description, CFSTR(kIOPSTypeKey));
        if (type == NULL || !CFEqual(type, CFSTR(kIOPSInternalBatteryType))) continue;
        CFNumberRef currentValue = CFDictionaryGetValue(description, CFSTR(kIOPSCurrentCapacityKey));
        CFNumberRef maxValue = CFDictionaryGetValue(description, CFSTR(kIOPSMaxCapacityKey));
        CFStringRef powerState = CFDictionaryGetValue(description, CFSTR(kIOPSPowerSourceStateKey));
        double current = 0;
        double maximum = 0;
        if (currentValue == NULL || maxValue == NULL || powerState == NULL ||
            CFGetTypeID(currentValue) != CFNumberGetTypeID() ||
            CFGetTypeID(maxValue) != CFNumberGetTypeID() ||
            (!CFEqual(powerState, CFSTR(kIOPSACPowerValue)) &&
             !CFEqual(powerState, CFSTR(kIOPSBatteryPowerValue))) ||
            !CFNumberGetValue(currentValue, kCFNumberDoubleType, &current) ||
            !CFNumberGetValue(maxValue, kCFNumberDoubleType, &maximum) ||
            !isfinite(current) || !isfinite(maximum) || maximum <= 0 || current < 0 || current > maximum) {
            continue;
        }

        reading->percent = current / maximum * 100.0;
        reading->on_ac_power = CFEqual(powerState, CFSTR(kIOPSACPowerValue));
        result = 0;
        break;
    }

    CFRelease(sources);
    CFRelease(info);
    return result;
}
