import UIKit

final class NeonWallpaperView: UIView {
    private let upperGlow = CAGradientLayer()
    private let lowerGlow = CAGradientLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(red: 0.004, green: 0.012, blue: 0.045, alpha: 1)
        isOpaque = true
        contentMode = .redraw

        upperGlow.type = .radial
        upperGlow.colors = [
            UIColor(red: 0.04, green: 0.56, blue: 1, alpha: 0.28).cgColor,
            UIColor(red: 0.02, green: 0.30, blue: 0.90, alpha: 0.10).cgColor,
            UIColor.clear.cgColor
        ]
        upperGlow.startPoint = CGPoint(x: 0.5, y: 0.5)
        upperGlow.endPoint = CGPoint(x: 1, y: 1)
        layer.addSublayer(upperGlow)

        lowerGlow.type = .radial
        lowerGlow.colors = [
            UIColor(red: 0.02, green: 0.70, blue: 1, alpha: 0.22).cgColor,
            UIColor(red: 0.02, green: 0.32, blue: 0.95, alpha: 0.08).cgColor,
            UIColor.clear.cgColor
        ]
        lowerGlow.startPoint = CGPoint(x: 0.5, y: 0.5)
        lowerGlow.endPoint = CGPoint(x: 1, y: 1)
        layer.addSublayer(lowerGlow)

