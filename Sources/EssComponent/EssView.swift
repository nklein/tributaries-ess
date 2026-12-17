import AppKit
import EssCore
import SwiftUI

/// The world as a square, redrawn each display frame: each creature a dot in its
/// species' color. The world wraps around, so a creature leaving one edge comes
/// back at the opposite one.
struct EssView: View {
    let model: EssModel

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                // Reading the date is what makes SwiftUI redraw every frame.
                _ = timeline.date
                draw(in: &context, size: size)
            }
        }
        .background(.black)
    }

    func draw(in context: inout GraphicsContext, size: CGSize) {
        let (dots, species) = model.simulation.picture()
        let look = model.look.withLock { $0 }
        let side = min(size.width, size.height)
        let origin = CGPoint(x: (size.width - side) / 2, y: (size.height - side) / 2)
        let world = CGRect(origin: origin, size: CGSize(width: side, height: side))
        context.stroke(Path(world), with: .color(.white.opacity(0.15)), lineWidth: 1)

        let r = look.creaturePixels
        // One path per species, filled once: far quicker than a fill per creature.
        var paths: [Double: Path] = [:]
        for dot in dots {
            let p = CGPoint(x: origin.x + dot.x * side, y: origin.y + dot.y * side)
            paths[dot.hue, default: Path()].addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
        }
        for (hue, path) in paths {
            context.fill(path, with: .color(Color(hue: hue, saturation: idSaturation, brightness: idBrightness)))
        }
        if look.traitTint {
            for dot in dots {
                let p = CGPoint(x: origin.x + dot.x * side, y: origin.y + dot.y * side)
                let ring = Path(ellipseIn: CGRect(x: p.x - r - 1.5, y: p.y - r - 1.5, width: 2 * r + 3, height: 2 * r + 3))
                context.stroke(ring, with: .color(traitColor(dot.traits)), lineWidth: 1.5)
            }
        }

        var lines: [Text] = []
        if !model.simulation.isRunning { lines.append(Text("\(model.id) · paused").foregroundStyle(.gray)) }
        if look.legend {
            for s in species {
                let color = Color(hue: hue(for: s.id), saturation: idSaturation, brightness: idBrightness)
                let note = s.extinct ? " · died out" : s.present ? "" : " · left"
                lines.append(Text("● ").foregroundStyle(color) + Text("\(s.id)  \(s.population)\(note)").foregroundStyle(.gray))
            }
        }
        for (n, line) in lines.enumerated() {
            context.draw(line.font(.caption.monospacedDigit()), at: CGPoint(x: 8, y: 8 + 16 * CGFloat(n)), anchor: .topLeading)
        }
    }
}

/// A blend of one color per trait, weighted by the traits: T1–T6 at hues 0°,
/// 60°, …, 300°. Only for showing how members of a species differ; the traits
/// themselves are never named.
func traitColor(_ traits: SIMD8<Double>) -> Color {
    var (r, g, b) = (0.0, 0.0, 0.0)
    for i in 0..<traitCount {
        let c = NSColor(hue: CGFloat(i) / CGFloat(traitCount), saturation: 0.9, brightness: 1, alpha: 1)
        r += traits[i] * c.redComponent
        g += traits[i] * c.greenComponent
        b += traits[i] * c.blueComponent
    }
    return Color(red: r, green: g, blue: b)
}

/// An instance's window. The control plane decides when it goes, so it has no
/// close button.
@MainActor
final class EssWindow {
    private static var opened = 0
    private let window: NSWindow

    init(model: EssModel) {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 700, height: 700),
            styleMask: [.titled, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = model.id
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: EssView(model: model))
        window.center()
        let offset = CGFloat(Self.opened % 8) * 30
        window.setFrameOrigin(NSPoint(x: window.frame.origin.x + offset, y: window.frame.origin.y - offset))
        Self.opened += 1
        // Show it even if the app isn't active, as when started from a script.
        window.orderFrontRegardless()
        NSApp.activate()
    }

    func close() {
        window.close()
    }
}
