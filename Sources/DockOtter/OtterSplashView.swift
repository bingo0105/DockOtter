import AppKit
import SwiftUI

/// 每次启动时播放约 1.85s 的「小水獭抖干水珠」开场动画
struct OtterSplashView: View {
    let isChinese: Bool
    let onFinish: () -> Void

    @State private var startDate = Date()
    @State private var isDismissing = false

    private struct WaterDrop: Identifiable {
        let id: Int
        let angle: Double       // 发射角度（弧度）
        let speed: Double       // 初始甩出速度
        let size: CGFloat       // 水滴基础直径
        let delay: Double       // 相对抖动开始的延迟
        let color: Color
    }

    private let drops: [WaterDrop] = {
        var list: [WaterDrop] = []
        let count = 18
        for i in 0..<count {
            let baseAngle = (Double(i) / Double(count)) * .pi * 2.0
            let jitter = Double((i * 37) % 11 - 5) * 0.045
            let angle = baseAngle + jitter
            let speed = 78.0 + Double((i * 29) % 45)
            let size = CGFloat(6.0 + Double((i * 17) % 7))
            let delay = Double(i % 5) * 0.085
            let isBright = (i % 3 == 0)
            let color = isBright
                ? Color(red: 0.42, green: 0.88, blue: 0.96)
                : Color(red: 0.14, green: 0.72, blue: 0.86)
            list.append(WaterDrop(id: i, angle: angle, speed: speed, size: size, delay: delay, color: color))
        }
        return list
    }()

