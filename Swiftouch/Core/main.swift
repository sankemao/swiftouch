import AppKit

// 显式持有 delegate：NSApplication.delegate 为弱引用，
// 无 nib 的工程里依赖 @main 合成入口可能不会绑定 delegate，
// 导致 applicationDidFinishLaunching 不执行、status item 不出现。
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
