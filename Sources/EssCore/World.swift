import Foundation

/// One creature. Its traits are fixed at birth.
public struct Creature: Sendable {
    /// Which species it belongs to: a token from `World`, not the species' ID.
    var species: Int
    public var x: Double
    public var y: Double
    var heading: Double
    public var energy: Double
    /// T1–T6, summing to 1. Lane 5 is cohesion; lanes 6 and 7 are unused.
    public var traits: SIMD8<Double>
    /// T1–T5 rescaled to sum to 1: what enters the payoff matrix.
    var mix: SIMD8<Double>

    public var cohesion: Double { traits[5] }
}

/// What the window draws for one creature.
public struct Dot: Sendable, Equatable {
    public var x: Double
    public var y: Double
    /// The species' ID, which gives its color.
    public var species: String
    public var traits: SIMD8<Double>
}

/// One species, as the output and the legend show it.
public struct SpeciesSummary: Sendable, Equatable {
    public var id: String
    public var population: Int
    /// Its ID is in the latest input.
    public var present: Bool
    /// It died out while its ID was present, and won't come back.
    public var extinct: Bool
}

private struct Species {
    var id: String
    var traits: SIMD8<Double>
    var present = true
    var extinct = false
    var population = 0
}

/// The creatures and their species, on a unit square with wrapped edges.
///
/// Each species is one input ID, with six trait weights. Every step, each
/// creature meets the others within `radius`, and gains energy at the rate
///
///     mixᵀ A m̄ − localCrowding · (neighbors) − crowding · (creatures) / capacity − upkeep
///
/// where m̄ is the average mix of itself and its neighbors. Crowding is mostly
/// global, as in the equation version: a newcomer has to land among residents
/// to meet them, so crowding them locally would punish exactly what lets a
/// mix like the three-way cycle get going. At `birthEnergy` it
/// splits in two; at no energy it dies, and it may die of old age. A newborn's
/// traits are drawn from its species' current traits, so a species changes
/// over generations as its person moves. Cohesion (T6) pulls a creature toward
/// others of its species nearby.
///
/// Species come and go like this:
/// - A new ID arrives as `founders` creatures, scattered among the creatures
///   already here, or clustered at a random spot in an empty world.
/// - An ID that leaves the input keeps its species going, with its last traits,
///   until it dies out. Then the species is gone.
/// - A species that dies out while its ID is still in the input stays, at 0,
///   and isn't brought back. Its ID must leave and a new one come.
///
/// Not thread-safe: the app keeps it behind a lock.
public struct World: Sendable {
    public var settings: EssSettings
    public private(set) var creatures: [Creature] = []
    private var species: [Int: Species] = [:]
    private var tokens: [String: Int] = [:]
    private var nextToken = 0
    private var rng: SplitMix64

    /// The longest step taken at once. Longer ones are split up.
    static let maxSubstep = 0.05

    public init(settings: EssSettings = EssSettings(), seed: UInt64) {
        self.settings = settings
        self.rng = SplitMix64(seed: seed)
    }

    /// Removes every creature and species, and reseeds.
    public mutating func reset(seed: UInt64) {
        creatures = []
        species = [:]
        tokens = [:]
        rng = SplitMix64(seed: seed)
    }

    // MARK: Species

    /// The latest input: six trait weights per ID. New IDs found species; IDs
    /// that are missing leave theirs to live on with their last traits.
    public mutating func setSpecies(_ input: [String: [Double]]) {
        for token in species.keys { species[token]!.present = false }
        for (id, values) in input.sorted(by: { $0.key < $1.key }) {
            let traits = normalized(values)
            if let token = tokens[id] {
                species[token]!.present = true
                species[token]!.traits = traits
            } else {
                found(id, traits)
            }
        }
        bookkeep()
    }

    private mutating func found(_ id: String, _ traits: SIMD8<Double>) {
        let token = nextToken
        nextToken += 1
        tokens[id] = token
        species[token] = Species(id: id, traits: traits)
        // Founders arrive scattered among the creatures already here, as
        // newcomers invading the residents. In an empty world, they cluster.
        let residents = creatures.count
        let (cx, cy) = (rng.unit(), rng.unit())
        let room = max(0, settings.maxCreatures - creatures.count)
        for _ in 0..<min(settings.founders, room) {
            var (x, y) = (cx, cy)
            var spread = 0.05
            if residents > 0 {
                let host = creatures[Int(rng.unit() * Double(residents))]
                (x, y) = (host.x, host.y)
                spread = 0.5 * settings.radius
            }
            x = wrap(x + spread * rng.gaussian())
            y = wrap(y + spread * rng.gaussian())
            creatures.append(newborn(token, traits, x: x, y: y, energy: settings.birthEnergy / 2))
        }
    }

