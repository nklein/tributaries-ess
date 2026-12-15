import Testing

@testable import EssCore

let T1: [Double] = [1, 0, 0, 0, 0, 0]
let T2: [Double] = [0, 1, 0, 0, 0, 0]
let T3: [Double] = [0, 0, 1, 0, 0, 0]
let T4: [Double] = [0, 0, 0, 1, 0, 0]
let T5: [Double] = [0, 0, 0, 0, 1, 0]
let cycleMiddle: [Double] = [1.0 / 3, 1.0 / 3, 1.0 / 3, 0, 0, 0]
let even = [Double](repeating: 1.0 / 6, count: 6)

/// Mostly `v`, with a little of every trait, as proximity-weights gives
/// someone standing near one point.
func near(_ v: [Double]) -> [Double] { v.map { 0.85 * $0 + 0.15 / 6 } }

/// A world of about a fifth the creatures, so the tests run quickly in debug
/// builds. Creatures reach farther and move faster to make up for it, so each
/// still has about as many neighbors: a scrounger with no producers nearby
/// starves, so density matters.
func smallWorld(seed: UInt64 = 7) -> World {
    var settings = EssSettings()
    settings.capacity = 300
    settings.radius = 0.09
    settings.speed = 0.06
    settings.maxCreatures = 1000
    return World(settings: settings, seed: seed)
}

func run(_ world: inout World, _ input: [String: [Double]], for time: Double) -> [String: Int] {
    world.setSpecies(input)
    world.step(time)
    return world.populations()
}

struct LifecycleTests {
    @Test func aNewIDFoundsASpecies() {
        var world = smallWorld()
        world.setSpecies(["a": T4])
        #expect(world.populations() == ["a": 20])
        #expect(world.summaries() == [SpeciesSummary(id: "a", population: 20, present: true, extinct: false)])
    }

    @Test func foundersArriveAmongResidents() {
        var world = smallWorld()
        world.setSpecies(["a": T4])
        let residents = world.creatures
        world.setSpecies(["a": T4, "b": T4])
        let newcomers = world.creatures.dropFirst(residents.count)
        for c in newcomers {
            let nearest = residents.map { r in
                let dx = delta(r.x - c.x), dy = delta(r.y - c.y)
                return (dx * dx + dy * dy).squareRoot()
            }.min()!
            #expect(nearest < 3 * world.settings.radius)
        }
    }

    @Test func aSpeciesOutlivesItsIDThenGoes() {
        var world = smallWorld()
        _ = run(&world, ["p": near(T4)], for: 20)
        let alive = run(&world, [:], for: 1)
        #expect(alive["p", default: 0] > 0)
        #expect(world.summaries().first?.present == false)

        // Starve it: nothing gains from T4 with this matrix.
        world.settings.payoff = Array(repeating: Array(repeating: -5, count: 5), count: 5)
        #expect(run(&world, [:], for: 5) == [:])
    }

    @Test func aSpeciesThatDiesOutStaysAtZeroWhileItsIDStays() {
        var world = smallWorld()
        #expect(run(&world, ["s": T5], for: 30) == ["s": 0])
        #expect(world.summaries().first?.extinct == true)
        // Moving to a viable spot doesn't bring it back.
        #expect(run(&world, ["s": cycleMiddle], for: 10) == ["s": 0])
        // Leaving and coming back as the same ID is a new species.
        _ = run(&world, [:], for: 0.1)
        #expect(world.populations() == [:])
        world.setSpecies(["s": T4])
        #expect(world.populations() == ["s": 20])
    }

    @Test func resetClearsEverything() {
        var world = smallWorld()
        _ = run(&world, ["a": T4], for: 5)
        world.reset(seed: 1)
        #expect(world.creatures.isEmpty)
        #expect(world.populations() == [:])
    }

    @Test func neverMoreThanMaxCreatures() {
        var world = smallWorld()
        world.settings.maxCreatures = 50
        world.settings.crowding = 0
        world.settings.lifespan = 0
        world.setSpecies(["a": T4, "b": T4, "c": T4])
        #expect(world.creatures.count == 50)
        world.step(30)
        #expect(world.creatures.count <= 50)
    }

    @Test func theSameSeedPlaysOutTheSameWay() {
        var a = smallWorld(seed: 3)
        var b = smallWorld(seed: 3)
        #expect(run(&a, ["p": near(T4), "s": near(T5)], for: 20) == run(&b, ["p": near(T4), "s": near(T5)], for: 20))
        #expect(a.dots() == b.dots())
    }
}

