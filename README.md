# Swiftouch

用 SwiftUI 重写的 macOS 手势工具，支持触控板多指手势与鼠标拖动手势。单进程菜单栏常驻应用，关闭设置窗口后后台继续监听手势。

**范围说明**：支持触控板多指手势（三/四/五指滑动与点按、双指捏合）和浏览器式鼠标手势（按住右键或中键拖动，识别方向段组合）。不实现触摸板画字母识别，也不支持 MagicMouse 专有手势。

## 功能

- 左右两栏设置面板：通用 / 触控板手势 / 鼠标手势 / 按应用手势
- 鼠标手势：默认右键按住并移动超过 12px 后进入识别，屏蔽系统右键抬起事件；单段支持 8 方向（含斜向），出现拐点的多段手势排除斜方向、只按水平/垂直识别，共 24 个可绑定手势（8 个单方向 + 4 个「垂直→水平」两段 + 8 个「垂直→水平→垂直」三段 + 2 个「下上/上下」垂直折返 + 2 个「下上下/上下上」三段折返）；未达到触发距离时补发右键单击，保留系统菜单
- 动作类型：快捷键、打开应用、打开链接、运行 shell 命令；应用专属映射优先于全局
- 动作投递目标：可在「通用 → 动作投递目标」切换「当前焦点」或「手势起点正下方」；后者通过窗口层级定位手势起点下的进程，激活该程序并投递快捷键（保持其为前台），应用专属映射也按该目标程序匹配
- 手势轨迹实时绘制（透明浮层，同时显示触控板多指轨迹与鼠标笔迹，可开关、换色、调线宽）
- 启动后主动请求「辅助功能」权限（该项同时覆盖 CGEventTap 事件监听），未授权时引导跳转系统设置；授权后自动重试事件监听，无需重启
- `LSUIElement` 菜单栏常驻；左键单击托盘图标直接打开设置，右键弹出菜单（手势监听开关 / 设置 / 状态 / 退出）；关闭设置窗口不退出；单实例保护
- 配置持久化到 `~/Library/Application Support/Swiftouch/settings.json`
- Developer ID 签名 + 公证 + DMG（拖入 Applications 安装）

## 构建

需要 macOS 13+ 与 **Xcode**。脚本会自动检测 Xcode（即使 `xcode-select` 仍指向 CommandLineTools）。

1. 正式发布前，在 Xcode 中打开 `Swiftouch.xcodeproj`，把 target 的 `DEVELOPMENT_TEAM` 改为你的团队 ID。
2. 编辑 `exportOptions.plist` 中的 `teamID`。
3. 命令行构建与导出：

```bash
bash scripts/build.sh
bash scripts/make-dmg.sh
bash scripts/notarize.sh        # 需要签名证书与 notarytool keychain profile
```

- 没有 Developer ID 证书时，`build.sh` 会用 `scripts/local-signing.sh` 生成一张本地自签名证书（`build/signing/`），以稳定身份签名。重建 App 不会改变系统授权身份，但自签名版本**无法通过公证与 Gatekeeper**，首次仍需手动授予辅助功能权限。
- Bundle ID 为 `com.swiftouch.Swiftouch2`，用于和旧 Jitouch/Swiftouch 授权记录隔离。
- 某些受限执行环境无法启动 Swift 编译器插件沙箱（`@State` 宏报错），此时用：
  `OTHER_SWIFT_FLAGS=-disable-sandbox bash scripts/build.sh`
- `notarize.sh` 默认使用名为 `swiftouch-notary` 的 keychain profile，可用 `NOTARY_PROFILE` 覆盖。

## 测试

识别器有独立测试脚本，不依赖 Xcode：

```bash
bash scripts/test-recognizer.sh
```

当前覆盖触控板 6 项，以及鼠标 8 方向、2/3 段组合（下右、上右下等）、上下垂直折返（下上、上下、下上下、上下上）、平滑圆弧下右、拐点手势排除斜向、手绘略偏斜仍识别、非法配置 ID 拒绝、长直线合并、超长轨迹保留起点、超过 3 段不触发、微小移动不触发、配置 ID 往返，共 32 项。

## 性能说明

曾有用户反馈“鼠标变成慢动作”，排查后修复了四处问题，都是系统级卡顿的来源：

- **轨迹浮层改用轻量 AppKit 画布 + 包围盒窗口**：不再用全屏 SwiftUI `Canvas` 透明窗口（它需要每帧重算 SwiftUI 视图图并合成整屏 2x 图层，既吃 GPU 又让内存暴涨）。现在窗口尺寸只覆盖当前笔迹包围盒 + 内边距，鼠标轨迹增量追加到缓存的 `CGPath`，每帧只重画这条路径；抬手立即销毁窗口并释放 `contentView`，空闲时不保留任何浮层资源。
- **权限探测不再创建 event tap**：只调用轻量的 `AXIsProcessTrusted()`，彻底去掉周期性创建/销毁 listen-only tap 的开销与泄漏风险；且只在结果变化时写入 `@Published`（未授权 1.5 秒、已授权 15 秒轮询），不再无条件触发视图重绘。
- **不监听 `mouseMoved` 与 `scrollWheel`**：全局 tap 只订阅按键按下/抬起/拖动事件，普通鼠标移动和滚轮滚动不会唤醒本进程。
- **关闭设置面板即销毁窗口与 SwiftUI 视图**：重新打开时重建，切断后台 `@ObservedObject` 订阅；状态文案与触控板设备可用性均做变化判断/缓存，避免隐藏窗口反复 layout。
- **候选方向提示按需计算**：不再每帧对整条轨迹做 RDP 识别，改为鼠标静止 300ms 后用单个定时器触发一次；同时不再每帧 `map` 整条笔迹。
- **无逐事件磁盘 I/O**：改用系统日志，只在 tap 创建/失败等低频节点输出；笔迹刷新节流到 60 Hz，轨迹上限 2048 点（只停追加、不裁剪起点），空闲帧不触发绘制刷新。

