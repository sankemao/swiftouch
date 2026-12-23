//
//  MultitouchBridge.m
//  Swiftouch
//
//  通过 dlopen + dlsym 动态访问私有 MultitouchSupport 框架，
//  不引入私有头文件，也不产生链接期未定义符号。
//  仅接收触控板设备；MagicMouse（family 112）被显式排除。
//

#import "MultitouchBridge.h"
#import <CoreFoundation/CoreFoundation.h>
#import <dlfcn.h>
#import <stdlib.h>

// 与 MultitouchSupport 的 ABI 保持一致（源自公开研究，非本工程原创）。
typedef struct { float x, y; } MTPoint;
typedef struct { MTPoint pos, vel; } MTReadout;
typedef struct {
    int frame;
    double timestamp;
    int identifier;
    uint32_t state;
    int fingerId, handId;
    MTReadout normalized;
    float size;
    int zero1;
    float angle, majorAxis, minorAxis;
    MTReadout mm;
    int zero2[2];
    float zDensity;
} MTFinger;
typedef CFTypeRef *MTDeviceRef;
typedef int (*MTContactCallbackFunction)(MTDeviceRef, MTFinger *, int, double, int);

static void *sfLibrary = NULL;
static CFMutableArrayRef (*sfDeviceCreateList)(void) = NULL;
static void (*sfRegisterCallback)(MTDeviceRef, MTContactCallbackFunction) = NULL;
static void (*sfUnregisterCallback)(MTDeviceRef, MTContactCallbackFunction) = NULL;
static void (*sfDeviceStart)(MTDeviceRef, int) = NULL;
static void (*sfDeviceStop)(MTDeviceRef) = NULL;
static void (*sfDeviceRelease)(MTDeviceRef) = NULL;
static bool (*sfDeviceIsRunning)(MTDeviceRef) = NULL;
static void (*sfGetFamilyID)(MTDeviceRef, int *) = NULL;

static SFTouchFrameCallback sfCallback = NULL;
static void *sfUserInfo = NULL;
static CFMutableArrayRef sfDevices = NULL;

static bool sfLoadSymbols(void) {
    if (sfDeviceCreateList != NULL) return true;

    const char *paths[] = {
        "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport",
        "/System/Library/PrivateFrameworks/MultitouchSupport.framework/Versions/A/MultitouchSupport"
    };
    for (size_t i = 0; i < sizeof(paths) / sizeof(paths[0]); i++) {
        sfLibrary = dlopen(paths[i], RTLD_NOW | RTLD_LOCAL);
        if (sfLibrary != NULL) break;
    }
    if (sfLibrary == NULL) return false;

    sfDeviceCreateList   = (CFMutableArrayRef (*)(void))dlsym(sfLibrary, "MTDeviceCreateList");
    sfRegisterCallback   = (void (*)(MTDeviceRef, MTContactCallbackFunction))dlsym(sfLibrary, "MTRegisterContactFrameCallback");
    sfUnregisterCallback = (void (*)(MTDeviceRef, MTContactCallbackFunction))dlsym(sfLibrary, "MTUnregisterContactFrameCallback");
    sfDeviceStart        = (void (*)(MTDeviceRef, int))dlsym(sfLibrary, "MTDeviceStart");
    sfDeviceStop         = (void (*)(MTDeviceRef))dlsym(sfLibrary, "MTDeviceStop");
    sfDeviceRelease      = (void (*)(MTDeviceRef))dlsym(sfLibrary, "MTDeviceRelease");
    sfDeviceIsRunning    = (bool (*)(MTDeviceRef))dlsym(sfLibrary, "MTDeviceIsRunning");
    sfGetFamilyID        = (void (*)(MTDeviceRef, int *))dlsym(sfLibrary, "MTDeviceGetFamilyID");

    return sfDeviceCreateList != NULL && sfRegisterCallback != NULL &&
           sfUnregisterCallback != NULL && sfDeviceStart != NULL &&
           sfDeviceStop != NULL && sfDeviceIsRunning != NULL &&
           sfGetFamilyID != NULL;
}

