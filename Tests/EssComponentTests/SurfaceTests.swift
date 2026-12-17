import Testing
import TributariesKit
import TributariesUI

@testable import EssComponent

/// Records what's shown, as the shared app's tabs or the standalone's windows would.
@MainActor
final class RecordingSurfaces: SurfaceHost {
    var shown: [String: Surface.Role] = [:]
    func show(_ surface: Surface) { shown[surface.id] = surface.role }
    func remove(id: String) { shown[id] = nil }
}

@MainActor
struct SurfaceTests {
    @Test func anInstanceShowsItsViewUntilItExits() async throws {
        let surfaces = RecordingSurfaces()
        let spec = makeEssSpec(surfaces: surfaces)
        #expect(spec.name == "ess")
        let behavior = await spec.make("ess#1")
        #expect(surfaces.shown == ["ess#1": .content])
        await behavior.component.exit()
        #expect(surfaces.shown.isEmpty)
    }
}