        let pulse = CABasicAnimation(keyPath: "opacity")
        pulse.fromValue = 0.48
        pulse.toValue = 0.95
        pulse.duration = 5.2
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        upperGlow.add(pulse, forKey: "myhome.wallpaper.upperPulse")
        let pulse2 = CABasicAnimation(keyPath: "opacity")
        pulse2.fromValue = 0.38
        pulse2.toValue = 0.88
        pulse2.duration = 6.8
        pulse2.autoreverses = true
        pulse2.repeatCount = .infinity
        lowerGlow.add(pulse2, forKey: "myhome.wallpaper.lowerPulse")
    }

    required init?(coder: NSCoder) { super.init(coder: coder) }

    override func layoutSubviews() {
        super.layoutSubviews()
        upperGlow.frame = CGRect(x: -bounds.width * 0.16, y: bounds.height * 0.04,
                                 width: bounds.width * 0.92, height: bounds.height * 0.70)
        lowerGlow.frame = CGRect(x: bounds.width * 0.28, y: bounds.height * 0.48,
                                 width: bounds.width * 0.96, height: bounds.height * 0.72)
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let space = CGColorSpaceCreateDeviceRGB()
        let colors = [
            UIColor(red: 0.006, green: 0.018, blue: 0.075, alpha: 1).cgColor,
            UIColor(red: 0.010, green: 0.060, blue: 0.16, alpha: 1).cgColor,
            UIColor(red: 0.004, green: 0.014, blue: 0.052, alpha: 1).cgColor
        ] as CFArray
        if let gradient = CGGradient(colorsSpace: space, colors: colors, locations: [0, 0.48, 1]) {
            context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 0),
                                       end: CGPoint(x: rect.width, y: rect.height), options: [])
        }

        func glow(_ center: CGPoint, _ radius: CGFloat, _ color: UIColor, _ alpha: CGFloat) {
            let pair = [color.withAlphaComponent(alpha).cgColor, color.withAlphaComponent(0).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: space, colors: pair, locations: [0, 1]) {
                context.drawRadialGradient(gradient, startCenter: center, startRadius: 0,
                    endCenter: center, endRadius: radius, options: [.drawsAfterEndLocation])
            }
        }
        glow(CGPoint(x: rect.width * 0.12, y: rect.height * 0.22), rect.width * 0.58,
             UIColor(red: 0.02, green: 0.48, blue: 1, alpha: 1), 0.27)
        glow(CGPoint(x: rect.width * 0.92, y: rect.height * 0.50), rect.width * 0.62,
             UIColor(red: 0.02, green: 0.70, blue: 1, alpha: 1), 0.20)
        glow(CGPoint(x: rect.width * 0.48, y: rect.height * 1.02), rect.width * 0.76,
             UIColor(red: 0.02, green: 0.34, blue: 1, alpha: 1), 0.28)

        // Flowing aurora ribbons with a soft neon bloom.
        let ribbons: [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (0.00, 0.26, 0.22, 0.02, 0.72, 0.34),
            (0.02, 0.48, 0.36, 0.18, 0.98, 0.52),
            (0.00, 0.72, 0.42, 0.48, 0.90, 0.78),
            (0.22, 1.02, 0.52, 0.72, 1.04, 0.94)
        ]
        for ribbon in ribbons {
            let path = UIBezierPath()
            path.move(to: CGPoint(x: rect.width * ribbon.0, y: rect.height * ribbon.1))
            path.addCurve(to: CGPoint(x: rect.width * ribbon.4, y: rect.height * ribbon.5),
                controlPoint1: CGPoint(x: rect.width * ribbon.2, y: rect.height * ribbon.3),
                controlPoint2: CGPoint(x: rect.width * ribbon.3, y: rect.height * ribbon.5))
            context.saveGState()
            context.addPath(path.cgPath)
            context.setLineCap(.round)
            context.setLineWidth(max(18, rect.width * 0.07))
            context.setStrokeColor(UIColor(red: 0.02, green: 0.50, blue: 1, alpha: 0.055).cgColor)
            context.setShadow(offset: .zero, blur: 30,
                color: UIColor(red: 0.02, green: 0.58, blue: 1, alpha: 0.85).cgColor)
            context.strokePath()
            context.restoreGState()
            context.saveGState()
            context.addPath(path.cgPath)
            context.setLineCap(.round)
            context.setLineWidth(2)
            context.setStrokeColor(UIColor(red: 0.28, green: 0.82, blue: 1, alpha: 0.30).cgColor)
            context.setShadow(offset: .zero, blur: 10,
                color: UIColor(red: 0.04, green: 0.65, blue: 1, alpha: 0.90).cgColor)
            context.strokePath()
            context.restoreGState()
        }

        // Delicate curved light trails near the bottom of the wallpaper.
        for index in 0..<8 {
            let y = rect.height * (0.70 + CGFloat(index) * 0.045)
            let path = UIBezierPath()
            path.move(to: CGPoint(x: -rect.width * 0.08, y: y))
            path.addCurve(to: CGPoint(x: rect.width * 1.08, y: y - rect.height * 0.035),
                controlPoint1: CGPoint(x: rect.width * 0.28, y: y - rect.height * 0.12),
                controlPoint2: CGPoint(x: rect.width * 0.72, y: y + rect.height * 0.07))
            UIColor(red: 0.18, green: 0.68, blue: 1, alpha: 0.055 + CGFloat(index) * 0.006).setStroke()
            path.lineWidth = 1
            path.stroke()
        }

        let stars: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (0.08,0.10,1.2,0.55),(0.21,0.18,1.0,0.42),(0.38,0.07,1.6,0.62),
            (0.56,0.15,1.1,0.46),(0.72,0.08,1.5,0.58),(0.91,0.19,1.1,0.40),
            (0.14,0.42,1.0,0.34),(0.34,0.36,1.2,0.38),(0.67,0.32,1.0,0.40),
            (0.86,0.58,1.5,0.45),(0.08,0.68,1.0,0.32),(0.42,0.84,1.2,0.38),
            (0.78,0.88,1.4,0.45),(0.94,0.76,1.0,0.36)
        ]
        for star in stars {
            let point = CGPoint(x: rect.width * star.0, y: rect.height * star.1)
            let dot = UIBezierPath(ovalIn: CGRect(x: point.x - star.2, y: point.y - star.2,
                                                   width: star.2 * 2, height: star.2 * 2))
            UIColor(red: 0.70, green: 0.92, blue: 1, alpha: star.3).setFill()
            dot.fill()
        }
        for point in [(CGFloat(0.38), CGFloat(0.07)), (0.72, 0.08), (0.86, 0.58)] {
            let center = CGPoint(x: rect.width * point.0, y: rect.height * point.1)
            let glint = UIBezierPath()
            glint.move(to: CGPoint(x: center.x - 6, y: center.y))
            glint.addLine(to: CGPoint(x: center.x + 6, y: center.y))
            glint.move(to: CGPoint(x: center.x, y: center.y - 6))
            glint.addLine(to: CGPoint(x: center.x, y: center.y + 6))
            UIColor(red: 0.64, green: 0.91, blue: 1, alpha: 0.42).setStroke()
            glint.lineWidth = 0.8
            glint.stroke()
        }
    }
}
