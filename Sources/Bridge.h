// Declarations for Apple's private MultitouchSupport framework and the Dock's
// notification entry point. These are not public API; layouts match the
// definitions used by long-standing open-source tools (MiddleClick, etc).
#pragma once
#include <CoreFoundation/CoreFoundation.h>
#include <stdbool.h>
#include <stdint.h>

typedef struct { float x, y; } MTPoint;
typedef struct { MTPoint position; MTPoint velocity; } MTVector;

// One contact on the multitouch surface (96 bytes).
typedef struct {
    int frame;
    double timestamp;
    int identifier;      // stable for the life of a contact
    int state;           // 4 = make touch, 5 = touching, 6+ = lifting
    int fingerId;
    int handId;
    MTVector normalized; // position in 0...1 across the surface
    float size;
    int zero1;
    float angle;
    float majorAxis;
    float minorAxis;
    MTVector mm;
    int zero2[2];
    float unknown2;
} MTTouch;

typedef void *MTDeviceRef;
typedef int (*MTContactCallbackFunction)(MTDeviceRef device, const MTTouch *touches,
                                         int numTouches, double timestamp, int frame);

CFMutableArrayRef MTDeviceCreateList(void);
void MTRegisterContactFrameCallback(MTDeviceRef device, MTContactCallbackFunction callback);
void MTUnregisterContactFrameCallback(MTDeviceRef device, MTContactCallbackFunction callback);
void MTDeviceStart(MTDeviceRef device, int mode);
void MTDeviceStop(MTDeviceRef device);
bool MTDeviceIsBuiltIn(MTDeviceRef device);
int MTDeviceGetFamilyID(MTDeviceRef device, int *familyID);
int MTDeviceGetSensorSurfaceDimensions(MTDeviceRef device, int *width, int *height);
int MTDeviceGetDeviceID(MTDeviceRef device, uint64_t *deviceID);
bool MTDeviceIsRunning(MTDeviceRef device);

// From HIServices: asks the Dock to run Mission Control / App Exposé.
void CoreDockSendNotification(CFStringRef notification, int unknown);


// ---------------------------------------------------------------------------
// Dock swipes: the events a trackpad sends while three fingers move, which make
// the Dock slide between spaces and open Mission Control under the fingers.
// From macOS 27 the Dock reads them from an IOHIDEvent attached to a CGEvent of
// type 30. Constants come from Apple's IOHIDEventTypes.h (as shipped in Mac
// Mouse Fix's Shared/IOKit/External), and the field layout was checked
// against IOKit's own description of an event on macOS 27.
#include <CoreGraphics/CoreGraphics.h>
#include <dlfcn.h>
#include <stdint.h>

typedef struct __IOHIDEvent *IOHIDEventRef;
IOHIDEventRef IOHIDEventCreate(CFAllocatorRef allocator, uint32_t type, uint64_t timestamp, uint32_t options);
void IOHIDEventSetIntegerValue(IOHIDEventRef event, uint32_t field, long value);
void IOHIDEventSetDoubleValue(IOHIDEventRef event, uint32_t field, double value);
void IOHIDEventAppendEvent(IOHIDEventRef parent, IOHIDEventRef child, uint32_t options);

enum {
    MUDockSwipeMotionHorizontal = 1,   // kIOHIDGestureMotionHorizontalX
    MUDockSwipeMotionVertical = 2,     // kIOHIDGestureMotionVerticalY
    MUPhaseBegan = 1, MUPhaseChanged = 2, MUPhaseEnded = 4, MUPhaseCancelled = 8,
};

/// Posts one dock-swipe event. progress is the total offset since Began.
/// Returns false if the private entry points are missing.
static inline bool MUPostDockSwipe(uint32_t motion, uint32_t phase, double progress,
                                   bool withVelocity, double velocity) {
    typedef void (*SetHIDFn)(CGEventRef, IOHIDEventRef);
    static SetHIDFn setHID = NULL;
    static bool resolved = false;
    if (!resolved) {
        resolved = true;
        setHID = (SetHIDFn)dlsym(RTLD_DEFAULT, "SLEventSetIOHIDEvent");
        if (!setHID) setHID = (SetHIDFn)dlsym(RTLD_DEFAULT, "CGEventSetIOHIDEvent");
    }
    if (!setHID) return false;

    const uint32_t dockSwipe = 23, velocityType = 9, phaseShift = 24;
    IOHIDEventRef hid = IOHIDEventCreate(kCFAllocatorDefault, dockSwipe, 0, phase << phaseShift);
    if (!hid) return false;
    IOHIDEventSetIntegerValue(hid, (dockSwipe << 16) | 1, motion);      // Motion
    IOHIDEventSetIntegerValue(hid, (dockSwipe << 16) | 5, 3);           // Flavor: DockPrimary
    IOHIDEventSetDoubleValue(hid, (dockSwipe << 16) | 2, progress);     // Progress
    if (withVelocity) {
        IOHIDEventRef v = IOHIDEventCreate(kCFAllocatorDefault, velocityType, 0, 0);
        if (v) {
            IOHIDEventSetDoubleValue(v, (velocityType << 16) | 0, velocity);
            IOHIDEventSetDoubleValue(v, (velocityType << 16) | 1, velocity);
            IOHIDEventAppendEvent(hid, v, 0);
            CFRelease(v);
        }
    }

    CGEventRef event = CGEventCreate(NULL);
    if (!event) { CFRelease(hid); return false; }
    CGEventSetType(event, (CGEventType)30);
    setHID(event, hid);
    CGEventPost(kCGSessionEventTap, event);
    CFRelease(event);
    CFRelease(hid);
    return true;
}
