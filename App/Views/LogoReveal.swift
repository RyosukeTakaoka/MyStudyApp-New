import SwiftUI
import UIKit

/// 0 ロゴリビール（約2.3秒）。背景は明るい画面でも黒で、起動画面からそのままつながる。
/// Core Animation は描く仕事をアプリの外で進めるので、予定の読みこみ中でもカクつかない。
struct LogoReveal: UIViewRepresentable {
    /// 本体の画面を出しはじめる時
    let onHandoff: () -> Void
    let onFinish: () -> Void

    func makeUIView(context: Context) -> LogoRevealView { LogoRevealView(onHandoff: onHandoff, onFinish: onFinish) }
    func updateUIView(_ view: LogoRevealView, context: Context) {}
}

final class LogoRevealView: UIView {
    private let onHandoff: () -> Void
    private let onFinish: () -> Void
    private var hasStarted = false
    /// 文字の持ち主。レイヤーだけを使うので、ここで持っておかないと消える。
    private let word = UILabel()

    init(onHandoff: @escaping () -> Void, onFinish: @escaping () -> Void) {
        self.onHandoff = onHandoff
        self.onFinish = onFinish
        super.init(frame: .zero)
        isAccessibilityElement = true
        accessibilityLabel = "MyStudyApp"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !hasStarted, window != nil, bounds.width > 0 else { return }
        hasStarted = true
        play()
        Task {
            try? await Task.sleep(for: .seconds(2.1))
            onHandoff()
            try? await Task.sleep(for: .seconds(0.35))
            onFinish()
        }
    }

    private func play() {
        let blue = UIColor(hex: 0x2F5FE0).cgColor
        let scale: CGFloat = 140 / 120

        // 画面を回しても黒がとぎれないように、大きめにぬる
        let cover = CALayer()
        cover.frame = bounds.insetBy(dx: -bounds.height, dy: -bounds.height)
        cover.backgroundColor = UIColor.black.cgColor
        layer.addSublayer(cover)

        let group = CALayer()
        group.frame = CGRect(x: bounds.midX - 160, y: bounds.midY - 40 - 101, width: 320, height: 202)
        layer.addSublayer(group)

        let ping = circle(diameter: 103, center: CGPoint(x: 160, y: 70))
        ping.strokeColor = blue
        ping.lineWidth = 4
        ping.opacity = 0
        group.addSublayer(ping)

        let mark = CALayer()
        mark.frame = CGRect(x: 90, y: 0, width: 140, height: 140)
        group.addSublayer(mark)
        let center = CGPoint(x: 70, y: 70)

        let dashes = circle(diameter: 88 * scale, center: center)
        dashes.strokeColor = UIColor(hex: 0x48484A).cgColor
        dashes.lineWidth = 6 * scale
        dashes.lineCap = .round
        dashes.lineDashPattern = [NSNumber(value: 6 * scale), NSNumber(value: 8 * scale)]
        mark.addSublayer(dashes)

        let arc = CAShapeLayer()
        arc.frame = mark.bounds
        arc.path = UIBezierPath(arcCenter: center, radius: 44 * scale, startAngle: -.pi / 2,
                                endAngle: -.pi / 2 + 300 / 180 * .pi, clockwise: true).cgPath
        arc.fillColor = nil
        arc.strokeColor = blue
        arc.lineWidth = 12 * scale
        arc.lineCap = .round
        mark.addSublayer(arc)

        let dot = CALayer()
        dot.bounds = CGRect(x: 0, y: 0, width: 18 * scale, height: 18 * scale)
        dot.position = CGPoint(x: center.x - 38.1 * scale, y: center.y - 22 * scale)
        dot.cornerRadius = 9 * scale
        dot.backgroundColor = UIColor(hex: 0xFF8A3D).cgColor
        mark.addSublayer(dot)

        word.text = "MyStudyApp"
        word.textColor = .white
        let size = UIFontDescriptor.preferredFontDescriptor(withTextStyle: .largeTitle).pointSize
        word.font = .systemFont(ofSize: size, weight: .bold)
        word.contentScaleFactor = traitCollection.displayScale
        word.textAlignment = .center
        word.adjustsFontSizeToFitWidth = true
        word.frame = CGRect(x: 0, y: 160, width: 320, height: 42)
        group.addSublayer(word.layer)

        let settle = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.3, 1)
        let bounce = CAMediaTimingFunction(controlPoints: 0.34, 1.56, 0.64, 1)
        let leave = CAMediaTimingFunction(controlPoints: 0.6, 0, 0.3, 1)
        let easeOut = CAMediaTimingFunction(name: .easeOut)

        animate(mark, "transform.rotation.z", from: -120 / 180 * CGFloat.pi, to: 0, at: 0, for: 0.45, settle)
        animate(mark, "transform.scale", from: 0.8, to: 1, at: 0, for: 0.45, settle)
        animate(mark, "opacity", from: 0, to: 1, at: 0, for: 0.45, settle)
        animate(arc, "strokeEnd", from: 0, to: 1, at: 0.3, for: 0.6, CAMediaTimingFunction(controlPoints: 0.3, 0, 0.2, 1))
        animate(dot, "transform.scale", from: 0, to: 1, at: 0.85, for: 0.4, bounce)
        animate(ping, "transform.scale", from: 1, to: 1.6, at: 0.9, for: 0.6, easeOut, fill: .removed)
        animate(ping, "opacity", from: 0.5, to: 0, at: 0.9, for: 0.6, easeOut, fill: .removed)
        animate(word.layer, "opacity", from: 0, to: 1, at: 1, for: 0.4, settle)
        animate(word.layer, "transform.translation.y", from: 14, to: 0, at: 1, for: 0.4, settle)
        animate(group, "transform.scale", from: 1, to: 0.3, at: 1.84, for: 0.46, leave, fill: .forwards)
        animate(group, "transform.translation.y", from: 0, to: -260, at: 1.84, for: 0.46, leave, fill: .forwards)
        animate(group, "opacity", from: 1, to: 0, at: 1.84, for: 0.46, leave, fill: .forwards)
        animate(cover, "opacity", from: 1, to: 0, at: 2.05, for: 0.35, easeOut, fill: .forwards)
    }

    private func circle(diameter: CGFloat, center: CGPoint) -> CAShapeLayer {
        let shape = CAShapeLayer()
        shape.bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
        shape.position = center
        shape.path = UIBezierPath(ovalIn: shape.bounds).cgPath
        shape.fillColor = nil
        return shape
    }

    /// `.backwards` は始まる前だけ最初の形にし、`.forwards` は終わったあとも最後の形のままにする。
    private func animate(_ target: CALayer, _ key: String, from: CGFloat, to: CGFloat, at delay: Double, for duration: Double,
                         _ timing: CAMediaTimingFunction, fill: CAMediaTimingFillMode = .backwards) {
        let animation = CABasicAnimation(keyPath: key)
        animation.fromValue = from
        animation.toValue = to
        animation.beginTime = target.convertTime(CACurrentMediaTime(), from: nil) + delay
        animation.duration = duration
        animation.timingFunction = timing
        animation.fillMode = fill
        animation.isRemovedOnCompletion = fill != .forwards
        target.add(animation, forKey: key)
    }
}
