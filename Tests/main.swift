import Foundation
import CoreGraphics
import Darwin

private func makeFrame(_ t: Double, _ points: [(Double, Double, Int32, TouchPhase)]) -> TouchFrame {
    TouchFrame(
        points: points.map { TouchPoint(x: $0.0, y: $0.1, identifier: $0.2, phase: $0.3) },
        timestamp: t
    )
}

private var passed = 0

private func expect(_ actual: Gesture?, _ expected: Gesture, _ name: String) {
    if actual == expected {
        passed += 1
        print("PASS  \(name)")
    } else {
        print("FAIL  \(name): got \(String(describing: actual)), expected \(expected)")
        exit(1)
    }
}

private func expectNone(_ actual: Gesture?, _ name: String) {
    if actual == nil {
        passed += 1
        print("PASS  \(name)")
    } else {
        print("FAIL  \(name): unexpectedly got \(String(describing: actual))")
        exit(1)
    }
}

// MARK: - 四指左滑

do {
    let recognizer = GestureRecognizer()
    var result: Gesture?
    recognizer.onRecognize = { result = $0.gesture }

    recognizer.process(makeFrame(0.00, [(0.70, 0.50, 1, .began), (0.72, 0.50, 2, .began),
                                        (0.74, 0.50, 3, .began), (0.76, 0.50, 4, .began)]))
    for (i, t) in stride(from: 0.02, through: 0.20, by: 0.02).enumerated() {
        let shift = 0.30 * Double(i + 1) / 10
        recognizer.process(makeFrame(t, [(0.70 - shift, 0.50, 1, .moved),
                                         (0.72 - shift, 0.50, 2, .moved),
                                         (0.74 - shift, 0.50, 3, .moved),
                                         (0.76 - shift, 0.50, 4, .moved)]))
    }
    recognizer.process(makeFrame(0.22, [(0.40, 0.50, 1, .ended), (0.42, 0.50, 2, .ended),
                                        (0.44, 0.50, 3, .ended), (0.46, 0.50, 4, .ended)]))
    expect(result, .fourFingerSwipe(.left), "四指左滑")
}

// MARK: - 三指点按

do {
    let recognizer = GestureRecognizer()
    var result: Gesture?
    recognizer.onRecognize = { result = $0.gesture }

    recognizer.process(makeFrame(0.0, [(0.30, 0.40, 1, .began), (0.50, 0.40, 2, .began), (0.70, 0.40, 3, .began)]))
    recognizer.process(makeFrame(0.08, [(0.30, 0.40, 1, .ended), (0.50, 0.40, 2, .ended), (0.70, 0.40, 3, .ended)]))
    expect(result, .threeFingerTap, "三指点按")
}

// MARK: - 双指张开

do {
    let recognizer = GestureRecognizer()
    var result: Gesture?
    recognizer.onRecognize = { result = $0.gesture }

    recognizer.process(makeFrame(0.0, [(0.40, 0.50, 1, .began), (0.60, 0.50, 2, .began)]))
    recognizer.process(makeFrame(0.05, [(0.30, 0.50, 1, .moved), (0.70, 0.50, 2, .moved)]))
    recognizer.process(makeFrame(0.10, [(0.30, 0.50, 1, .ended), (0.70, 0.50, 2, .ended)]))
    expect(result, .pinchOut, "双指张开")
}

// MARK: - 双指捏合

do {
    let recognizer = GestureRecognizer()
    var result: Gesture?
    recognizer.onRecognize = { result = $0.gesture }

    recognizer.process(makeFrame(0.0, [(0.30, 0.50, 1, .began), (0.70, 0.50, 2, .began)]))
    recognizer.process(makeFrame(0.05, [(0.45, 0.50, 1, .moved), (0.55, 0.50, 2, .moved)]))
    recognizer.process(makeFrame(0.10, [(0.45, 0.50, 1, .ended), (0.55, 0.50, 2, .ended)]))
    expect(result, .pinchIn, "双指捏合")
}

