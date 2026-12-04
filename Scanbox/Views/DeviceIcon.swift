import SwiftUI

/// Hand-drawn device glyphs. The "screen" (display, LEDs, lens…) glows when the device is
/// online and goes dark when it is offline.
struct DeviceIcon: View {
    let kind: DeviceKind
    let online: Bool
    var size: CGFloat = 30

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas { context, canvasSize in
            let s = canvasSize.width / 32
            context.scaleBy(x: s, y: s)
            draw(in: &context)
        }
        .frame(width: size, height: size)
        .accessibilityLabel(Text("\(kind.label), \(online ? String(localized: "Online") : String(localized: "Offline"))"))
    }

    // MARK: Palette

    private var bodyColor: Color {
        online ? Color.primary.opacity(0.78) : Color.secondary.opacity(0.45)
    }

    private var bodyFill: Color {
        scheme == .dark ? Color.white.opacity(online ? 0.10 : 0.05) : Color.black.opacity(online ? 0.06 : 0.03)
    }

    private var screenOn: GraphicsContext.Shading {
        .linearGradient(Gradient(colors: [Color(red: 0.36, green: 0.90, blue: 1.0), Color(red: 0.18, green: 0.45, blue: 1.0)]),
                        startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 32, y: 32))
    }

    private var screenOff: GraphicsContext.Shading {
        .color(scheme == .dark ? Color(white: 0.17) : Color(white: 0.80))
    }

    private var ledOn: Color { Color(red: 0.30, green: 0.95, blue: 0.55) }
    private var ledOff: Color { scheme == .dark ? Color(white: 0.30) : Color(white: 0.72) }

    // MARK: Drawing helpers

    private func stroke(_ path: Path, _ context: inout GraphicsContext, width: CGFloat = 1.6) {
        context.fill(path, with: .color(bodyFill))
        context.stroke(path, with: .color(bodyColor), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    private func line(_ points: [CGPoint], _ context: inout GraphicsContext, width: CGFloat = 1.6) {
        var path = Path()
        path.addLines(points)
        context.stroke(path, with: .color(bodyColor), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    private func screen(_ path: Path, _ context: inout GraphicsContext) {
        if online {
            var glow = context
            glow.addFilter(.shadow(color: Color(red: 0.2, green: 0.7, blue: 1.0).opacity(0.55), radius: 2.2))
            glow.fill(path, with: screenOn)
            // Glare
            var glare = context
            glare.clip(to: path)
            let b = path.boundingRect
            var shine = Path()
            shine.move(to: CGPoint(x: b.minX, y: b.minY))
            shine.addLine(to: CGPoint(x: b.minX + b.width * 0.55, y: b.minY))
            shine.addLine(to: CGPoint(x: b.minX, y: b.minY + b.height * 0.7))
            shine.closeSubpath()
            glare.fill(shine, with: .color(.white.opacity(0.28)))
        } else {
            context.fill(path, with: screenOff)
        }
    }

    private func led(_ center: CGPoint, radius: CGFloat = 1.3, _ context: inout GraphicsContext) {
        let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        if online {
            var glow = context
            glow.addFilter(.shadow(color: ledOn.opacity(0.8), radius: 1.6))
            glow.fill(Path(ellipseIn: rect), with: .color(ledOn))
        } else {
            context.fill(Path(ellipseIn: rect), with: .color(ledOff))
        }
    }

    private func rr(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> Path {
        Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r, style: .continuous)
    }

    // MARK: Glyphs

    private func draw(in context: inout GraphicsContext) {
        switch kind {
        case .desktop:
            stroke(rr(3, 5, 26, 18, 2.5), &context)
            screen(rr(5.5, 7.5, 21, 13, 1), &context)
            line([CGPoint(x: 16, y: 23), CGPoint(x: 16, y: 26.5)], &context)
            line([CGPoint(x: 10.5, y: 27), CGPoint(x: 21.5, y: 27)], &context, width: 2)
        case .laptop:
            stroke(rr(6, 6, 20, 15, 2), &context)
            screen(rr(8.2, 8.2, 15.6, 10.6, 0.8), &context)
            var base = Path()
            base.move(to: CGPoint(x: 3, y: 22.5))
            base.addLine(to: CGPoint(x: 29, y: 22.5))
            base.addLine(to: CGPoint(x: 27, y: 26))
            base.addLine(to: CGPoint(x: 5, y: 26))
            base.closeSubpath()
            stroke(base, &context, width: 1.5)
        case .phone:
            stroke(rr(10, 3, 12, 26, 3.2), &context)
            screen(rr(11.6, 6.2, 8.8, 19.6, 1.2), &context)
            line([CGPoint(x: 14.5, y: 4.7), CGPoint(x: 17.5, y: 4.7)], &context, width: 1.2)
        case .tablet:
            stroke(rr(5.5, 4, 21, 25, 3), &context)
            screen(rr(7.8, 6.6, 16.4, 19.8, 1.2), &context)
        case .tv:
            stroke(rr(2, 5.5, 28, 18, 2), &context)
            screen(rr(4, 7.5, 24, 14, 0.8), &context)
            line([CGPoint(x: 8.5, y: 23.5), CGPoint(x: 6.5, y: 27.5)], &context)
            line([CGPoint(x: 23.5, y: 23.5), CGPoint(x: 25.5, y: 27.5)], &context)
        case .printer:
            stroke(rr(9, 3, 14, 8, 1), &context)
            stroke(rr(4, 10, 24, 12, 3), &context)
            stroke(rr(8.5, 21, 15, 7, 1), &context)
            screen(rr(17, 13, 8, 4.5, 0.8), &context)
            led(CGPoint(x: 8.5, y: 15.2), radius: 1.2, &context)
        case .router:
            line([CGPoint(x: 8, y: 16), CGPoint(x: 6, y: 5)], &context)
            line([CGPoint(x: 24, y: 16), CGPoint(x: 26, y: 5)], &context)
            stroke(rr(3, 15.5, 26, 10, 3), &context)
            for x in [9.0, 13.3, 17.6, 21.9] { led(CGPoint(x: x, y: 20.5), &context) }
        case .camera:
            line([CGPoint(x: 11, y: 20), CGPoint(x: 11, y: 26)], &context)
            line([CGPoint(x: 6.5, y: 27), CGPoint(x: 15.5, y: 27)], &context, width: 2)
            stroke(rr(3, 8.5, 20, 11.5, 3.5), &context)
            let lens = Path(ellipseIn: CGRect(x: 18.5, y: 9.5, width: 10, height: 10))
            stroke(lens, &context, width: 1.5)
            screen(Path(ellipseIn: CGRect(x: 20.8, y: 11.8, width: 5.4, height: 5.4)), &context)
            led(CGPoint(x: 7, y: 12.5), radius: 1, &context)
        case .nas:
            stroke(rr(7, 3, 18, 26, 3), &context)
            stroke(rr(10, 6.5, 12, 5, 1), &context, width: 1.3)
            stroke(rr(10, 13.5, 12, 5, 1), &context, width: 1.3)
            for x in [12.0, 16.0, 20.0] { led(CGPoint(x: x, y: 23.5), &context) }
        case .iot:
            stroke(Path(ellipseIn: CGRect(x: 5, y: 5, width: 22, height: 22)), &context)
            var ring = Path(ellipseIn: CGRect(x: 10, y: 10, width: 12, height: 12))
            ring = ring.strokedPath(StrokeStyle(lineWidth: 3))
            screen(ring, &context)
            led(CGPoint(x: 16, y: 16), radius: 1.6, &context)
        case .unknown:
            stroke(rr(5, 5, 22, 22, 5), &context)
            let inner = rr(8.5, 8.5, 15, 15, 2.5)
            screen(inner, &context)
            let text = Text("?").font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(online ? Color.white : Color.secondary)
            context.draw(text, at: CGPoint(x: 16, y: 16))
        }
    }
}

#Preview {
    VStack(spacing: 16) {
        ForEach([true, false], id: \.self) { online in
            HStack(spacing: 14) {
                ForEach(DeviceKind.allCases, id: \.self) { DeviceIcon(kind: $0, online: online, size: 40) }
            }
        }
    }
    .padding()
}
