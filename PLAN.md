# Swiftouch 项目计划（修订版）

> 修订日期：2026-12-07
> 目标目录：`/Users/jinyuyang/workspace/swiftouch`
> 相对上一版计划的变更：**移除触摸板画字母（字符识别）**、**移除 MagicMouse 全部功能**；
> 2026-12-07 补充：**恢复鼠标手势**（按住中键/右键拖动画轨迹）。
> 2026-12-23 变更：鼠标手势改为浏览器式方向段识别（8 单方向 + 最多 3 段组合，含上下垂直折返，共 24 个可绑定手势），默认右键、移动超过 12px 触发并屏蔽系统右键抬起事件；菜单栏左键开设置、右键出菜单。

---

## 1. 范围调整

### 1.1 本次明确不做

| 原 Jitouch 能力 | 处理 | 原因 |
|---|---|---|
| 触控板画字母识别（`trackpadRecognizerOne/Two` 触发入口） | **删除** | 用户不需要 |
| MagicMouse 设备族 112、`magicMouseCallback`、三指模拟点击 | **全部删除** | 用户不需要 |
| 妙控鼠标设置标签页、1196 行硬编码动画预览 | **全部删除** | 用户不需要 |
| `CGPostKeyboardEvent`、私有 `CoreDockSendNotification` | **不移植** | 已废弃/私有风险 |

### 1.2 本次保留 / 新增

- 内建触控板与妙控触控板（设备族 98–105、113、128–130）的多指手势
- 三/四/五指定向滑动、三/四/五指点按、双指捏合
- **鼠标手势**：默认按住右键并移动超过 12px 进入识别；折线拟合 + 180° 折返点检测后切成 1~3 个方向段，单段量化为 8 方向（含四个斜向），出现拐点的多段手势排除斜方向、只按水平/垂直 4 方向识别；支持下右/下左/上右/上左与上右下等组合，以及「下上/上下」「下上下/上下上」上下垂直折返，共 24 个可绑定手势；触发后屏蔽系统右键抬起，未达触发距离时补发普通右键单击
- 用户手势轨迹的实时屏幕绘制：触控板多指轨迹 + 鼠标笔迹，静止约 0.3 秒显示候选提示
- 左右两栏设置面板、按应用映射、快捷键/应用/URL/命令动作
- 关闭设置窗口后台常驻、菜单栏入口（左键单击直接打开设置，右键弹出菜单）
- 启动后权限检测与系统设置引导
- Developer ID 签名 + 公证 + DMG（拖入 Applications）

---

## 2. 目标架构

单进程 AppKit 入口（`Core/main.swift` 显式持有 delegate，避免无 nib 工程下 `@main` 不绑定 delegate）+ SwiftUI 设置界面（`LSUIElement = 1`），菜单栏常驻。关闭设置窗口只释放窗口对象，不退出进程。

```
Swiftouch.app
├── AppDelegate         生命周期 / 单实例 / 设置窗口管理
├── NSStatusItem        左键打开设置、右键菜单（启用开关、打开设置、状态、退出）
├── SettingsView        NavigationSplitView（左栏：通用/触控板/鼠标/应用；右栏：详情）
├── AppSettings         Codable JSON 配置，热更新到引擎
├── GestureEngine       总控：输入 → 识别 → 查找动作 → 执行
│   ├── MultitouchManager / MultitouchBridge (ObjC + dlopen)
│   ├── GestureRecognizer（多指状态机）
│   ├── MouseStrokeRecognizer（鼠标方向段折线简化识别）
│   ├── EventTapController（抑制误点击 + 中键/右键拖动接管）
│   ├── ActionExecutor
│   └── GestureOverlayWindow（SwiftUI Canvas 轨迹浮层）
└── PermissionManager   AXIsProcessTrusted + Input Monitoring 探测与引导
```

与原版差异：不再需要 prefpane、LaunchAgent、CFPreferences 跨进程同步、XIB、手势动画硬编码数据。

---

## 3. 里程碑（修订后）

### M0 工程骨架 ✅ 本轮完成
- 目录、Xcode 工程、Info.plist、entitlements、桥接头
- 校验：`plutil -lint`

### M1 输入层 ✅ 本轮完成
- ObjC 通过 `dlopen + dlsym` 动态加载 MultitouchSupport，不依赖私有头文件
- 仅注册触控板设备族；**显式排除 MagicMouse 族 112**
- Swift 侧把 C 触点帧转换为主线程 `TouchFrame`
- 设备热插拔：定时重建设备列表（失败重试 3 次）

### M2 识别器 ✅ 本轮完成
- 按 identifier 跟踪手指，会话从首指按下到末指抬起
- 并发数 3/4/5：短时小位移 → 点按；质心位移超阈值 → 定向滑动
- 并发数 2：平均指间距变化 → 捏合放大/缩小，每个会话只触发一次
- 阈值可配置（灵敏度）
- 附带纯 Swift 测试脚本，合成帧验证识别结果