// MARK: - 五指上滑

do {
    let recognizer = GestureRecognizer()
    var result: Gesture?
    recognizer.onRecognize = { result = $0.gesture }

    recognizer.process(makeFrame(0.0, [(0.50, 0.80, 1, .began), (0.55, 0.80, 2, .began),
                                       (0.60, 0.80, 3, .began), (0.65, 0.80, 4, .began),
                                       (0.70, 0.80, 5, .began)]))
    recognizer.process(makeFrame(0.10, [(0.50, 0.45, 1, .moved), (0.55, 0.45, 2, .moved),
                                        (0.60, 0.45, 3, .moved), (0.65, 0.45, 4, .moved),
                                        (0.70, 0.45, 5, .moved)]))
    recognizer.process(makeFrame(0.14, [(0.50, 0.45, 1, .ended), (0.55, 0.45, 2, .ended),
                                        (0.60, 0.45, 3, .ended), (0.65, 0.45, 4, .ended),
                                        (0.70, 0.45, 5, .ended)]))
    expect(result, .fiveFingerSwipe(.up), "五指上滑")
}

// MARK: - 双指点按不应触发

do {
    let recognizer = GestureRecognizer()
    var result: Gesture?
    recognizer.onRecognize = { result = $0.gesture }

    recognizer.process(makeFrame(0.0, [(0.40, 0.50, 1, .began), (0.60, 0.50, 2, .began)]))
    recognizer.process(makeFrame(0.05, [(0.40, 0.50, 1, .ended), (0.60, 0.50, 2, .ended)]))
    expectNone(result, "双指点按被忽略")
}

// MARK: - 鼠标方向段手势

private func interpolate(_ from: (Double, Double), _ to: (Double, Double), _ steps: Int) -> [(Double, Double)] {
    (1...steps).map { i in
        let t = Double(i) / Double(steps)
        return (from.0 + (to.0 - from.0) * t, from.1 + (to.1 - from.1) * t)
    }
}

/// 用相对位移拼接折线（数学坐标，y 向上）。
private func makePath(_ start: (Double, Double), _ deltas: [(Double, Double)]) -> [(Double, Double)] {
    var points = [start]
    var current = start
    for delta in deltas {
        let next = (current.0 + delta.0, current.1 + delta.1)
        points += interpolate(current, next, 12)
        current = next
    }
    return points
}

private func recognizeMouse(_ points: [(Double, Double)]) -> MouseGestureStroke? {
    guard let first = points.first, let last = points.last else { return nil }
    let recognizer = MouseStrokeRecognizer()
    recognizer.begin(CGPoint(x: first.0, y: first.1))
    for point in points.dropFirst() {
        recognizer.move(CGPoint(x: point.0, y: point.1))
    }
    return recognizer.finish(CGPoint(x: last.0, y: last.1))
}

private func expectStroke(_ actual: MouseGestureStroke?, _ expected: MouseGestureStroke, _ name: String) {
    if actual == expected {
        passed += 1
        print("PASS  \(name)")
    } else {
        print("FAIL  \(name): got \(String(describing: actual)), expected \(expected.id)")
        exit(1)
    }
}

private func expectOrthogonal(_ actual: MouseGestureStroke?, _ name: String) {
    guard let actual, actual.isValid, !actual.directions.contains(where: \.isDiagonal) else {
        print("FAIL  \(name): expected orthogonal directions, got \(String(describing: actual))")
        exit(1)
    }
    passed += 1
    print("PASS  \(name) -> \(actual.hint)")
}

