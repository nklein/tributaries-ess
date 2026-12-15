import Foundation
import Testing

@testable import EssCore

/// An HSV color as #rrggbb, rounding as Python's `round` does (half to even),
/// to compare with tributaries-base-components' `color_for`.
private func hex(hue: Double, saturation: Double, value: Double) -> String {
    let i = Int(hue * 6) % 6
    let f = hue * 6 - Double(Int(hue * 6))
    let (p, q, t) = (value * (1 - saturation), value * (1 - saturation * f), value * (1 - saturation * (1 - f)))
    let (r, g, b) = [(value, t, p), (q, value, p), (p, value, t), (p, q, value), (t, p, value), (value, p, q)][i]
    return "#" + [r, g, b].map { String(format: "%02x", Int(($0 * 255).rounded(.toNearestOrEven))) }.joined()
}

struct ColorTests {
    @Test func crc32MatchesTheStandardCheckValue() {
        #expect(crc32("123456789") == 0xCBF4_3926)
        #expect(crc32("") == 0)
    }

    /// The same IDs and colors as tests/gui/test_view.py in tributaries-base-components,
    /// and the README example in tributaries-proto: change all of them together.
    @Test(arguments: [("d1", 22, "#f28f55"), ("w1", 100, "#89f255"), ("w2", 190, "#55d8f2")])
    func matchesTheOtherComponents(id: String, degrees: Int, color: String) {
        #expect(hue(for: id) == Double(degrees) / 360)
        #expect(hex(hue: hue(for: id), saturation: idSaturation, value: idBrightness) == color)
    }
}
