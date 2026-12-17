import AppKit
import EssCore
import Foundation
import SwiftUI
import Testing
import TributariesKit
import TributariesUI

@testable import EssComponent

private func config(_ text: String = "{}") throws -> [String: JSONValue] {
    try parseConfig(schema: schema, text: text)
}

struct ComponentTests {
    @Test func theSchemaIsOneTheKitCanEnforce() throws {
        try checkSchema(schema)
    }

    @Test func defaultsMatchTheCore() throws {
        let (s, timeScale, look) = try settings(from: try config())
        #expect(s == EssSettings())
        #expect(timeScale == 1)
        #expect(look == Look())
        #expect(try config()["rate_hz"] == 10)
    }

    @Test func readsEverySetting() throws {
        let (s, timeScale, look) = try settings(from: try config("""
            {"samples": 0, "radius": 0.1, "crowding": 0.2, "capacity": 500, "local_crowding": 0,
             "upkeep": 0.01, "birth_energy": 2, "lifespan": 0, "speed": 0.1, "turn": 1, "cohesion": 0.5,
             "founders": 5, "max_creatures": 100, "time_scale": 3, "creature_px": 5, "trait_tint": true,
             "legend": false}
            """))
        #expect(s.samples == 0 && s.radius == 0.1 && s.crowding == 0.2 && s.capacity == 500)
        #expect(s.localCrowding == 0 && s.upkeep == 0.01 && s.birthEnergy == 2 && s.lifespan == 0)
        #expect(s.speed == 0.1 && s.turn == 1 && s.cohesion == 0.5 && s.founders == 5 && s.maxCreatures == 100)
        #expect(timeScale == 3)
        #expect(look == Look(creaturePixels: 5, traitTint: true, legend: false))
    }

    @Test func thePayoffMustBeFiveByFiveNumbers() throws {
        let row = "[0, 0, 0, 0, 0]"
        let good = "{\"payoff\": [\(row), \(row), \(row), \(row), [1, 2, 3, 4, 5]]}"
        #expect(try settings(from: try config(good)).0.payoff[4] == [1, 2, 3, 4, 5])
        for bad in [
            "{\"payoff\": [\(row), \(row), \(row), \(row)]}",
            "{\"payoff\": [\(row), \(row), \(row), \(row), [1, 2, 3, 4]]}",
            "{\"payoff\": [\(row), \(row), \(row), \(row), [1, 2, 3, 4, \"x\"]]}",
            "{\"payoff\": [\(row), \(row), \(row), \(row), 5]}",
        ] {
            #expect(throws: ConfigError.self) { try settings(from: try config(bad)) }
        }
    }

    @Test func outputsEachSpeciesPopulation() throws {
        let model = EssModel(id: "ess#1")
        try model.configure(try config("{\"seed\": 1, \"founders\": 12}"))
        #expect(model.advance(now: 0, inputs: []) == nil)
        #expect(model.advance(now: 0, inputs: [nil]) == nil)
        let input = Snapshot(seq: 1, time: 0, entries: [.single("w1"): [0, 0, 0, 1, 0, 0], .single("w2"): [0, 0, 0, 0, 1, 0]])
        #expect(model.advance(now: 0, inputs: [input]) == [.single("w1"): [12], .single("w2"): [12]])
        // Nobody on camera: both species live on for now.
        #expect(model.advance(now: 0, inputs: [Snapshot(seq: 2, time: 0, entries: [:])])?.count == 2)
        model.reset()
        #expect(model.advance(now: 0, inputs: [Snapshot(seq: 3, time: 0, entries: [:])]) == [:])
        model.simulation.stop()
    }

    @Test func runsOnlyWhileRunning() async throws {
        let model = EssModel(id: "ess#1")
        try model.configure(try config("{\"seed\": 1, \"time_scale\": 10}"))
        _ = model.advance(now: 0, inputs: [Snapshot(seq: 1, time: 0, entries: [.single("p"): [0, 0, 0, 1, 0, 0]])])
        let before = model.simulation.picture().dots
        try await Task.sleep(for: .milliseconds(200))
        #expect(model.simulation.picture().dots == before)
        model.runStateChanged(.running)
        try await Task.sleep(for: .milliseconds(200))
        #expect(model.simulation.picture().dots != before)
        model.simulation.stop()
    }
}

@MainActor
struct EssViewTests {
    private func render(_ model: EssModel, to name: String) throws -> NSBitmapImageRep {
        let renderer = ImageRenderer(content: EssView(model: model).frame(width: 500, height: 500))
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        let bitmap = NSBitmapImageRep(cgImage: image)
        if let dir = ProcessInfo.processInfo.environment["ESS_TEST_IMAGES"] {
            try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name))
        }
        return bitmap
    }

    /// Colorful pixels with about an ID's hue. Hue rather than exact RGB,
    /// because the renderer may draw in another color space.
    private func pixels(_ bitmap: NSBitmapImageRep, of id: String) -> Int {
        let target = IDColor.hue(for: id)
        var count = 0
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide {
                guard let c = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                      c.saturationComponent > 0.4, c.brightnessComponent > 0.5
                else { continue }
                let d = abs(c.hueComponent - target)
                if min(d, 1 - d) < 0.04 { count += 1 }
            }
        }
        return count
    }

    @Test func drawsEachSpeciesInItsColor() throws {
        let model = EssModel(id: "ess#1")
        try model.configure(try parseConfig(schema: schema, text: "{\"seed\": 2, \"legend\": false, \"creature_px\": 4}"))
        let empty = try render(model, to: "empty.png")
        #expect(pixels(empty, of: "d1") == 0)

        _ = model.advance(now: 0, inputs: [Snapshot(seq: 1, time: 0, entries: [.single("d1"): [0, 0, 0, 1, 0, 0], .single("w1"): [0, 0, 0, 1, 0, 0]])])
        let both = try render(model, to: "two-species.png")
        #expect(pixels(both, of: "d1") > 100)
        #expect(pixels(both, of: "w1") > 100)
        model.simulation.stop()
    }
}
