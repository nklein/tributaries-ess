import CoreGraphics
import EssCore
import Foundation
import Synchronization
import TributariesKit
import TributariesUI

private func number(_ value: Double, _ description: String, min: Double? = nil, max: Double? = nil, above: Double? = nil) -> JSONValue {
    var fields: [String: JSONValue] = ["type": "number", "default": .number(value), "description": .string(description)]
    if let min { fields["minimum"] = .number(min) }
    if let max { fields["maximum"] = .number(max) }
    if let above { fields["exclusiveMinimum"] = .number(above) }
    return .object(fields)
}

private func integer(_ value: Int, _ description: String, min: Int, max: Int) -> JSONValue {
    [
        "type": "integer", "default": .number(Double(value)), "minimum": .number(Double(min)),
        "maximum": .number(Double(max)), "description": .string(description),
    ]
}

/// The configuration schema. `settings(from:)` reads it into `EssSettings`.
let schema: JSONValue = {
    let d = EssSettings()
    return [
        "type": "object",
        "additionalProperties": false,
        "properties": [
            "rate_hz": number(10, "Output frames (populations) per second.", max: 120, above: 0),
            "time_scale": number(1, "Model time units per second: how fast the world runs.", min: 0, max: 20),
            "payoff": [
                "type": "array",
                "default": .array(d.payoff.map { .array($0.map(JSONValue.number)) }),
                "description": .string(
                    "A 5×5 matrix of numbers. A[i][j]: how much a creature gains per unit time from its trait i "
                        + "meeting trait j, for T1–T5 (inputs 1–5; input 6 is cohesion)."
                ),
            ],
            "samples": integer(d.samples, "J: how many draws from its species' traits a newborn averages, with the species' traits as one more. 0 makes every member alike.", min: 0, max: 64),
            "radius": number(d.radius, "How close creatures must be to meet, in world widths.", max: 0.25, above: 0),
            "crowding": number(d.crowding, "Energy per unit time every creature loses when there are `capacity` creatures in all, in proportion to how many there are.", min: 0),
            "capacity": number(d.capacity, "The number of creatures at which crowding costs `crowding`.", above: 0),
            "local_crowding": number(d.localCrowding, "Energy per unit time lost for each neighbor, on top.", min: 0),
            "upkeep": number(d.upkeep, "Energy per unit time every creature spends just living.", min: 0),
            "birth_energy": number(d.birthEnergy, "A creature with this much energy splits in two.", above: 0),
            "lifespan": number(d.lifespan, "Mean lifetime, in model time. 0 for creatures that only die of hunger.", min: 0),
            "speed": number(d.speed, "How fast creatures wander, in world widths per unit time.", min: 0),
            "turn": number(d.turn, "How quickly a wanderer's heading drifts, in radians per √time.", min: 0),
            "cohesion": number(d.cohesion, "How fast a fully cohesive creature (all T6) heads back toward its own kind.", min: 0),
            "founders": integer(d.founders, "How many creatures a new species starts with.", min: 1, max: 1000),
            "max_creatures": integer(d.maxCreatures, "The most creatures there can be; births stop there.", min: 1, max: 20000),
            "seed": [
                "type": ["integer", "null"], "default": .null,
                "description": "Seed for the world, applied at the next reset. Null for a different world every time.",
            ],
            "creature_px": number(3, "How big creatures are drawn, in pixels.", min: 1, max: 30),
            "trait_tint": [
                "type": "boolean", "default": false,
                "description": "Ring each creature with a blend of colors for its traits, showing how members of a species differ.",
            ],
            "legend": [
                "type": "boolean", "default": true,
                "description": "List each species and its population.",
            ],
        ],
    ]
}()

/// How the window draws.
struct Look: Sendable, Equatable {
    var creaturePixels = 3.0
    var traitTint = false
    var legend = true
}

