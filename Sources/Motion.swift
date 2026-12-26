import AppKit

/// Short animations, all skipped when the system asks to reduce motion.
enum Motion {
    static var isReduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    static func run(_ duration: TimeInterval, _ changes: () -> Void, then done: (() -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = isReduced ? 0 : duration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            changes()
        }, completionHandler: done)
    }

    /// Fades a view in while it grows to its size.
    static func appear(_ view: NSView, delay: TimeInterval = 0) {
        guard !isReduced, let layer = view.layer else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        let grow = CABasicAnimation(keyPath: "transform")
        grow.fromValue = scale(0.85, in: layer)
        grow.toValue = CATransform3DIdentity
        let group = CAAnimationGroup()
        group.animations = [fade, grow]
        group.duration = 0.3
        group.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + delay
        group.fillMode = .backwards
        group.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1)
        layer.add(group, forKey: "appear")
    }

    /// Resizes a view around its center with a small bounce.
    static func resize(_ view: NSView, to factor: CGFloat) {
        guard !isReduced, let layer = view.layer else { return }
        let target = scale(factor, in: layer)
        let spring = CASpringAnimation(keyPath: "transform")
        spring.fromValue = layer.presentation()?.transform ?? layer.transform
        spring.toValue = target
        spring.stiffness = 320
        spring.damping = 20
        spring.duration = spring.settlingDuration
        layer.transform = target
        layer.add(spring, forKey: "resize")
    }

    /// AppKit anchors layers to a corner, so a plain scale would also move them.
    private static func scale(_ factor: CGFloat, in layer: CALayer) -> CATransform3D {
        let x = layer.bounds.width * (0.5 - layer.anchorPoint.x), y = layer.bounds.height * (0.5 - layer.anchorPoint.y)
        return CATransform3DTranslate(CATransform3DScale(CATransform3DMakeTranslation(x, y, 0), factor, factor, 1), -x, -y, 0)
    }
}
