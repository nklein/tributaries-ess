/// How the world works. The app fills this in from the instance's configuration;
/// see `EssApp/Component.swift` for the schema and what each setting means.
///
/// Distances are in world units: the world is a unit square with its edges
/// wrapped around (a flat torus). Times are in model time units.
public struct EssSettings: Sendable, Equatable {
    /// A[i][j]: how much a creature gains per unit time from trait i meeting
    /// trait j, for T1–T5.
    public var payoff: [[Double]] = defaultPayoff
    /// J: how many draws from the species' traits each newborn averages, with
    /// the species' traits themselves as one more. 0 makes every member alike.
    public var samples: Int = 8
    /// Creatures this close are neighbors: they interact and crowd each other.
    public var radius: Double = 0.04
    /// Energy per unit time every creature loses when there are `capacity`
    /// creatures in all, in proportion to how many there are.
    public var crowding: Double = 0.1
    /// The number of creatures at which crowding costs `crowding`.
    public var capacity: Double = 1500
    /// Energy per unit time lost for each neighbor, on top.
    public var localCrowding: Double = 0.002
    /// Energy per unit time every creature spends just living.
    public var upkeep: Double = 0
    /// A creature with this much energy splits in two.
    public var birthEnergy: Double = 1
    /// Mean lifetime, in model time; 0 for creatures that only die of hunger.
    public var lifespan: Double = 40
    /// How fast creatures wander, in world units per unit time.
    public var speed: Double = 0.03
    /// How quickly a wanderer's heading drifts, in radians per √time.
    public var turn: Double = 2
    /// How fast a fully cohesive creature heads back toward its own kind.
    public var cohesion: Double = 0.06
    /// How many creatures a new species starts with.
    public var founders: Int = 20
    /// The most creatures there can be; births stop there.
    public var maxCreatures: Int = 3000

    public init() {}
}

/// Two evolutionarily stable mixes: an even blend of T1–T3, a rock–paper–scissors
/// cycle; and about half T4 (a producer) and half T5 (a scrounger).
///
/// The same layout as tributaries-base-components' ess-ode, with gentler wins
/// and losses in the cycle (1.0 and −0.4 rather than 3.2 and −2.9). With
/// creatures, a loss of −2.9 starves one within moments of meeting what beats
/// it, faster than anything can move or breed, so the cycle breaks up locally
/// and dies out.
public let defaultPayoff: [[Double]] = [
    [-0.1, 1.0, -0.4, -0.2, -0.2],
    [-0.4, -0.1, 1.0, -0.2, -0.2],
    [1.0, -0.4, -0.1, -0.2, -0.2],
    [-0.2, -0.2, -0.2, 0.15, 0.05],
    [-0.2, -0.2, -0.2, 0.60, -0.40],
]

/// Traits that enter the payoff matrix: T1–T5. The sixth is cohesion.
public let payoffTraits = 5

/// Every trait, T1–T6.
public let traitCount = 6