### M3 配置与 UI ✅ 本轮完成
- 左右两栏 `NavigationSplitView`
- 通用页：权限状态、轨迹开关/颜色/线宽、灵敏度、动作投递目标（当前焦点 / 手势起点正下方）、开机启动
- 触控板页 / 鼠标手势页：分别配置手势 → 动作映射；鼠标页可切换中键/右键、启用开关
- 应用页同时列出触控板与鼠标手势，优先级高于全局映射
- 应用页：从 `/Applications`、`~/Applications` 枚举，或 NSOpenPanel 选择
- 快捷键录制器：首响应者捕获 `keyDown`，记录 keyCode + modifiers
- 配置写入 `~/Library/Application Support/Swiftouch/settings.json`

### M4 绘制与权限 ✅ 本轮完成
- 覆盖所有显示器的透明无边框 `NSWindow`（忽略鼠标事件、跨 Spaces）
- SwiftUI `Canvas` 绘制多指轨迹与鼠标笔迹，静止后显示候选提示，手势结束后淡出
- 权限检测：Accessibility + Input Monitoring；启动后主动请求授权、深链跳转系统设置；授权后自动重试建立 CGEventTap，并在设置页显示真实监听状态
- 鼠标识别器：移植 Jitouch 的角度模板与高斯评分（含 D/P/N/Y/O/G/T/F/L 等形状约束），
  拖动超过 3 个有效位移点才进入手势状态，单击仍按原按键行为补发

### M5 打包与验证 ✅ 本轮完成（脚本）
- `scripts/build.sh`：archive + export
- `scripts/notarize.sh`：notarytool 提交与装订
- `scripts/make-dmg.sh`：DMG 含 Applications 快捷方式
- `exportOptions.plist`、`README.md`

### M6 真机验收 🔶 部分完成
- ✅ Xcode 27.2 编译通过（Debug / Release）、App 实际启动常驻无崩溃、DMG 生成并校验
- ✅ 性能优化：浮层改为按需显示（空闲不挂最高层级全屏窗口）、event tap 探测显式 invalidate 避免累积泄漏、移除事件回调中的逐事件磁盘日志、去掉 `mouseMoved` 全局监听、笔迹刷新节流（60 Hz）、轨迹长度上限。修复后高频鼠标移动期间 CPU 从 2052 ms 降到 15 ms/2s，长时间运行无累积
- ⏳ 当前机器无 codesigning 证书：正式 Developer ID 签名、公证、`spctl -a -vv` 需在有证书的机器上执行
- ⏳ 手势识别准确率与权限流程需在真机上实手势验证

---

## 4. 关键约束与风险

1. **私有框架**：MultitouchSupport 无公开 API，无法上架 App Store；macOS 大版本升级后需回归验证。采用 `dlopen + dlsym` 是为了避免依赖私有头文件与链接期符号，失败时优雅降级（设置页显示“触控不可用”）。
2. **权限**：Accessibility 用于 AX 与事件注入；Input Monitoring 用于 CGEventTap。权限在 App 启动后检测、主动请求并引导跳转系统设置，而不是安装时。未获得 Input Monitoring 时事件监听不会创建，右键/中键拖动手势不会生效；授权后点击“重试”即可，无需重启。
3. **许可证（重要）**：原项目 GPL-3.0。触控板部分为独立实现，但**鼠标手势识别器移植了 Jitouch 的角度模板数据、评分函数与形状约束**，因此本工程整体应视为 GPL-3.0 衍生作品，分发时需遵守 GPL-3.0（提供源码、保留版权与许可声明）。发布前请确认这一点。
4. **鼠标手势与系统手势冲突**：中键/右键拖动原本用于拖拽、文本选择等，启用后由本 App 接管；可随时在设置页关闭或改键。
5. **合成单击**：按下被吞掉但没有形成轨迹时补发一次中键/右键单击，避免误吞普通点击；合成事件会被短暂放行以免自触发。
6. **事件回调性能红线**：CGEventTap 回调位于全局鼠标事件关键路径，禁止同步磁盘 I/O、禁止逐事件创建 Task、禁止访问 `NSScreen.screens`；全局 tap 不监听 `mouseMoved`，普通鼠标移动不得唤醒本进程。违反任一条都会导致系统级鼠标卡顿。
7. **屏幕合成与 tap 生命周期**：最高层级全屏透明窗口必须按需显示（空闲 `orderOut`），不能常驻；所有 `CGEvent.tapCreate` 创建的 tap 用完必须 `CFMachPortInvalidate`，仅靠 ARC 释放不会注销，会累积拖慢系统。

---

## 5. 工程约定

- Bundle ID：`com.swiftouch.Swiftouch2`（v2 全新身份，避免沿用旧签名/旧授权记录）
- 最低系统：macOS 13.0
- Swift 语言模式：5（C 回调跨线程，避免 Swift 6 严格并发摩擦）
- 配置目录：`~/Library/Application Support/Swiftouch/`
- 动作优先级：应用专属映射 > 全局映射
