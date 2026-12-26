import SwiftUI
import UIKit

/// 日の画面を、2本の指で広げたり縮めたりする。
/// 指の間にある時刻が、広げている間もずっと指の間に残るように、スクロールの位置をいっしょに動かす。
/// 時間の線と同じ大きさで、その後ろに置いて使う。
struct TimelineZoom: UIViewRepresentable {
    @Binding var hourHeight: CGFloat
    let range: ClosedRange<CGFloat>
    /// 指が2本になった時と、離れた時
    let onChange: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> Probe { Probe(context.coordinator) }

    func updateUIView(_ probe: Probe, context: Context) { context.coordinator.parent = self }

    static func dismantleUIView(_ probe: Probe, coordinator: Coordinator) { coordinator.detach() }

    /// スクロールの中に置いて、外側のスクロールの部品を見つけるための、見えない部品
    final class Probe: UIView {
        private let coordinator: Coordinator

        init(_ coordinator: Coordinator) {
            self.coordinator = coordinator
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        required init?(coder: NSCoder) { fatalError() }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            var view = superview
            while let current = view, !(current is UIScrollView) { view = current.superview }
            if let scroll = view as? UIScrollView { coordinator.attach(to: scroll, probe: self) }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            coordinator.keepInPlace()
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: TimelineZoom
        private weak var scroll: UIScrollView?
        private weak var probe: Probe?
        private let pinch = UIPinchGestureRecognizer()
        private var sizeWatch: NSKeyValueObservation?
        /// 指の間にある時刻（いちばん上の線から何時間か）と、始めた時の1時間の高さ
        private var anchor: (hours: CGFloat, height: CGFloat)?
        /// 画面の上から指の真ん中まで
        private var finger: CGFloat = 0
        private var height: CGFloat = 0

        init(_ parent: TimelineZoom) {
            self.parent = parent
            super.init()
            pinch.addTarget(self, action: #selector(pinched))
            pinch.delegate = self
        }

        func attach(to scroll: UIScrollView, probe: Probe) {
            guard self.scroll !== scroll else { return }
            detach()
            self.scroll = scroll
            self.probe = probe
            scroll.addGestureRecognizer(pinch)
            // 2本の指ではスクロールしない。これがないと、広げようとした時に上下に流れてしまう。
            scroll.panGestureRecognizer.maximumNumberOfTouches = 1
            sizeWatch = scroll.observe(\.contentSize) { [weak self] _, _ in MainActor.assumeIsolated { self?.keepInPlace() } }
        }

        func detach() {
            sizeWatch = nil
            pinch.view?.removeGestureRecognizer(pinch)
            scroll?.panGestureRecognizer.isEnabled = true
            scroll = nil
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

        @objc private func pinched() {
            guard let scroll, let probe else { return }
            switch pinch.state {
            case .began, .changed:
                // 片方の指が先に離れると真ん中の位置が飛ぶので、2本そろっている間だけ動かす
                guard pinch.numberOfTouches >= 2 else {
                    anchor = nil
                    return
                }
                finger = pinch.location(in: scroll).y - scroll.contentOffset.y
                if anchor == nil {
                    if pinch.state == .began {
                        // 流れている途中のスクロールも止める
                        scroll.panGestureRecognizer.isEnabled = false
                        scroll.setContentOffset(scroll.contentOffset, animated: false)
                        parent.onChange(true)
                    }
                    pinch.scale = 1
                    height = parent.hourHeight
                    anchor = (pinch.location(in: probe).y / height, height)
                }
                guard let anchor else { return }
                height = min(parent.range.upperBound, max(parent.range.lowerBound, anchor.height * pinch.scale))
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { parent.hourHeight = height }
                keepInPlace()
            case .ended, .cancelled, .failed:
                anchor = nil
                scroll.panGestureRecognizer.isEnabled = true
                parent.onChange(false)
            default:
                break
            }
        }

        /// 中身の高さが変わったその場で、指の間の時刻が指の下に来るように合わせる
        func keepInPlace() {
            guard let anchor, let scroll, let probe else { return }
            let top = probe.convert(CGPoint.zero, to: scroll).y
            let lowest = scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height
            let highest = -scroll.adjustedContentInset.top
            let target = min(max(top + anchor.hours * height - finger, highest), max(highest, lowest))
            if abs(scroll.contentOffset.y - target) > 0.1 { scroll.contentOffset.y = target }
        }
    }
}