bool SFDeviceIsTrackpad(int32_t familyID) {
    static const int32_t trackpadFamilies[] = {
        98, 99, 100, 101, 102, 103, 104, 105, 113, 128, 129, 130
    };
    for (size_t i = 0; i < sizeof(trackpadFamilies) / sizeof(trackpadFamilies[0]); i++) {
        if (trackpadFamilies[i] == familyID) return true;
    }
    // 未知设备族按触控板处理，但明确排除 MagicMouse(112)。
    return familyID >= 98 && familyID != 112;
}

static int sfContactCallback(MTDeviceRef device, MTFinger *fingers,
                             int count, double timestamp, int frame) {
    (void)device;
    (void)frame;
    if (sfCallback == NULL || fingers == NULL || count <= 0) return 0;

    SFTouch *buffer = (SFTouch *)malloc(sizeof(SFTouch) * (size_t)count);
    if (buffer == NULL) return 0;

    int n = 0;
    for (int i = 0; i < count; i++) {
        int32_t phase = 0;
        switch (fingers[i].state) {
            case 3: phase = 1; break;  // MakeTouch
            case 4: phase = 2; break;  // Touching
            case 5: phase = 3; break;  // BreakTouch
            default: continue;         // hover / out of range
        }
        buffer[n].x = (double)fingers[i].normalized.pos.x;
        buffer[n].y = (double)fingers[i].normalized.pos.y;
        buffer[n].identifier = (int32_t)fingers[i].identifier;
        buffer[n].phase = phase;
        n++;
    }

    SFTouchFrame touchFrame;
    touchFrame.touches = buffer;
    touchFrame.count = (int32_t)n;
    touchFrame.timestamp = timestamp;
    if (n > 0) sfCallback(&touchFrame, sfUserInfo);

    free(buffer);
    return 0;
}

bool SFMultitouchAvailable(void) {
    if (!sfLoadSymbols()) return false;
    CFMutableArrayRef list = sfDeviceCreateList();
    bool ok = (list != NULL && CFArrayGetCount(list) > 0);
    if (list != NULL) CFRelease(list);
    return ok;
}

int32_t SFMultitouchDeviceCount(void) {
    if (!sfLoadSymbols()) return 0;
    CFMutableArrayRef list = sfDeviceCreateList();
    int32_t n = (list != NULL) ? (int32_t)CFArrayGetCount(list) : 0;
    if (list != NULL) CFRelease(list);
    return n;
}

void SFMultitouchStart(SFTouchFrameCallback callback, void *userInfo) {
    if (!sfLoadSymbols()) return;

    sfCallback = callback;
    sfUserInfo = userInfo;

    CFMutableArrayRef list = sfDeviceCreateList();
    if (list == NULL) return;
    sfDevices = CFArrayCreateMutableCopy(kCFAllocatorDefault, 0, list);
    CFRelease(list);

    CFIndex count = CFArrayGetCount(sfDevices);
    for (CFIndex i = 0; i < count; i++) {
        MTDeviceRef device = (MTDeviceRef)CFArrayGetValueAtIndex(sfDevices, i);
        int familyID = -1;
        sfGetFamilyID(device, &familyID);
        if (!SFDeviceIsTrackpad(familyID)) continue;

        if (sfDeviceIsRunning(device)) sfDeviceStop(device);
        sfRegisterCallback(device, sfContactCallback);
        sfDeviceStart(device, 0);
    }
}

void SFMultitouchStop(void) {
    if (sfDevices != NULL) {
        CFIndex count = CFArrayGetCount(sfDevices);
        for (CFIndex i = 0; i < count; i++) {
            MTDeviceRef device = (MTDeviceRef)CFArrayGetValueAtIndex(sfDevices, i);
            if (sfDeviceIsRunning(device)) {
                sfUnregisterCallback(device, sfContactCallback);
                sfDeviceStop(device);
            }
        }
        CFRelease(sfDevices);
        sfDevices = NULL;
    }
    sfCallback = NULL;
    sfUserInfo = NULL;
}

void SFMultitouchRefresh(void) {
    SFTouchFrameCallback callback = sfCallback;
    void *userInfo = sfUserInfo;
    SFMultitouchStop();
    SFMultitouchStart(callback, userInfo);
}
