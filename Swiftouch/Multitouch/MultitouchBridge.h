#ifndef MULTITOUCH_BRIDGE_H
#define MULTITOUCH_BRIDGE_H

#include <stdint.h>
#include <stdbool.h>

/// phase: 1 = began, 2 = moved, 3 = ended
typedef struct {
    double x;
    double y;
    int32_t identifier;
    int32_t phase;
} SFTouch;

typedef struct {
    const SFTouch *touches;
    int32_t count;
    double timestamp;
} SFTouchFrame;

typedef void (*SFTouchFrameCallback)(const SFTouchFrame *frame, void *userInfo);

/// 私有框架能否加载且存在触控板设备。
bool SFMultitouchAvailable(void);
/// 当前系统上报的设备总数（含非触控板设备）。
int32_t SFMultitouchDeviceCount(void);
/// 是否应作为触控板处理。明确排除 MagicMouse（family 112）。
bool SFDeviceIsTrackpad(int32_t familyID);
/// 注册所有触控板设备的触点回调。
void SFMultitouchStart(SFTouchFrameCallback callback, void *userInfo);
/// 注销全部回调并停止设备。
void SFMultitouchStop(void);
/// 设备热插拔后重建列表。
void SFMultitouchRefresh(void);

#endif
