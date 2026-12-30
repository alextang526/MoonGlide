// DDC/CI packet handling adapted from MonitorControl/Support/Arm64DDC.swift (MIT).
#import "Display.h"
#import <IOKit/IOKitLib.h>
#import <unistd.h>

extern CFTypeRef IOAVServiceCreateWithService(CFAllocatorRef, io_service_t) __attribute__((weak_import));
extern IOReturn IOAVServiceReadI2C(CFTypeRef, uint32_t, uint32_t, void *, uint32_t) __attribute__((weak_import));
extern IOReturn IOAVServiceWriteI2C(CFTypeRef, uint32_t, uint32_t, void *, uint32_t) __attribute__((weak_import));

static uint8_t checksum(uint8_t seed, const uint8_t *bytes, int length) {
    for (int i = 0; i < length; i++) seed ^= bytes[i];
    return seed;
}

static BOOL sendPacket(CFTypeRef service, uint8_t *packet, int length) {
    packet[length-1] = checksum(length == 4 ? 0x6e : 0x6e ^ 0x51, packet, length-1);
    BOOL success = NO;
    for (int i = 0; i < 2; i++) {
        usleep(10000);
        success |= IOAVServiceWriteI2C(service, 0x37, 0x51, packet, length) == 0;
    }
    return success;
}

static BOOL readLevel(CFTypeRef service, uint8_t feature, int *value, int *maximum) {
    uint8_t query[] = {0x82, 1, feature, 0};
    for (int i = 0; i < 3; i++) {
        if (!sendPacket(service, query, sizeof(query))) continue;
        usleep(50000);
        uint8_t reply[11] = {0};
        if (IOAVServiceReadI2C(service, 0x37, 0, reply, sizeof(reply))) continue;
        // This LG reports a zero length but computes the checksum with 0x88.
        if (!reply[1]) reply[1] = 0x88;
        if (reply[0] != 0x6e || reply[1] != 0x88 || reply[2] != 2 || reply[3] ||
            reply[4] != feature || checksum(0x50, reply, 11)) continue;
        int top = reply[6] * 256 + reply[7], level = reply[8] * 256 + reply[9];
        if (!top || level > top) continue;
        *maximum = top;
        *value = level;
        return YES;
    }
    return NO;
}

// On this M4, the proxy parent and the framebuffer parent share a port name
// (e.g. dispext0). Never rely on device enumeration order for writes.
static NSString *port(io_service_t service) {
    io_registry_entry_t parent;
    if (IORegistryEntryGetParentEntry(service, kIOServicePlane, &parent)) return nil;
    io_name_t name = {0};
    IORegistryEntryGetName(parent, name);
    IOObjectRelease(parent);
    return [@(name) componentsSeparatedByString:@":"].firstObject;
}

@implementation MPDisplay
+ (NSArray<MPDisplay *> *)connectedDisplays {
    if (!IOAVServiceCreateWithService || !IOAVServiceReadI2C || !IOAVServiceWriteI2C) return @[];
    NSMutableDictionary *names = [NSMutableDictionary dictionary];
    io_iterator_t iterator;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOMobileFramebufferShim"), &iterator)) return @[];
    io_service_t entry;
    while ((entry = IOIteratorNext(iterator))) {
        NSDictionary *attrs = CFBridgingRelease(IORegistryEntryCreateCFProperty(entry, CFSTR("DisplayAttributes"), NULL, 0));
        NSString *name = attrs[@"ProductAttributes"][@"ProductName"];
        NSString *key = port(entry);
        if (name.length && key.length) names[key] = name;
        IOObjectRelease(entry);
    }
    IOObjectRelease(iterator);
    NSMutableArray *found = [NSMutableArray array];
    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &iterator)) return @[];
    while ((entry = IOIteratorNext(iterator))) {
        NSString *location = CFBridgingRelease(IORegistryEntryCreateCFProperty(entry, CFSTR("Location"), NULL, 0));
        NSString *name = names[port(entry) ?: @""];
        if ([location isEqual:@"External"] && name) {
            MPDisplay *display = [MPDisplay new];
            display.name = name;
            display.service = CFBridgingRelease(IOAVServiceCreateWithService(NULL, entry));
            if (display.service) [found addObject:display];
        }
        IOObjectRelease(entry);
    }
    IOObjectRelease(iterator);
    return found;
}

- (void)readLevels {
    readLevel((__bridge CFTypeRef)_service, 0x10, &_brightness, &_maxBrightness);
    if ([_name isEqual:@"LG ULTRAFINE"])
        readLevel((__bridge CFTypeRef)_service, 0x62, &_volume, &_maxVolume);
}

- (BOOL)writeVolume:(BOOL)volume value:(int)value {
    uint8_t packet[] = {0x84, 3, volume ? 0x62 : 0x10, value >> 8, value & 255, 0};
    return sendPacket((__bridge CFTypeRef)_service, packet, sizeof(packet));
}
@end