    /// Weights clipped at 0 and scaled to sum to 1; all zeros becomes even.
    private func normalized(_ values: [Double]) -> SIMD8<Double> {
        var v = SIMD8<Double>(repeating: 0)
        for i in 0..<min(traitCount, values.count) { v[i] = max(0, values[i].isFinite ? values[i] : 0) }
        let sum = v.sum()
        if sum <= 0 {
            for i in 0..<traitCount { v[i] = 1 / Double(traitCount) }
            return v
        }
        return v / sum
    }

    /// A newborn of `token`: its traits average the species' traits with J
    /// draws from them, so it's never pure but varies around its species.
    private mutating func newborn(_ token: Int, _ traits: SIMD8<Double>, x: Double, y: Double, energy: Double) -> Creature {
        var own = traits
        let weights = (0..<traitCount).map { traits[$0] }
        for _ in 0..<settings.samples { own[rng.pick(weights)] += 1 }
        own /= Double(settings.samples + 1)
        var mix = own
        mix[5] = 0
        mix[6] = 0
        mix[7] = 0
        let sum = mix.sum()
        if sum > 0 {
            mix /= sum
        } else {
            for i in 0..<payoffTraits { mix[i] = 1 / Double(payoffTraits) }
        }
        return Creature(
            species: token, x: x, y: y, heading: 2 * .pi * rng.unit(), energy: energy, traits: own, mix: mix)
    }

    // MARK: Stepping

    /// Moves the world on by `dt` model time units.
    public mutating func step(_ dt: Double) {
        guard dt > 0 else { return }
        var remaining = dt
        while remaining > 1e-12 {
            let h = min(remaining, Self.maxSubstep)
            substep(h)
            remaining -= h
        }
        bookkeep()
    }