struct TraitTests {
    @Test func withNoDrawsEveryMemberIsLikeItsSpecies() {
        var world = smallWorld()
        world.settings.samples = 0
        world.setSpecies(["a": [2, 1, 1, 0, 0, 0]])
        for c in world.creatures {
            #expect(abs(c.traits[0] - 0.5) < 1e-12 && abs(c.traits[1] - 0.25) < 1e-12)
            #expect(abs(c.mix.sum() - 1) < 1e-12)
        }
    }

    @Test func membersVaryAroundTheirSpecies() {
        var world = smallWorld()
        world.settings.founders = 2000
        world.settings.maxCreatures = 2000
        let species: [Double] = [0.5, 0.1, 0.1, 0.1, 0.1, 0.1]
        world.setSpecies(["a": species])
        let n = Double(world.creatures.count)
        for i in 0..<6 {
            let mean = world.creatures.map { $0.traits[i] }.reduce(0, +) / n
            #expect(abs(mean - species[i]) < 0.01)
        }
        // J = 8 draws plus the species itself: spread √J·√(p(1−p))/(J+1).
        let spread = world.creatures.map { ($0.traits[0] - 0.5) * ($0.traits[0] - 0.5) }.reduce(0, +) / n
        #expect(abs(spread.squareRoot() - 8.0.squareRoot() * 0.5 / 9) < 0.01)
        // Never pure, and the payoff mix always exists.
        #expect(world.creatures.allSatisfy { $0.traits[0] >= 0.5 / 9 - 1e-12 && abs($0.mix.sum() - 1) < 1e-9 })
    }

    @Test func cohesionTakesWeightFromThePayoffTraitsButNotFromTheMix() {
        var world = smallWorld()
        world.settings.samples = 0
        world.setSpecies(["a": [0.25, 0.25, 0, 0, 0, 0.5]])
        let c = world.creatures[0]
        #expect(c.cohesion == 0.5)
        #expect(c.mix[0] == 0.5 && c.mix[1] == 0.5 && c.mix[5] == 0)
    }

    @Test func badWeightsBecomeAnEvenMix() {
        var world = smallWorld()
        world.settings.samples = 0
        world.setSpecies(["a": [-1, 0, .nan, 0, 0, 0]])
        #expect(abs(world.creatures[0].traits[0] - 1.0 / 6) < 1e-12)
    }
}

/// The behaviors in the design: which trait combinations hold, swing, or die out.
/// Each runs with two seeds; four seeds behaved alike when the defaults were chosen.
struct DynamicsTests {
    @Test(arguments: [7, 11] as [UInt64])
    func aLoneCycleCornerDiesOut(seed: UInt64) {
        var world = smallWorld(seed: seed)
        #expect(run(&world, ["a": near(T1)], for: 60) == ["a": 0])
    }

    @Test(arguments: [7, 11] as [UInt64])
    func theMiddleOfTheCycleHolds(seed: UInt64) {
        var world = smallWorld(seed: seed)
        #expect(run(&world, ["a": near(cycleMiddle)], for: 150)["a", default: 0] > 150)
    }

    /// Usually, but not always: with a few dozen of each, one sometimes dies out
    /// by chance, and the other two follow.
    @Test func threeCornersUsuallySurviveTogether() {
        let survived = ([7, 11, 12, 13, 14] as [UInt64]).filter { seed in
            var world = smallWorld(seed: seed)
            let out = run(&world, ["a": near(T1), "b": near(T2), "c": near(T3)], for: 150)
            return out.values.allSatisfy { $0 > 10 }
        }
        #expect(survived.count >= 4)
    }

    @Test(arguments: [7, 11] as [UInt64])
    func aLoneScroungerDiesButProducerAndScroungerCoexist(seed: UInt64) {
        var world = smallWorld(seed: seed)
        #expect(run(&world, ["s": near(T5)], for: 30) == ["s": 0])
        var pair = smallWorld(seed: seed)
        let out = run(&pair, ["p": near(T4), "s": near(T5)], for: 150)
        #expect(out["p", default: 0] > 30 && out["s", default: 0] > 30)
    }

    @Test(arguments: [7, 11] as [UInt64])
    func anEvenMixDiesOut(seed: UInt64) {
        var world = smallWorld(seed: seed)
        #expect(run(&world, ["e": even], for: 250) == ["e": 0])
    }
}

struct GeometryTests {
    @Test func wrapAndDelta() {
        #expect(wrap(1.25) == 0.25)
        #expect(wrap(-0.25) == 0.75)
        #expect(wrap(-1e-18) < 1)
        #expect(abs(delta(0.9) - -0.1) < 1e-12)
        #expect(abs(delta(-0.9) - 0.1) < 1e-12)
    }
}