/// Reads a configuration, already checked against `schema`. Throws
/// `ConfigError` for what the schema can't check: the payoff matrix's shape.
func settings(from config: [String: JSONValue]) throws -> (EssSettings, timeScale: Double, look: Look) {
    var s = EssSettings()
    guard case let .array(rows)? = config["payoff"], rows.count == payoffTraits else {
        throw ConfigError("payoff must be a list of \(payoffTraits) rows")
    }
    s.payoff = try rows.enumerated().map { i, row in
        guard case let .array(cells) = row, cells.count == payoffTraits else {
            throw ConfigError("payoff row \(i + 1) must have \(payoffTraits) numbers")
        }
        return try cells.map { cell in
            guard let n = cell.doubleValue, n.isFinite else {
                throw ConfigError("payoff row \(i + 1) has \(cell.serialized()), which is not a number")
            }
            return n
        }
    }
    func value(_ name: String, _ fallback: Double) -> Double { config[name]?.doubleValue ?? fallback }
    s.samples = Int(value("samples", Double(s.samples)))
    s.radius = value("radius", s.radius)
    s.crowding = value("crowding", s.crowding)
    s.capacity = value("capacity", s.capacity)
    s.localCrowding = value("local_crowding", s.localCrowding)
    s.upkeep = value("upkeep", s.upkeep)
    s.birthEnergy = value("birth_energy", s.birthEnergy)
    s.lifespan = value("lifespan", s.lifespan)
    s.speed = value("speed", s.speed)
    s.turn = value("turn", s.turn)
    s.cohesion = value("cohesion", s.cohesion)
    s.founders = Int(value("founders", Double(s.founders)))
    s.maxCreatures = Int(value("max_creatures", Double(s.maxCreatures)))
    var look = Look()
    look.creaturePixels = value("creature_px", look.creaturePixels)
    look.traitTint = config["trait_tint"]?.boolValue ?? look.traitTint
    look.legend = config["legend"]?.boolValue ?? look.legend
    return (s, value("time_scale", 1), look)
}

/// The ess factory. Each instance shows its view as a `.content` surface on
/// `surfaces`: a window of its own in the standalone app, a tab in the shared one.
public func makeEssSpec(surfaces: any SurfaceHost) -> FactorySpec {
    FactorySpec(
        name: "ess",
        description: "Creatures on a flat torus, one species per ID, competing through a 5×5 payoff matrix, "
            + "in a window of its own. Takes six trait weights per ID, such as proximity-weights/6's: T1–T5 "
            + "enter the payoff matrix, and T6 is cohesion. Outputs each species' population.",
        input: PortSpec(.single, 6),
        output: PortSpec(.single, 1),
        configSchema: schema,
        makeModel: { id in await EssModel.make(id: id, surfaces: surfaces) }
    )
}

/// One instance: a simulation and the view that shows it.
final class EssModel: Model {
    let id: String
    let simulation: Simulation
    let look = Mutex(Look())
    private let seed = Mutex<UInt64?>(nil)
    private let configured = Mutex(false)
    private let surfaces: (any SurfaceHost)?

    @MainActor
    static func make(id: String, surfaces: any SurfaceHost) -> EssModel {
        let model = EssModel(id: id, surfaces: surfaces)
        surfaces.show(Surface(id: id, preferredSize: CGSize(width: 700, height: 700)) { EssView(model: model) })
        return model
    }

    /// A model with no view, unless `surfaces` is given (see `make`).
    init(id: String, surfaces: (any SurfaceHost)? = nil) {
        self.id = id
        self.surfaces = surfaces
        self.simulation = Simulation(seed: UInt64.random(in: 0...UInt64.max))
    }

    func configure(_ config: [String: JSONValue]) throws {
        let (s, timeScale, look) = try settings(from: config)
        simulation.apply(s, timeScale: timeScale)
        self.look.withLock { $0 = look }
        seed.withLock { $0 = config["seed"]?.doubleValue.map { UInt64(max(0, $0)) } }
        // The first configuration's seed applies at once.
        if configured.withLock({ c in defer { c = true }; return !c }) { reset() }
    }

    func reset() {
        simulation.reset(seed: seed.withLock { $0 } ?? UInt64.random(in: 0...UInt64.max))
    }

    func runStateChanged(_ state: RunState) {
        simulation.setRunning(state == .running)
    }

    func advance(now: Double, inputs: [Snapshot?]) -> [EntryKey: [Double]]? {
        guard let input = inputs.first ?? nil else { return nil }  // no input yet: nothing to say
        var traits: [String: [Double]] = [:]
        for (key, values) in input.entries {
            if case let .single(id) = key { traits[id] = values }
        }
        let populations = simulation.setSpecies(traits)
        return Dictionary(uniqueKeysWithValues: populations.map { (EntryKey.single($0.key), [Double($0.value)]) })
    }

    func exit() async {
        simulation.stop()
        if let surfaces {
            await MainActor.run { [id] in surfaces.remove(id: id) }
        }
    }
}
