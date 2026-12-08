import AppKit
import SwiftUI

/// 2.35s 120Hz 原生 SwiftUI Canvas「小水獭抖水」启动动画
struct OtterSplashView: View {
    let isChinese: Bool
    let onFinish: () -> Void

    @State private var startDate = Date()
    @State private var isDismissing = false

    private struct Drop {
        let angle, speed, delay: Double
        let size: CGFloat
        let color: Color
    }

    private let drops: [Drop] = (0..<18).map { (i: Int) -> Drop in
        let baseAngle = (Double(i) / 18.0) * Double.pi * 2.0
        let jitter = Double((i * 37) % 11 - 5) * 0.045
        let color = i % 3 == 0 ? Color(red: 0.42, green: 0.88, blue: 0.96) : Color(red: 0.14, green: 0.72, blue: 0.86)
        return Drop(
            angle: baseAngle + jitter,
            speed: 78.0 + Double((i * 29) % 45),
            delay: Double(i % 5) * 0.085,
            size: CGFloat(6.0 + Double((i * 17) % 7)),
            color: color
        )
    }

    var body: some View {
        TimelineView(.animation) { timeline in
            splashContent(elapsed: max(0, timeline.date.timeIntervalSince(startDate)))
        }
        .opacity(isDismissing ? 0 : 1)
        .scaleEffect(isDismissing ? 1.03 : 1.0)
        .contentShape(Rectangle())
        .onTapGesture { finishNow() }
        .onAppear {
            startDate = Date()
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { finishNow() }
        }
    }

    private func splashContent(elapsed: Double) -> some View {
        let appearT = min(1.0, elapsed / 0.35)
        let appearScale = 0.72 + 0.28 * (1.0 + 2.70158 * pow(appearT - 1, 3) + 1.70158 * pow(appearT - 1, 2))
        let shakeStart = 0.35, shakeEnd = 1.45

        var angle = 0.0, offsetX: CGFloat = 0, sx: CGFloat = 1, sy: CGFloat = 1
        if elapsed >= shakeStart && elapsed <= shakeEnd {
            let t = elapsed - shakeStart
            let env = sin(min(1.0, t / 0.16) * .pi / 2.0) * exp(-t * 2.1)
            let wave = sin(t * 32.0)
            angle = wave * 15.0 * env
            offsetX = CGFloat(wave * 5.5 * env)
            sx = 1 + CGFloat(abs(wave) * 0.055 * env)
            sy = 1 - CGFloat(abs(wave) * 0.04 * env)
        } else if elapsed > shakeEnd && elapsed < 1.75 {
            let b = CGFloat(sin(((elapsed - shakeEnd) / 0.30) * .pi) * 0.05)
            sx = 1 + b; sy = 1 + b
        }

        let sheenT = max(0, min(1, (elapsed - 1.38) / 0.57))
        return ZStack {
            Color(nsColor: .windowBackgroundColor).opacity(0.96).ignoresSafeArea()
            VStack(spacing: 16) {
                ZStack {
                    Canvas { ctx, size in
                        let c = CGPoint(x: size.width / 2, y: size.height / 2)
                        for ring in 0..<2 {
                            let rt = (elapsed - (0.40 + Double(ring) * 0.24)) / 0.95
                            guard rt > 0 && rt < 1 else { continue }
                            let r = 48.0 + (1.0 - pow(1.0 - rt, 3.0)) * 86.0
                            ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                                       with: .color(Color(red: 0.12, green: 0.72, blue: 0.85).opacity((1 - rt) * 0.28)),
                                       lineWidth: max(1, (1 - rt) * 3))
                        }
                        for d in drops {
                            let dt = elapsed - (shakeStart + 0.05 + d.delay)
                            guard dt > 0 && dt < 1.05 else { continue }
                            let p = dt / 1.05
                            let vx = cos(d.angle) * d.speed, vy = sin(d.angle) * d.speed
                            let x = c.x + cos(d.angle) * 38 + vx * dt
                            let y = c.y + sin(d.angle) * 38 + vy * dt + 57.5 * dt * dt
                            let fade = p < 0.15 ? (p / 0.15) : (1 - (p - 0.15) / 0.85)
                            let sc = max(0.25, 1 - p * 0.55), w = d.size * 1.45 * sc, h = d.size * 0.88 * sc
                            var dc = ctx
                            dc.translateBy(x: x, y: y)
                            dc.rotate(by: .radians(atan2(vy + 115 * dt, vx)))
                            dc.fill(Path(ellipseIn: CGRect(x: -w / 2, y: -h / 2, width: w, height: h)), with: .color(d.color.opacity(fade * 0.88)))
                            dc.fill(Path(ellipseIn: CGRect(x: -w * 0.15, y: -h * 0.25, width: w * 0.35, height: h * 0.35)), with: .color(.white.opacity(fade * 0.75)))
                        }
                    }
                    .frame(width: 280, height: 220)

                    ZStack {
                        if let icon = NSApp.applicationIconImage {
                            Image(nsImage: icon).resizable().aspectRatio(contentMode: .fit).frame(width: 108, height: 108)
                        }
                        if elapsed >= 1.38 && elapsed <= 1.95 {
                            LinearGradient(colors: [.clear, .white.opacity(0.65), .clear], startPoint: .topLeading, endPoint: .bottomTrailing)
                                .frame(width: 44, height: 140).rotationEffect(.degrees(25))
                                .offset(x: CGFloat(-90 + sheenT * 180))
                                .mask(RoundedRectangle(cornerRadius: 22, style: .continuous).frame(width: 88, height: 88))
                        }
                    }
                    .scaleEffect(x: appearScale * sx, y: appearScale * sy)
                    .rotationEffect(.degrees(angle))
                    .offset(x: offsetX)
                }

                VStack(spacing: 4) {
                    Text("DockOtter").font(.system(size: 19, weight: .bold))
                    Text(isChinese ? "抖净水珠，程序坞干干净净" : "Shake clean, spotless Dock").font(.system(size: 12.5)).foregroundStyle(.secondary)
                }
                .opacity(min(1, max(0, (elapsed - 0.12) / 0.3)))
            }
        }
    }

    private func finishNow() {
        guard !isDismissing else { return }
        withAnimation(.easeOut(duration: 0.35)) { isDismissing = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { onFinish() }
    }
}