// 单方向
expectStroke(recognizeMouse(makePath((300, 200), [(-120, 0)])), .left, "鼠标向左")
expectStroke(recognizeMouse(makePath((300, 200), [(120, 0)])), .right, "鼠标向右")
expectStroke(recognizeMouse(makePath((300, 200), [(0, 120)])), .up, "鼠标向上")
expectStroke(recognizeMouse(makePath((300, 200), [(0, -120)])), .down, "鼠标向下")
expectStroke(recognizeMouse(makePath((300, 200), [(100, -100)])), MouseGestureStroke([.downRight]), "鼠标右下斜向")
expectStroke(recognizeMouse(makePath((300, 200), [(-100, 100)])), MouseGestureStroke([.upLeft]), "鼠标左上斜向")

// 两段组合（垂直 → 水平）
expectStroke(recognizeMouse(makePath((300, 200), [(0, -100), (100, 0)])), MouseGestureStroke([.down, .right]), "鼠标下右")
expectStroke(recognizeMouse(makePath((300, 200), [(0, -100), (-100, 0)])), MouseGestureStroke([.down, .left]), "鼠标下左")
expectStroke(recognizeMouse(makePath((300, 200), [(0, 100), (100, 0)])), MouseGestureStroke([.up, .right]), "鼠标上右")
expectStroke(recognizeMouse(makePath((300, 200), [(0, 100), (-100, 0)])), MouseGestureStroke([.up, .left]), "鼠标上左")

// 上下垂直折返（共线 180° 反转，RDP 会把折返点误删，需显式检测）
expectStroke(recognizeMouse(makePath((300, 200), [(0, -100), (0, 60)])),
             MouseGestureStroke([.down, .up]), "鼠标下上折返（不等长）")
expectStroke(recognizeMouse(makePath((300, 200), [(0, 100), (0, -60)])),
             MouseGestureStroke([.up, .down]), "鼠标上下折返（不等长）")

// 三段组合（垂直 → 水平 → 垂直）
expectStroke(recognizeMouse(makePath((300, 200), [(0, 100), (100, 0), (0, -100)])),
             MouseGestureStroke([.up, .right, .down]), "鼠标上右下")
expectStroke(recognizeMouse(makePath((300, 200), [(0, -100), (100, 0), (0, 100)])),
             MouseGestureStroke([.down, .right, .up]), "鼠标下右上")
expectStroke(recognizeMouse(makePath((300, 200), [(0, -100), (0, 100), (0, -100)])),
             MouseGestureStroke([.down, .up, .down]), "鼠标下上下折返")
expectStroke(recognizeMouse(makePath((300, 200), [(0, 100), (0, -100), (0, 100)])),
             MouseGestureStroke([.up, .down, .up]), "鼠标上下上折返")

// 平滑圆弧拐弯：下 → 圆弧 → 右，应识别为「下右」而不是插入多余的右下斜段
do {
    var arc = interpolate((0, 0), (0, -140), 40)
    let radius = 60.0
    for i in 1...30 {
        let angle = .pi + (.pi / 2) * Double(i) / 30
        arc.append((radius + radius * cos(angle), -140 + radius * sin(angle)))
    }
    arc += interpolate((60, -200), (300, -200), 60)
    expectStroke(recognizeMouse(arc), MouseGestureStroke([.down, .right]), "平滑圆弧下右")
}

// 出现拐点后只允许水平 / 垂直方向，排除斜向
expectOrthogonal(recognizeMouse(makePath((300, 200), [(100, -100), (0, 120)])), "斜向段加拐点不输出斜向")
expectOrthogonal(recognizeMouse(makePath((300, 200), [(100, -100), (0, 120), (-90, 0)])), "三段含斜向不输出斜向")
expectStroke(recognizeMouse(makePath((300, 200), [(0, -100), (100, -40)])),
             MouseGestureStroke([.down, .right]), "手绘略偏斜的下右仍识别为下右")

