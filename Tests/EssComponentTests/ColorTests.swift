import Foundation
import Testing

import TributariesUI

/// An HSV color as #rrggbb, rounding as Python's `round` does (half to even),
/// to compare with tributaries-base-components' `color_for`.
private func hex(hue: Double, saturation: Double, value: Double) -> String {
    let i = Int(hue * 6) % 6
    let f = hue * 6 - Double(Int(hue * 6))
    let (p, q, t) = (value * (1 - saturation), value * (1 - saturation * f), value * (1 - saturation * (1 - f)))
    let (r, g, b) = [(value, t, p), (q, value, p), (p, value, t), (p, q, value), (t, p, value), (value, p, q)][i]
    return "#" + [r, g, b].map { String(format: "%02x", Int(($0 * 255).rounded(.toNearestOrEven))) }.joined()
}

/// Regression tests from when this repo computed its own colors: the metronome now
/// takes them from TributariesUI's IDColor, and they must not change.
struct ColorTests {
    /// The same IDs and colors as tests/gui/test_view.py in tributaries-base-components,
    /// and the README example in tributaries-proto: change all of them together.
    @Test(arguments: [("d1", 22, "#f28f55"), ("w1", 100, "#89f255"), ("w2", 190, "#55d8f2")])
    func matchesTheOtherComponents(id: String, degrees: Int, color: String) {
        #expect(IDColor.hue(for: id) == Double(degrees) / 360)
        #expect(hex(hue: IDColor.hue(for: id), saturation: IDColor.saturation, value: IDColor.brightness) == color)
    }
}