    var body: some View {
        TimelineView(.animation) { timeline in
            let elapsed = max(0, timeline.date.timeIntervalSince(startDate))
            splashContent(elapsed: elapsed)
        }
        .opacity(isDismissing ? 0 : 1)
        .scaleEffect(isDismissing ? 1.03 : 1.0)
        .contentShape(Rectangle())
        .onTapGesture {
            finishNow()
        }
        .onAppear {
            startDate = Date()
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                finishNow()
            }
        }
    }

    private func splashContent(elapsed: Double) -> some View {
        // 1. 入场缩放 (0.0 -> 0.35s)
        let appearT = min(1.0, elapsed / 0.35)
        let appearScale = 0.72 + 0.28 * easeOutBack(appearT)

        // 2. 从容阻尼抖水 (0.35s -> 1.45s)
        let shakeStart = 0.35
        let shakeEnd = 1.45
        let shakeAngle: Double
        let shakeOffsetX: CGFloat
        let squashX: CGFloat
        let squashY: CGFloat

        if elapsed >= shakeStart && elapsed <= shakeEnd {
            let t = elapsed - shakeStart
            let envelope = sin(min(1.0, t / 0.16) * .pi / 2.0) * exp(-t * 2.1)
            let wave = sin(t * 32.0)
            shakeAngle = wave * 15.0 * envelope
            shakeOffsetX = CGFloat(wave * 5.5 * envelope)
            squashX = 1.0 + CGFloat(abs(wave) * 0.055 * envelope)
            squashY = 1.0 - CGFloat(abs(wave) * 0.04 * envelope)
        } else if elapsed > shakeEnd && elapsed < 1.75 {
            // 抖完满足小弹跳
            let t = (elapsed - shakeEnd) / 0.30
            let bounce = sin(t * .pi) * 0.05
            shakeAngle = 0
            shakeOffsetX = 0
            squashX = 1.0 + CGFloat(bounce)
            squashY = 1.0 + CGFloat(bounce)
        } else {
            shakeAngle = 0
            shakeOffsetX = 0
            squashX = 1.0
            squashY = 1.0
        }

        // 3. 抖完干爽斜向高光 (1.38s -> 1.95s)
        let sheenProgress = max(0, min(1, (elapsed - 1.38) / 0.57))
        let showSheen = elapsed >= 1.38 && elapsed <= 1.95

        return ZStack {
            // 通透柔和白底覆盖层
            Color(nsColor: .windowBackgroundColor)
                .opacity(0.96)
                .ignoresSafeArea()

            VStack(spacing: 16) {
                ZStack {
                    // 甩出的水滴粒子与水波涟漪 Canvas
                    Canvas { context, size in
                        let center = CGPoint(x: size.width / 2, y: size.height / 2)

                        // 水波涟漪（两圈轻柔扩散）
                        for ring in 0..<2 {
                            let ringStart = 0.40 + Double(ring) * 0.24
                            let rt = (elapsed - ringStart) / 0.95
                            if rt > 0 && rt < 1 {
                                let eased = 1.0 - pow(1.0 - rt, 3.0)
                                let radius = 48.0 + eased * 86.0
                                let alpha = (1.0 - rt) * 0.28
                                let rect = CGRect(
                                    x: center.x - radius,
                                    y: center.y - radius,
                                    width: radius * 2,
                                    height: radius * 2
                                )
                                context.stroke(
                                    Path(ellipseIn: rect),
                                    with: .color(Color(red: 0.12, green: 0.72, blue: 0.85).opacity(alpha)),
                                    lineWidth: max(1.0, (1.0 - rt) * 3.0)
                                )
                            }
                        }

                        // 甩出的 18 颗晶莹水滴
                        for drop in drops {
                            let dt = elapsed - (shakeStart + 0.05 + drop.delay)
                            let lifetime = 1.05
                            guard dt > 0 && dt < lifetime else { continue }

                            let progress = dt / lifetime
                            let vx = cos(drop.angle) * drop.speed
                            let vy = sin(drop.angle) * drop.speed
                            let gravity = 115.0

                            // 从 Logo 边缘附近起飞
                            let startOffset = 38.0
                            let x = center.x + cos(drop.angle) * startOffset + vx * dt
                            let y = center.y + sin(drop.angle) * startOffset + vy * dt + 0.5 * gravity * dt * dt

                            // 速度方向决定水滴拉长朝向
                            let curVx = vx
                            let curVy = vy + gravity * dt
                            let heading = atan2(curVy, curVx)

                            let fadeOut = progress < 0.15
                                ? (progress / 0.15)
                                : (1.0 - (progress - 0.15) / 0.85)
                            let scale = max(0.25, 1.0 - progress * 0.55)
                            let w = drop.size * 1.45 * scale
                            let h = drop.size * 0.88 * scale

                            var dropContext = context
                            dropContext.translateBy(x: x, y: y)
                            dropContext.rotate(by: .radians(heading))

                            let dropRect = CGRect(x: -w / 2, y: -h / 2, width: w, height: h)
                            dropContext.fill(
                                Path(ellipseIn: dropRect),
                                with: .color(drop.color.opacity(fadeOut * 0.88))
                            )

                            // 水滴内部小高光点
                            let highlightRect = CGRect(x: -w * 0.15, y: -h * 0.25, width: w * 0.35, height: h * 0.35)
                            dropContext.fill(
                                Path(ellipseIn: highlightRect),
                                with: .color(Color.white.opacity(fadeOut * 0.75))
                            )
                        }
                    }
                    .frame(width: 280, height: 220)

                    // 水獭 Logo 主体
                    ZStack {
                        if let appIcon = NSApp.applicationIconImage {
                            Image(nsImage: appIcon)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 108, height: 108)
                        }

                        // 抖完后的干净斜向微光
                        if showSheen {
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0),
                                    Color.white.opacity(0.65),
                                    Color.white.opacity(0)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            .frame(width: 44, height: 140)
                            .rotationEffect(.degrees(25))
                            .offset(x: CGFloat(-90 + sheenProgress * 180))
                            .mask(
                                RoundedRectangle(cornerRadius: 22, style: .continuous)
                                    .frame(width: 88, height: 88)
                            )
                        }
                    }
                    .scaleEffect(x: appearScale * squashX, y: appearScale * squashY)
                    .rotationEffect(.degrees(shakeAngle))
                    .offset(x: shakeOffsetX)
                }

                VStack(spacing: 4) {
                    Text("DockOtter")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(.primary)
                    Text(isChinese ? "抖净水珠，程序坞干干净净" : "Shake clean, spotless Dock")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
                .opacity(min(1.0, max(0.0, (elapsed - 0.12) / 0.3)))
            }
        }
    }

    private func finishNow() {
        guard !isDismissing else { return }
        withAnimation(.easeOut(duration: 0.35)) {
            isDismissing = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            onFinish()
        }
    }

    private func easeOutBack(_ x: Double) -> Double {
        let c1 = 1.70158
        let c3 = c1 + 1.0
        return 1.0 + c3 * pow(x - 1.0, 3.0) + c1 * pow(x - 1.0, 2.0)
    }
}