// 起手略偏平、随后斜向下的自然「右下」轨迹：整体仍是近直线，
// 不应被拆成无对应配置的「右 → 下」拐点手势。
do {
    let p0 = (0.0, 0.0), c = (190.0, 15.0), p1 = (250.0, -250.0)
    let curved: [(Double, Double)] = (0...70).map { i in
        let t = Double(i) / 70
        return ((1 - t) * (1 - t) * p0.0 + 2 * (1 - t) * t * c.0 + t * t * p1.0,
                (1 - t) * (1 - t) * p0.1 + 2 * (1 - t) * t * c.1 + t * t * p1.1)
    }
    expectStroke(recognizeMouse(curved), MouseGestureStroke([.downRight]), "起手偏平的右下斜向仍识别为右下")
}

// 真实直角拐点仍应拆成两段（右 → 下），不受近直线容差影响
expectStroke(recognizeMouse(makePath((300, 200), [(150, 0), (0, -150)])),
             MouseGestureStroke([.right, .down]), "直角右→下仍被拆段")

// 非法配置 ID（多段含斜向）应被拒绝
if MouseGestureStroke(id: "downRight-right") == nil && MouseGestureStroke(id: "down-right-upLeft") == nil {
    passed += 1
    print("PASS  多段含斜向的配置 ID 被拒绝")
} else {
    print("FAIL  多段含斜向的配置 ID 不应被接受")
    exit(1)
}

// 长直线不应被切成多段
expectStroke(recognizeMouse(makePath((500, 200), [(-320, 0)])), .left, "长直线合并为单段")

// 大量采样点不应裁剪起点（否则绘制的起点圆圈会向后跳动）
do {
    let start = CGPoint(x: 10, y: 10)
    let recognizer = MouseStrokeRecognizer()
    recognizer.begin(start)
    for i in 1...2200 {
        recognizer.move(CGPoint(x: 10 + Double(i) * 3.1, y: 10))
    }
    if recognizer.trail.first == start {
        passed += 1
        print("PASS  超长轨迹保留原始起点")
    } else {
        print("FAIL  超长轨迹不应裁剪起点")
        exit(1)
    }
}

// 超过 3 段不识别
if recognizeMouse(makePath((100, 100), [(0, -80), (80, 0), (0, 80), (-80, 0)])) == nil {
    passed += 1
    print("PASS  超过三段不触发手势")
} else {
    print("FAIL  超过三段不应触发手势")
    exit(1)
}

// 微小移动不识别
if recognizeMouse(makePath((100, 100), [(3, 0)])) == nil {
    passed += 1
    print("PASS  鼠标微小移动不触发手势")
} else {
    print("FAIL  鼠标微小移动不应触发手势")
    exit(1)
}

// 配置 ID 编解码往返
for stroke in MouseGestureStroke.allCases {
    guard MouseGestureStroke(id: stroke.id) == stroke else {
        print("FAIL  ID 往返失败: \(stroke.id)")
        exit(1)
    }
}
passed += 1
print("PASS  \(MouseGestureStroke.allCases.count) 个手势 ID 往返一致")

// 识别器可输出的全部正交序列（1~3 段、相邻不同）都必须在可配置列表中，
// 避免出现「已经识别出来、但列表里没有对应条目」的手势。
do {
    let axes: [MouseStrokeDirection] = [.up, .down, .left, .right]
    var sequences: [MouseGestureStroke] = axes.map { MouseGestureStroke([$0]) }
    for a in axes {
        for b in axes where b != a {
            sequences.append(MouseGestureStroke([a, b]))
            for c in axes where c != b {
                sequences.append(MouseGestureStroke([a, b, c]))
            }
        }
    }
    let set = Set(MouseGestureStroke.allCases)
    guard set.count == MouseGestureStroke.allCases.count,
          sequences.allSatisfy({ set.contains($0) }),
          set.contains(MouseGestureStroke([.downRight])),
          MouseGestureStroke(id: "right-down") != nil else {
        print("FAIL  可配置手势未覆盖全部识别输出或存在重复")
        exit(1)
    }
    passed += 1
    print("PASS  可配置手势覆盖全部识别输出（共 \(set.count) 个）")
}

print("\(passed) tests passed")
