import EssCore
import Foundation
import Synchronization

/// The world, stepped on its own clock about 60 times a second while running,
/// so the creatures move smoothly whatever the output rate. The window and the
/// component read it under its lock.
final class Simulation: Sendable {
    private struct Clock {
        var running = false
        /// Model time units per second.
        var timeScale = 1.0
    }

    private let world: Mutex<World>
    private let clock = Mutex(Clock())
    private let loop = Mutex<Task<Void, Never>?>(nil)

    /// The longest pause between steps that is made up for. After a stall, the
    /// world moves on by this much rather than jumping.
    static let maxGap = 0.1

    init(seed: UInt64) {
        world = Mutex(World(seed: seed))
        let task = Task.detached { [weak self] in
            var last = ContinuousClock.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(16))
                let now = ContinuousClock.now
                let gap = min(Self.maxGap, (now - last) / .seconds(1))
                last = now
                guard let self else { return }
                let (running, scale) = self.clock.withLock { ($0.running, $0.timeScale) }
                if running { self.world.withLock { $0.step(gap * scale) } }
            }
        }
        loop.withLock { $0 = task }
    }

    var isRunning: Bool { clock.withLock { $0.running } }

    func setRunning(_ running: Bool) { clock.withLock { $0.running = running } }

    func apply(_ settings: EssSettings, timeScale: Double) {
        world.withLock { $0.settings = settings }
        clock.withLock { $0.timeScale = timeScale }
    }

    func reset(seed: UInt64) { world.withLock { $0.reset(seed: seed) } }

    /// The latest input, and the populations that result.
    func setSpecies(_ traits: [String: [Double]]) -> [String: Int] {
        world.withLock { w in
            w.setSpecies(traits)
            return w.populations()
        }
    }

    /// What the window draws.
    func picture() -> (dots: [Dot], species: [SpeciesSummary]) {
        world.withLock { ($0.dots(), $0.summaries()) }
    }

    func stop() { loop.withLock { $0?.cancel() } }
}
