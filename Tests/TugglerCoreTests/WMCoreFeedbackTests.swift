import Testing
@testable import TugglerCore

@Suite struct WMCoreFeedbackTests {
    /// One tiled window whose layout write has been applied.
    private func settledCore() -> WMCore {
        var core = Fixture.core()
        let effects = core.handle(.windowCreated(Fixture.window(1)))
        _ = core.settle(effects)
        return core
    }

    private func moved(_ rect: Rect, by delta: Double) -> Rect {
        Rect(x: rect.minX + delta, y: rect.minY + delta, width: rect.width, height: rect.height)
    }

    @Test func frameChangedEqualToRequestedCausesNoEffect() {
        var core = settledCore()
        #expect(core.handle(.windowFrameChanged(1, Fixture.visible)).isEmpty)
        #expect(core.handle(.windowFrameChanged(1, moved(Fixture.visible, by: 1.5))).isEmpty)
    }

    @Test func frameChangedEqualToObservedReadBackCausesNoEffect() {
        var core = Fixture.core()
        let effects = core.handle(.windowCreated(Fixture.window(1)))
        let enforced = Rect(x: 0, y: 25, width: 1440, height: 800)  // the app keeps a smaller height
        _ = core.handle(.frameApplied(1, requested: effects.setFrames[1]!, actual: enforced))
        #expect(core.state.windows[1]?.lastObserved == enforced)
        #expect(core.handle(.windowFrameChanged(1, enforced)).isEmpty)
    }

    @Test func externalChangeIsReappliedOnce() {
        var core = settledCore()
        #expect(core.handle(.windowFrameChanged(1, moved(Fixture.visible, by: 50))) == [.setFrame(1, Fixture.visible, animated: false)])
        #expect(core.handle(.windowFrameChanged(1, moved(Fixture.visible, by: 80))).isEmpty)
    }

    @Test func repeatedDragsEachSnapBack() {
        var core = settledCore()
        for delta in [50.0, 80.0, 120.0] {
            let effects = core.handle(.windowFrameChanged(1, moved(Fixture.visible, by: delta)))
            #expect(effects == [.setFrame(1, Fixture.visible, animated: false)])
            // The re-applied write lands at the target.
            _ = core.settle(effects)
        }
    }

    @Test func frameReportAtTargetRestoresReapplyBudget() {
        var core = settledCore()
        _ = core.handle(.windowFrameChanged(1, moved(Fixture.visible, by: 50)))
        #expect(core.state.windows[1]?.reapplyBudget == 0)
        #expect(core.handle(.windowFrameChanged(1, moved(Fixture.visible, by: 1))).isEmpty)
        #expect(core.state.windows[1]?.reapplyBudget == 1)
        #expect(core.handle(.windowFrameChanged(1, moved(Fixture.visible, by: 60))) == [.setFrame(1, Fixture.visible, animated: false)])
    }

    @Test func readBackAwayFromTargetKeepsBudgetSpent() {
        var core = settledCore()
        let effects = core.handle(.windowFrameChanged(1, moved(Fixture.visible, by: 50)))
        let enforced = Rect(x: 0, y: 25, width: 1000, height: 875)
        _ = core.handle(.frameApplied(1, requested: effects.setFrames[1]!, actual: enforced))
        #expect(core.state.windows[1]?.reapplyBudget == 0)
        #expect(core.handle(.windowFrameChanged(1, moved(enforced, by: 30))).isEmpty)
    }

    @Test func newTargetResetsReapplyBudget() {
        var core = settledCore()
        _ = core.handle(.windowFrameChanged(1, moved(Fixture.visible, by: 50)))
        #expect(core.state.windows[1]?.reapplyBudget == 0)
        _ = core.settle(core.handle(.windowCreated(Fixture.window(2))))
        #expect(core.state.windows[1]?.reapplyBudget == 1)
        #expect(core.handle(.windowFrameChanged(1, moved(Fixture.left, by: 30))) == [.setFrame(1, Fixture.left, animated: false)])
    }

    @Test func reapplyBudgetStopsLoopsWithAnAppThatKeepsResizing() {
        var core = Fixture.core()
        var pending = core.handle(.windowCreated(Fixture.window(1)))
        var writes = 0
        var rounds = 0
        // The app answers every write with its own, slightly different size, reported before the read-back.
        while !pending.isEmpty, rounds < 20 {
            rounds += 1
            var next: [Effect] = []
            for case .setFrame(let id, let rect, _) in pending {
                writes += 1
                let enforced = Rect(x: rect.minX, y: rect.minY, width: 1000 + Double(rounds) * 10, height: rect.height)
                next += core.handle(.windowFrameChanged(id, enforced))
                next += core.handle(.frameApplied(id, requested: rect, actual: enforced))
                next += core.handle(.windowFrameChanged(id, enforced.offsetBy(dx: 0, dy: 5 * Double(rounds))))
            }
            pending = next
        }
        #expect(writes == 2)
        #expect(rounds < 20)
    }

    @Test func floatingWindowAdoptsExternalFrame() {
        var core = Fixture.core()
        _ = core.handle(.windowCreated(Fixture.window(1, traits: Fixture.dialog)))
        let dragged = Rect(x: 720, y: 450, width: 400, height: 300)
        #expect(core.handle(.windowFrameChanged(1, dragged)).isEmpty)
        #expect(core.state.windows[1]?.lastRequested == dragged)
        #expect(core.state.windows[1]?.floatingFrame == UnitRect(dragged, in: Fixture.frame))
    }

    @Test func staleReadBackDoesNotOverwriteObservedFrame() {
        var core = Fixture.core()
        let first = core.handle(.windowCreated(Fixture.window(1)))
        _ = core.handle(.windowCreated(Fixture.window(2)))
        let observedBefore = core.state.windows[1]?.lastObserved
        // The read-back of the first (now superseded) request arrives late.
        _ = core.handle(.frameApplied(1, requested: first.setFrames[1]!, actual: first.setFrames[1]!))
        #expect(core.state.windows[1]?.lastObserved == observedBefore)
        _ = core.handle(.frameApplied(1, requested: Fixture.left, actual: Fixture.left))
        #expect(core.state.windows[1]?.lastObserved == Fixture.left)
    }

    @Test func failedWriteIsLogged() {
        var core = settledCore()
        let effects = core.handle(.frameApplied(1, requested: Fixture.visible, actual: nil))
        #expect(effects.count == 1)
        #expect(effects.logs.count == 1)
    }

    @Test func parkedWindowFrameChangesAreIgnored() {
        var core = settledCore()
        _ = core.perform(.workspace(Fixture.ws2))
        #expect(core.isParked(1))
        #expect(core.handle(.windowFrameChanged(1, Rect(x: 1439, y: 25, width: 10, height: 10))).isEmpty)
    }
}

extension Rect {
    fileprivate func offsetBy(dx: Double, dy: Double) -> Rect {
        Rect(x: minX + dx, y: minY + dy, width: width, height: height)
    }
}