实测：空闲 5 秒堆栈采样全部停在主线程 `mach_msg`，非空闲工作为 0；合成右键长轨迹绘制期间，物理内存峰值由修复前的 **87.3 MB 降至 23.5 MB**（预热后 43 MB → 52.9 MB，结束后回落到 43.3 MB），浮层窗口仅 **350×330 pt** 左右而非整屏 1920×1080 @2x；抬手后屏幕上无 Swiftouch 窗口，无 GPU 占用尖峰。

## 右键拖动没有轨迹？

1. 打开设置 → 通用 → 权限，确认「辅助功能」显示“已授权”。若未授权，点击“请求授权”或“打开系统设置”，把 Swiftouch 加入允许列表。
2. 授权后无需重启应用，事件监听会自动重试；若仍显示未就绪，点击权限区的“重试”即可；菜单栏状态应变为“正在监听触控板与鼠标手势”。
3. 在左侧「鼠标手势」确认“启用鼠标手势”已开启，且触发按键为“鼠标右键”。
4. 如果辅助功能已授权但状态仍显示“事件监听未就绪”，可能是旧签名留下的 TCC 记录失效，需在系统设置中移除 Swiftouch 后重新添加。

## 更新后托盘没有图标？

1. Swiftouch 有单实例保护：如果旧进程仍在运行，新启动的进程会立刻退出。从 DMG 覆盖安装后，请先在「活动监视器」彻底退出旧的 Swiftouch 进程，再重新打开 `/Applications/Swiftouch.app`。
2. 2026-12-23 曾有一版把 `@main` 直接标在 `NSApplicationDelegate` 上，在无 nib 的工程里导致 delegate 未绑定、启动回调不执行、托盘无图标；已改为 `Core/main.swift` 显式创建并持有 delegate 修复。若仍无图标，请确认安装的是最新版（含 `Core/main.swift`）。

## 已验证

- Xcode 27.2 下 Debug / Release 两个配置均编译通过
- 构建产物为 arm64 macOS App，`LSUIElement=true`
- 实际启动后进程常驻、无崩溃报告
- DMG 生成并通过 `hdiutil verify` 校验
- 高频鼠标事件注入对照实验：App 运行不影响事件投递耗时；空闲无浮层窗口、无 tap 累积
- 当前机器无 codesigning 证书，因此尚未做 Developer ID 签名与公证

## 架构

```
Swiftouch/
├── Core/main.swift                          AppKit 入口（显式持有 delegate）
├── AppDelegate.swift                        NSStatusItem 菜单栏、生命周期、单实例、设置窗口
├── Core/
│   ├── Gesture.swift / GestureAction.swift  手势与动作模型
│   ├── AppSettings.swift                    Codable 配置与热更新
│   ├── MultitouchManager.swift              C 回调 → 主线程 TouchFrame
│   ├── GestureRecognizer.swift              多指状态机
│   ├── MouseStroke.swift                    8 方向与 1~3 段手势模型
│   ├── MouseStrokeRecognizer.swift          浏览器式方向段识别器（RDP 折线简化）
│   ├── EventTapController.swift             抑制误点击 + 鼠标按键拖动接管
│   ├── ActionExecutor.swift                 快捷键 / 应用 / URL / 命令
│   ├── ActionTargetResolver.swift           焦点 / 手势起点下方目标进程解析
│   └── GestureEngine.swift                  总控
├── Multitouch/MultitouchBridge.m            dlopen + dlsym 私有框架，仅触控板
├── Permissions/                             权限检测与引导
└── UI/                                      设置面板与轨迹浮层
```

## 已知限制

- MultitouchSupport 是私有框架：无法上架 App Store，macOS 大版本升级后需回归验证。加载失败时设置页会显示「未检测到可用触控板」。
- 事件注入与 CGEventTap 只需用户对应用授予辅助功能权限；未授权时鼠标手势与误点击抑制都不会生效。
- 鼠标手势接管中键/右键拖动，可能与某些应用的拖拽操作冲突，可在设置页关闭。
- 「手势起点正下方」在目标程序不是前台应用时会先激活它再投递快捷键，并保持目标程序为前台：macOS 下后台 Cocoa 应用没有 key window，仅靠 `CGEvent.postToPid` 会被忽略。系统级全局快捷键（如 ⌘Tab、⌘Space）由 WindowServer 拦截，仍不受此模式影响；若起点下方没有普通窗口，会自动退回当前焦点。
- **许可证**：原项目 Jitouch 为 GPL-3.0。触控板手势实现参考了它的 MultitouchSupport 调用与状态机，因此本工程仍保守按 GPL-3.0 衍生作品处理；正式分发需遵守 GPL-3.0。鼠标手势已改为独立的浏览器式方向段识别，不再使用其字母模板算法。

详细计划见 [PLAN.md](PLAN.md)。
