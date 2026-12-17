# tributaries-ess

A [Tributaries](https://github.com/nklein/tributaries-proto) model, in Swift, for
showing evolutionarily stable strategies. Each input ID is a species, such as one
person on camera. Its six values are trait weights, as
[tributaries-base-components](https://github.com/nklein/tributaries-base-components)'
`proximity-weights/6` gives from where the person stands. Each instance opens a
window of creatures wandering a flat torus, colored by species, and outputs each
species' population.

```mermaid
flowchart LR
  cam["dots (or a camera)"] --> |"(x, y)"| prox["proximity-weights/6"]
  prox --> |"6 trait weights"| ess
  ess --> |"population"| ts["timeseries/single/1"]
  ess --> |"population"| pie["pie/single/1"]
```

## The model

Traits T1–T5 meet through a 5×5 payoff matrix; T6 is cohesion. Creatures within
`radius` of each other are neighbors. Each gains energy at

    mixᵀ A m̄ − crowding · (creatures) / capacity − local_crowding · (neighbors) − upkeep

where `mix` is its own T1–T5 and m̄ is the average of its own and its neighbors'. At
`birth_energy` it splits in two; with no energy, it dies, and it may also die of old
age. A newborn's traits average its species' traits with `samples` draws from them,
so members of a species vary around it. Cohesion pulls a creature toward others of
its species, which changes whom it meets.

The default matrix has two stable mixes:

- **T1–T3, a cycle:** each does well next to the one after it and badly next to the
  one before. An even blend of the three holds, as does three species, one on each.
  Any one of them alone dies out.
- **T4 and T5, producer and scrounger:** T4 can live alone; T5 lives off T4 and dies
  out alone. Together they coexist.

Anything far from both, such as an even mix of every trait, dies out.

Species come and go like this:

- A new ID arrives as `founders` creatures, scattered among the creatures already
  there, as newcomers invading the residents.
- An ID that leaves keeps its species going, with its last traits, until it dies out.
- A species that dies out while its ID is still there stays in the output at 0 and
  isn't brought back. To try again, the person leaves and comes back as a new ID.

It is also a library, `EssComponent`, which
[tributaries-app](https://github.com/nklein/tributaries-app) shows as a tab on macOS
and iPadOS: `makeEssSpec(surfaces:)` gives the factory.

## Running it

You need macOS 15 or later and Xcode or its command-line tools.

```sh
swift run -c release ess --registry localhost:5700
```

The first build downloads the dependencies, including
[tributaries-swift-kit](https://github.com/nklein/tributaries-swift-kit) and the
generated protocol code from the Buf Schema Registry. SwiftPM warns that the Buf
archives are "not signed". That's expected: the BSR doesn't sign them. Build for
release: the simulation is several times slower in a debug build.

| Flag | Environment variable | Default |
|---|---|---|
| `--registry` | `TRIBUTARIES_REGISTRY` | `localhost:5700` |
| `--listen` | `TRIBUTARIES_LISTEN` | `[::]:0` (any free port) |
| `--advertise-host` | `TRIBUTARIES_ADVERTISE_HOST` | `localhost` |
| `--log-level` | `TRIBUTARIES_LOG_LEVEL` | `info` |

## Configuration

| Setting | Default | |
|---|---|---|
| `rate_hz` | 10 | Output frames per second. The creatures move at the display's rate regardless. |
| `time_scale` | 1 | Model time units per second. |
| `payoff` | see `Sources/EssCore/Settings.swift` | 5×5: A[i][j] is what trait i gains per unit time from meeting trait j. |
| `samples` | 8 | J: draws averaged into each newborn's traits. 0 makes every member alike. |
| `radius` | 0.04 | How close creatures must be to meet, in world widths. |
| `crowding`, `capacity` | 0.1, 1500 | Every creature loses `crowding` per unit time when there are `capacity` in all, in proportion. |
| `local_crowding` | 0.002 | Lost per unit time for each neighbor, on top. |
| `upkeep` | 0 | Spent per unit time just living. |
| `birth_energy` | 1 | A creature with this much splits in two. |
| `lifespan` | 40 | Mean lifetime; 0 for none. |
| `speed`, `turn` | 0.03, 2 | How fast creatures wander, and how quickly their heading drifts. |
| `cohesion` | 0.06 | How fast an all-T6 creature heads back toward its own kind. |
| `founders` | 20 | How many creatures a new species starts with. |
| `max_creatures` | 3000 | The most there can be; births stop there. |
| `seed` | null | Seed for the world, applied at the next reset. |
| `creature_px`, `trait_tint`, `legend` | 3, false, true | How the window draws. `trait_tint` rings each creature with a blend of colors for its traits. |

Reset removes every creature and species.

## Layout

```
Sources/
  EssCore/       the world: species, creatures, traits, and stepping. No UI, no gRPC.
  EssComponent/  the component, its simulation clock, and its view (macOS and iOS)
  EssApp/        the standalone app: the command line, and a window per instance
Tests/        one directory per target
```

`swift test` runs the tests. The ones about which trait combinations hold and which
die out use a smaller world, with a few seeds each.