    private mutating func substep(_ h: Double) {
        let n = creatures.count
        guard n > 0 else { return }
        let s = settings
        let r = s.radius
        let near2 = r * r
        let kin2 = 4 * near2  // cohesion looks twice as far
        let personal2 = 0.1 * near2

        // A grid of cells at least `radius` across, each listing its creatures.
        let cells = max(1, min(256, Int(1 / r)))
        var heads = [Int](repeating: -1, count: cells * cells)
        var next = [Int](repeating: -1, count: n)
        func cell(_ v: Double) -> Int { min(cells - 1, max(0, Int(v * Double(cells)))) }
        for i in 0..<n {
            let c = cell(creatures[i].y) * cells + cell(creatures[i].x)
            next[i] = heads[c]
            heads[c] = i
        }
        let reach = Int((2 * r * Double(cells)).rounded(.up))
        let span = min(cells, 2 * reach + 1)  // never visit a cell twice

        let crowded = s.crowding * Double(n) / s.capacity
        let rows = (0..<payoffTraits).map { k in
            var row = SIMD8<Double>(repeating: 0)
            for j in 0..<payoffTraits { row[j] = s.payoff[k][j] }
            return row
        }

        var rates = [Double](repeating: 0, count: n)
        var pulls = [(Double, Double)](repeating: (0, 0), count: n)
        for i in 0..<n {
            let me = creatures[i]
            var sum = me.mix
            var neighbors = 0
            var kin = (x: 0.0, y: 0.0, n: 0)
            var push = (x: 0.0, y: 0.0)
            let (cx, cy) = (cell(me.x), cell(me.y))
            for oy in 0..<span {
                let row = ((cy - reach + oy) % cells + cells) % cells
                for ox in 0..<span {
                    var j = heads[row * cells + ((cx - reach + ox) % cells + cells) % cells]
                    while j >= 0 {
                        defer { j = next[j] }
                        if j == i { continue }
                        let other = creatures[j]
                        let dx = delta(other.x - me.x)
                        let dy = delta(other.y - me.y)
                        let d2 = dx * dx + dy * dy
                        if d2 < near2 {
                            sum += other.mix
                            neighbors += 1
                            if d2 < personal2, d2 > 0 {
                                let d = d2.squareRoot()
                                push.x -= dx / d
                                push.y -= dy / d
                            }
                        }
                        if other.species == me.species, d2 < kin2 {
                            kin.x += dx
                            kin.y += dy
                            kin.n += 1
                        }
                    }
                }
            }
            let mean = sum / Double(neighbors + 1)
            var am = SIMD8<Double>(repeating: 0)
            for k in 0..<payoffTraits { am[k] = (rows[k] * mean).sum() }
            rates[i] = (me.mix * am).sum() - s.localCrowding * Double(neighbors) - crowded - s.upkeep

            var pull = (x: 0.0, y: 0.0)
            if kin.n > 0, let unit = unitVector(kin.x, kin.y) {
                pull.x += s.cohesion * me.cohesion * unit.x
                pull.y += s.cohesion * me.cohesion * unit.y
            }
            if let unit = unitVector(push.x, push.y) {
                pull.x += s.speed * unit.x
                pull.y += s.speed * unit.y
            }
            pulls[i] = pull
        }

        let jitter = s.turn * h.squareRoot()
        let deathChance = s.lifespan > 0 ? h / s.lifespan : 0
        var survivors: [Creature] = []
        survivors.reserveCapacity(n)
        for i in 0..<n {
            var c = creatures[i]
            c.energy += rates[i] * h
            if c.energy <= 0 || (deathChance > 0 && rng.unit() < deathChance) { continue }
            c.heading += jitter * rng.gaussian()
            c.x = wrap(c.x + (s.speed * cos(c.heading) + pulls[i].0) * h)
            c.y = wrap(c.y + (s.speed * sin(c.heading) + pulls[i].1) * h)
            survivors.append(c)
        }

        var born: [Creature] = []
        for i in survivors.indices where survivors[i].energy >= s.birthEnergy {
            guard survivors.count + born.count < s.maxCreatures,
                  let traits = species[survivors[i].species]?.traits
            else {
                survivors[i].energy = s.birthEnergy  // no room: wait at the threshold
                continue
            }
            survivors[i].energy /= 2
            let parent = survivors[i]
            let x = wrap(parent.x + 0.3 * r * rng.gaussian())
            let y = wrap(parent.y + 0.3 * r * rng.gaussian())
            born.append(newborn(parent.species, traits, x: x, y: y, energy: parent.energy))
        }
        creatures = survivors + born
    }

    /// Counts each species, marks the ones that died out while present, and
    /// drops the ones that died out after their ID left.
    private mutating func bookkeep() {
        for token in species.keys { species[token]!.population = 0 }
        for c in creatures { species[c.species]?.population += 1 }
        for (token, sp) in species where sp.population == 0 {
            if sp.present {
                species[token]!.extinct = true
            } else {
                species[token] = nil
                tokens[sp.id] = nil
            }
        }
    }

    // MARK: Reading

    /// Every species, by ID.
    public func summaries() -> [SpeciesSummary] {
        species.values
            .map { SpeciesSummary(id: $0.id, population: $0.population, present: $0.present, extinct: $0.extinct) }
            .sorted { $0.id < $1.id }
    }

    /// Each species' population, by ID: the output.
    public func populations() -> [String: Int] {
        Dictionary(uniqueKeysWithValues: species.values.map { ($0.id, $0.population) })
    }

    /// Every creature, for drawing.
    public func dots() -> [Dot] {
        let ids = species.mapValues(\.id)
        return creatures.map { Dot(x: $0.x, y: $0.y, species: ids[$0.species] ?? "", traits: $0.traits) }
    }
}

/// A coordinate wrapped into [0, 1).
func wrap(_ v: Double) -> Double {
    let w = v - v.rounded(.down)
    return w < 1 ? w : 0
}

/// The shortest signed difference between two coordinates on the torus.
func delta(_ d: Double) -> Double {
    d - d.rounded()
}

private func unitVector(_ x: Double, _ y: Double) -> (x: Double, y: Double)? {
    let length = (x * x + y * y).squareRoot()
    return length > 1e-12 ? (x / length, y / length) : nil
}
