import Foundation

// Run on an authorised Apple/Linux Swift host, not from this Windows machine:
// swiftc App/SLPageLayoutModel.swift App/SLFocusPolicy.swift tools/experience-model-check.swift -o build/sl-experience-model-check
// ./build/sl-experience-model-check
@main struct SLExperienceModelCheck {
    static func main() throws {
        let t = Date(timeIntervalSince1970: 10_000)
        let empty = SLFocusPolicy.Snapshot(end: nil, completed: [])
        let started = SLFocusPolicy.start(empty, minutes: 1, at: t)
        let due = t.addingTimeInterval(60)
        assert(started.end == due)
        assert(SLFocusPolicy.start(started, minutes: 2, at: t.addingTimeInterval(1)) == started)
        assert(SLFocusPolicy.start(empty, minutes: 0, at: t) == empty)
        assert(SLFocusPolicy.secondsLeft(ending: due, at: t.addingTimeInterval(59.9)) == 1)
        assert(SLFocusPolicy.stop(started, at: t.addingTimeInterval(59)) == empty)
        let exact = SLFocusPolicy.stop(started, at: due)
        assert(exact.end == nil && exact.completed == [due])
        assert(SLFocusPolicy.reconcile(exact, at: due.addingTimeInterval(3)) == exact)
        assert(SLFocusPolicy.reconcile(.init(end: due, completed: [due]), at: due) == exact)
        let layoutOrder: [SLRegion] = [.context, .main, .actions]
        var home = SLPageLayout.base(layoutOrder)
        var library = SLPageLayout.base(layoutOrder)
        home.move(.actions, by: -10)
        home.resize(.actions, .small)
        home.align(.actions, .right)
        assert(home.order == [.actions, .context, .main])
        assert(home.style(.actions) == .init(size: .small, side: .right))
        assert(library.order == layoutOrder && library.style(.actions) == .init())
        library.move(.main, by: -1)
        assert(library.order == [.main, .context, .actions])
        let snapshot = SLPageLayoutFile(pages: ["home.default": home, "panel.library": library])
        let bytes = try JSONEncoder().encode(snapshot)
        let reopened = try JSONDecoder().decode(SLPageLayoutFile.self, from: bytes)
        assert(SLPageLayoutFile.accepted(reopened) && reopened.pages == snapshot.pages)
        assert(SLPageLayout.base([.actions, .actions]).cleaned(for: [.context, .actions]).order == [.actions, .context])
        assert(!SLPageLayoutFile.accepted(.init(pages: ["bad": .base([.context, .context])])))
        assert(SLPageLayout.destination(translation: 25, predicted: 100) == 0)
        assert(SLPageLayout.destination(translation: -125, predicted: -200) == -2)
        assert(SLPageLayout.destination(translation: 62, predicted: 62) == 1)
        assert(SLPageLayout.destination(translation: .infinity, predicted: 62) == 0)
        print("SL experience Foundation checks passed")
    }
}
