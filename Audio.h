#import <Foundation/Foundation.h>
#import <CoreAudio/CoreAudio.h>

// Resolve the display at runtime. Core Audio IDs may change after wake.
static CFStringRef const LG = CFSTR("LG ULTRAFINE");
static CFStringRef const MacSpeaker = CFSTR("BuiltInSpeakerDevice");
static const AudioObjectPropertySelector routes[] = {
    kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDefaultSystemOutputDevice
};

static AudioDeviceID displayOutput(void) {
    AudioObjectPropertyAddress devices = {kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal, 0};
    AudioObjectPropertyAddress name = {kAudioObjectPropertyName, kAudioObjectPropertyScopeGlobal, 0};
    AudioObjectPropertyAddress streams = {kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput, 0};
    UInt32 size = 0;
    if (AudioObjectGetPropertyDataSize(kAudioObjectSystemObject, &devices, 0, NULL, &size) || !size) return 0;
    NSMutableData *storage = [NSMutableData dataWithLength:size];
    AudioDeviceID *ids = storage.mutableBytes;
    if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &devices, 0, NULL, &size, ids)) return 0;
    AudioDeviceID found = 0;
    for (unsigned i = 0; i < size / sizeof(*ids); i++) {
        CFStringRef label = NULL;
        UInt32 bytes = sizeof(label);
        if (AudioObjectGetPropertyData(ids[i], &name, 0, NULL, &bytes, &label)) continue;
        if (![CFBridgingRelease(label) isEqual:(__bridge NSString *)LG]) continue;
        if (AudioObjectGetPropertyDataSize(ids[i], &streams, 0, NULL, &bytes) || !bytes) continue;
        if (found) return 0; // Ambiguous output, leave system routing alone.
        found = ids[i];
    }
    return found;
}

static AudioDeviceID device(CFStringRef uid, unsigned index) {
    if (uid == LG) return displayOutput();
    AudioObjectPropertyAddress address = {
        uid ? kAudioHardwarePropertyTranslateUIDToDevice : routes[index],
        kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain
    };
    AudioDeviceID id = 0;
    UInt32 size = sizeof(id);
    OSStatus status = AudioObjectGetPropertyData(kAudioObjectSystemObject, &address,
        uid ? sizeof(uid) : 0, uid ? &uid : NULL, &size, &id);
    return status == noErr ? id : 0;
}

static BOOL setRoute(unsigned index, AudioDeviceID target) {
    AudioObjectPropertyAddress address = {routes[index], kAudioObjectPropertyScopeGlobal, 0};
    return target && AudioObjectSetPropertyData(kAudioObjectSystemObject, &address,
        0, NULL, sizeof(target), &target) == noErr;
}
