#if DEBUG && targetEnvironment(simulator)
import SwiftUI
import UIKit

extension Learning {
    private func checkKnowledgeLayout() {
        let all = SLKnowledgeLayout(seed: seed, subjectID: 0)
        let layouts = seed.subjects.map { SLKnowledgeLayout(seed: seed, subjectID: $0.id) }
        precondition(Set(all.nodes.map(\.id)) == Set(seed.knowledge_nodes.map(\.id)))
        precondition(all.edges.count == 153)
        precondition(layouts.flatMap(\.nodes).count == 88)
        precondition(layouts.flatMap(\.edges).count == 153)
        precondition(SLKnowledgeLayout.zoom(0.1) == 0.7 && SLKnowledgeLayout.zoom(4) == 2.2)
        let size = CGSize(width: 320, height: 300)
        let anchor = UnitPoint(x: 0.6, y: 0.4)
        for graph in layouts + [all] {
            precondition(graph.positions.count == graph.nodes.count)
            precondition(graph.positions.values.allSatisfy {
                $0.x >= 0 && $0.x <= graph.contentSize.width && $0.y >= 0 && $0.y <= graph.contentSize.height
            })
            let edge = graph.bounded(offset: CGSize(width: 10000, height: -10000), in: size, scale: 1)
            precondition(edge.height <= 0 && edge.width >= 0)
            precondition(graph.bounded(offset: edge, in: size, scale: 1) == edge)
            let a = graph.origin(in: size, offset: .zero, scale: 1, zoom: 1, anchor: anchor, drag: .zero)
            let b = graph.origin(in: size, offset: .zero, scale: 1, zoom: 1.5, anchor: anchor, drag: .zero)
            precondition(abs((192 - a.width) * 1.5 - (192 - b.width)) < 0.01)
            precondition(abs((120 - a.height) * 1.5 - (120 - b.height)) < 0.01)
        }
    }

    private func checkStudyScope() {
        var scope = SLStudyScope()
        scope.subject = 2
        scope.expandedSubject = 2
        scope.subject = 3
        precondition(scope.expandedSubject == 3)
        let gallery = SLStudyHall.subjectsRoute
        scope.gallerySource = SLStudyScope.pocket(3)
        precondition(scope.zoomSource(for: gallery, path: [gallery], module: "/practice") == "/practice")
        precondition(scope.zoomSource(for: "/practice", path: [gallery, "/practice"], module: "/practice") == SLStudyScope.pocket(3))
        precondition(scope.zoomSource(for: "/practice", path: ["/practice"], module: "/practice") == nil)
        scope.subject = 0
        precondition(scope.expandedSubject == nil)
    }

    func checkOfflineStudy() throws {
        RemoteClient.checkRemoteProtocol()
        let original = progress
        let sample = seed.questions.first { $0.type == "single" }!
        let correct = grade(sample,Response(choices:[sample.solution]))!
        precondition(correct.status == "correct" && correct.score == 1)
        let wrong = grade(sample,Response(choices:["?"]))!
        precondition(wrong.status == "wrong")
        progress.practice.insert(wrong,at:0)
        precondition(errors.contains { $0.id == sample.id })
        let card = seed.flashcards[0]
        review(card,rating:3)
        precondition(!dueCards(subject:0,at:Date()).contains { $0.id == card.id })
        let ids = seed.questions.prefix(6).map(\.id)
        progress.exam = Paper(title:"模拟器测试卷",ids:ids,deadline:Date().addingTimeInterval(100),answers:[sample.id:correct.response])
        finishExam()
        let restored = Learning()
        precondition(restored.progress.practice.first?.question == sample.id)
        precondition(restored.progress.ratings.last?.card == card.id)
        precondition(restored.progress.exams.first?.results.count == 6)
        precondition(restored.progress.exams.first?.score == 1)
        precondition(restored.progress.exam == nil)
        let backup = try JSONEncoder().encode(original)
        try restore(backup)
        let package = #"{"schema_version":"1.0","meta":{"title":"SL"},"questions":[{"uid":"new-test","subject_code":"english","q_type":"single","stem_md":"Choose A","options_json":{"A":"A","B":"B"},"answer_json":{"correct":"A"}}],"flashcards":[{"uid":"test-card","subject_code":"english","front_md":"A","back_md":"B"}],"knowledge_notes":[{"uid":"test-note","subject_code":"english","title":"AB","raw_text_md":"AB"}]}"#
        let added = try importedContent(Data(package.utf8))
        precondition(added.skipped == 0 && added.count == 3)
        add(added)
        let again = try importedContent(Data(package.utf8))
        precondition(again.skipped == 3 && question(-1)?.text == "Choose A")
        try restore(backup)
        if let expandedQ = seed.questions.first(where: { $0.id > Learning.legacySeedQuestionCount }),
           let expandedCard = seed.flashcards.first(where: { $0.id > 216 }),
           let expandedNote = seed.notes.first(where: { $0.id > 87 }) {
            let subject = expandedQ.subject
            let oldBuiltinCount = seed.questions.filter {
                $0.id <= Learning.legacySeedQuestionCount && $0.subject == subject && $0.uid != expandedQ.uid
            }.count
            var userImported = expandedQ
            userImported.id = -11
            let userCard = Card(uid: expandedCard.uid, id: -21, subject_id: expandedCard.subject_id, front_md: "用户自定义卡", back_md: "保留用户身份", mnemonic_hint: "")
            let userNote = Article(uid: expandedNote.uid, id: -31, subject_id: expandedNote.subject_id, title: "用户自定义笔记", raw_text_md: "保留用户身份", node_id: expandedNote.node_id)
            var legacy = ProgressData(migratedSeedCount: nil)
            legacy.subject = subject
            legacy.additional[-11] = userImported
            legacy.positions[subject] = oldBuiltinCount
            legacy.drafts[-11] = Response(choices: ["A"])
            legacy.bookmarked.insert(-11)
            legacy.practice.append(ResultItem(question: -11, response: Response(choices: ["A"]), status: "wrong", score: 0, total: 1))
            legacy.cards = [userCard]
            legacy.notes = [userNote]
            legacy.ratings.append(Rating(card: -21, rating: 3, date: .now, due: Date().addingTimeInterval(3600), state: "{}"))
            legacy.exam = Paper(title: "未交卷迁移测试", ids: [-11, sample.id], deadline: Date().addingTimeInterval(600), answers: [-11: Response(choices: ["A"])])
            let legacyPayload = try JSONEncoder().encode(legacy)
            try restore(legacyPayload)
            let subjectQuestions = questions.filter { $0.subject == subject }
            let expectedIndex = subjectQuestions.firstIndex { $0.id == -11 }
            precondition(progress.migratedSeedCount == seed.questions.count)
            precondition(expectedIndex != nil && progress.positions[subject] == expectedIndex && expectedIndex! > oldBuiltinCount)
            precondition(questions.filter { $0.uid == expandedQ.uid }.map(\.id) == [-11])
            precondition(cards.filter { $0.uid == expandedCard.uid }.map(\.id) == [-21])
            precondition(articles.filter { $0.uid == expandedNote.uid }.map(\.id) == [-31])
            precondition(progress.drafts[-11]?.choices == ["A"] && progress.bookmarked.contains(-11))
            precondition(progress.exam?.ids == [-11, sample.id] && progress.ratings.last?.card == -21)
            let secondBoot = Learning()
            precondition(secondBoot.progress.migratedSeedCount == seed.questions.count)
            precondition(secondBoot.progress.positions[subject] == expectedIndex)
            precondition(secondBoot.progress.additional[-11]?.uid == expandedQ.uid)
            try restore(backup)
        }
        startStandardExam(limit:3)
        for i in 0..<4 {
            precondition(progress.exam?.currentPart == i && progress.exam?.range.count == 3)
            submitSection()
            if i < 3 { precondition(progress.exam?.waiting == true); startNextSection() }
        }
        precondition(progress.exams.first?.maximum == 500 && progress.exams.first?.score == 0)
        try restore(backup)
        var home = Library()
        let desk = Space(name:"试验")
        home.spaces.append(desk)
        home.current = desk.id
        let canvas = CGSize(width: 351, height: 500)
        precondition(home.addPin(home.tool("/practice")!, in: canvas))
        precondition(!home.canPlace(Pin(id: "move", x: 0.1, y: 0.05), in: canvas))
        precondition(home.canPlace(Pin(id: "move", x: 0.54, y: 0), in: canvas))
        precondition(!home.canPlace(Pin(id: "move", x: 0.54, y: 0, size: 2), in: canvas))
        var full = home
        for item in Tool.builtins where item.kind == .study && item.id != "/practice" {
            _ = full.addPin(item, in: canvas)
        }
        let before = full.active.pins
        let extra = Tool(name: "计数", icon: "plus", kind: .counter)
        full.save(extra)
        precondition(before.count == 12 && !full.addPin(extra, in: canvas))
        precondition(full.active.pins == before && full.tool(extra.id) == extra)
        home.touch("/practice")
        let decoded = try JSONDecoder().decode(Library.self,from:JSONEncoder().encode(home))
        precondition(decoded.active.pins.first?.id == "/practice" && decoded.active.recent == ["/practice"])
        home.remove(desk.id)
        precondition(home.active.id == "personal")
        var legacyDesktop = Library(
            spaces: [
                Space(id: "personal", name: "日常", icon: "sun.horizon", pins: [
                    Pin(id: "learn", x: 0, y: 0, size: 1),
                    Pin(id: "make", x: 0.54, y: 0, size: 1)
                ]),
                Space(id: "learn", name: "学习", icon: "book", primary: "/practice", pins: []),
                Space(id: "make", name: "创作", icon: "scribble.variable", pins: [])
            ],
            current: "personal",
            layoutVersion: nil
        )
        precondition(legacyDesktop.migrateLegacyDesktopIfNeeded())
        precondition(legacyDesktop.spaces[0].pins.map(\.id) == ["make"])
        precondition(legacyDesktop.spaces[1].name == "专升本")
        precondition(!legacyDesktop.migrateLegacyDesktopIfNeeded())
        precondition(legacyDesktop.addPin(legacyDesktop.tool("learn")!, in: canvas))
        var movedDesktop = Library(
            spaces: [
                Space(id: "personal", name: "日常", icon: "sun.horizon", pins: [
                    Pin(id: "learn", x: 0.2, y: 0.32, size: 1),
                    Pin(id: "make", x: 0.54, y: 0, size: 1)
                ]),
                Space(id: "learn", name: "我的冲刺", icon: "book", primary: "/practice", pins: [])
            ],
            current: "personal",
            layoutVersion: nil
        )
        precondition(movedDesktop.migrateLegacyDesktopIfNeeded())
        precondition(movedDesktop.spaces[0].pins.first { $0.id == "learn" }?.x == 0.2)
        precondition(movedDesktop.spaces[1].name == "我的冲刺")

        // Round 2 M2: Knowledge graph integrity (88 nodes / 153 persisted edges & foreign keys)
        precondition(seed.knowledge_nodes.count == 88)
        precondition(seed.knowledge_edges.count == 153)
        let nodeByID = Dictionary(uniqueKeysWithValues: seed.knowledge_nodes.map { ($0.id, $0) })
        for node in seed.knowledge_nodes {
            if let parent = node.parent_id {
                precondition(nodeByID[parent] != nil && nodeByID[parent]?.subject_id == node.subject_id)
            }
        }
        for edge in seed.knowledge_edges {
            guard let src = nodeByID[edge.source_node_id], let dst = nodeByID[edge.target_node_id] else {
                preconditionFailure("Broken knowledge edge foreign key: \(edge.id)")
            }
            precondition(src.subject_id == edge.subject_id && dst.subject_id == edge.subject_id)
        }

        checkKnowledgeLayout()
        checkStudyScope()

        // Round 2 M3: Function lab curves & derivatives
        precondition(abs(SLGraphCurve.halfSquare.value(2.0) - 2.0) < 1e-9 && abs(SLGraphCurve.halfSquare.derivative(2.0) - 2.0) < 1e-9)
        precondition(abs(SLGraphCurve.square.value(2.0) - 4.0) < 1e-9 && abs(SLGraphCurve.square.derivative(2.0) - 4.0) < 1e-9)
        precondition(abs(SLGraphCurve.sine.value(0.0)) < 1e-9 && abs(SLGraphCurve.sine.derivative(0.0) - 1.0) < 1e-9)

        // Round 2 M4: 8-bit encoding boundary cases (0 / 1 / -1 / 127 / -128)
        let enc0 = SLByteEncoding(signed: 0)
        precondition(enc0.binaryGrouped == "0000 0000" && enc0.signMagnitude == "0000 0000" && enc0.onesComplement == "0000 0000" && enc0.twosComplement == "0000 0000")
        let enc1 = SLByteEncoding(signed: 1)
        precondition(enc1.signMagnitude == "0000 0001" && enc1.onesComplement == "0000 0001" && enc1.twosComplement == "0000 0001")
        let encNeg1 = SLByteEncoding(signed: -1)
        precondition(encNeg1.rawByte == 0xFF && encNeg1.signMagnitude == "1000 0001" && encNeg1.onesComplement == "1111 1110" && encNeg1.twosComplement == "1111 1111")
        let enc127 = SLByteEncoding(signed: 127)
        precondition(enc127.rawByte == 0x7F && enc127.signMagnitude == "0111 1111" && enc127.onesComplement == "0111 1111" && enc127.twosComplement == "0111 1111")
        let encMin = SLByteEncoding(signed: -128)
        precondition(encMin.rawByte == 0x80 && encMin.signMagnitude == "不可表示" && encMin.onesComplement == "不可表示" && encMin.twosComplement == "1000 0000")

        // Round 1/2 tap suppression window & Phase A (A1.1 + A1.2) resolver/fade/scrub checks
        var launchCheck = SLStudyLaunchSession()
        launchCheck.armTapSuppression(0.35)
        precondition(launchCheck.shouldSuppressTap)
        launchCheck.reset()
        precondition(launchCheck.shouldSuppressTap)

        precondition(abs(SLStudyLaunchGeometry.exitFade(forProgress: 0.0)) < 1e-6)
        precondition(abs(SLStudyLaunchGeometry.exitFade(forProgress: 0.20) - 0.5) < 1e-6)
        precondition(abs(SLStudyLaunchGeometry.exitFade(forProgress: 0.40) - 1.0) < 1e-6)
        precondition(abs(SLStudyLaunchGeometry.exitFade(forProgress: 1.0) - 1.0) < 1e-6)

        var resolverLib = Library()
        progress.exam = nil
        progress.focusEnd = nil
        progress.drafts.removeAll()
        progress.lastTask = "/mock-exam" // Historical visit alone MUST NOT produce a fake "继续"
        let personalResolved = SLMainActionResolver.resolve(space: resolverLib.spaces[0], library: resolverLib, learning: self)
        precondition(personalResolved.title == "随手记" && personalResolved.source == .spaceDefault)
        let learnResolved = SLMainActionResolver.resolve(space: resolverLib.spaces[1], library: resolverLib, learning: self)
        precondition(learnResolved.title == "刷题" && learnResolved.source == .spaceDefault)
        let makeResolved = SLMainActionResolver.resolve(space: resolverLib.spaces[2], library: resolverLib, learning: self)
        precondition(makeResolved.title == "新建草稿" && makeResolved.source == .spaceDefault)

        // Real unfinished exam context -> "继续模考"
        progress.exam = Paper(title: "未完试卷", ids: [sample.id], deadline: Date().addingTimeInterval(300))
        let resumeExam = SLMainActionResolver.resolve(space: resolverLib.spaces[1], library: resolverLib, learning: self)
        precondition(resumeExam.title == "继续模考" && resumeExam.source == .unfinishedResume)

        // Explicit user primary overrides resume & space default; reset restores space default
        resolverLib.spaces[2].setExplicitPrimary("remote")
        let explicitMake = SLMainActionResolver.resolve(space: resolverLib.spaces[2], library: resolverLib, learning: self)
        precondition(explicitMake.title == "远程电脑" && explicitMake.source == .explicitPrimary)
        resolverLib.spaces[2].resetPrimaryToDefault()
        let resetMake = SLMainActionResolver.resolve(space: resolverLib.spaces[2], library: resolverLib, learning: self)
        precondition(resetMake.title == "新建草稿" && resetMake.source == .spaceDefault)

        // Invalid legacy primary falls back cleanly to "随手记"
        var brokenSpace = Space(id: "custom", name: "自定义", primary: "non-existent-id")
        brokenSpace.customPrimary = true
        let fallbackResolved = SLMainActionResolver.resolve(space: brokenSpace, library: resolverLib, learning: self)
        precondition(fallbackResolved.title == "随手记" && fallbackResolved.source == .fallback)
        try restore(backup)

        // R1: Fixed pull-up destination (`learn` only from non-learn spaces), gesture thresholds, haptic hysteresis & no horizontal drift
        precondition(SLStudyLaunchGeometry.pullDestinationSpaceID(activeSpaceID: "personal", visibleSpaces: resolverLib.spaces) == "learn")
        precondition(SLStudyLaunchGeometry.pullDestinationSpaceID(activeSpaceID: "make", visibleSpaces: resolverLib.spaces) == "learn")
        precondition(SLStudyLaunchGeometry.pullDestinationSpaceID(activeSpaceID: "learn", visibleSpaces: resolverLib.spaces) == nil)
        precondition(SLStudyLaunchGeometry.evaluate(dx: 0, dy: -9, alreadyLocked: false) == .pending)
        precondition(SLStudyLaunchGeometry.evaluate(dx: 0, dy: -10, alreadyLocked: false) == .locked(pull: 10))
        precondition(SLStudyLaunchGeometry.evaluate(dx: 8, dy: -10, alreadyLocked: false) == .pending)
        precondition(SLStudyLaunchGeometry.evaluate(dx: 11, dy: 0, alreadyLocked: false) == .rejected)
        precondition(SLStudyLaunchGeometry.evaluate(dx: -11, dy: 0, alreadyLocked: false) == .rejected)
        precondition(SLStudyLaunchGeometry.evaluate(dx: 0, dy: 11, alreadyLocked: false) == .rejected)
        precondition(SLStudyLaunchGeometry.evaluate(dx: 100, dy: -110, alreadyLocked: true) == .locked(pull: 110))
        precondition(SLStudyLaunchGeometry.evaluate(dx: -100, dy: -110, alreadyLocked: true) == .locked(pull: 110))
        precondition(!SLStudyLaunchGeometry.shouldCommit(pull: 45, upwardVelocity: 900))
        precondition(!SLStudyLaunchGeometry.shouldCommit(pull: 64, upwardVelocity: 700))
        precondition(SLStudyLaunchGeometry.shouldCommit(pull: 70, upwardVelocity: 700))
        precondition(SLStudyLaunchGeometry.shouldCommit(pull: 96, upwardVelocity: 0))
        precondition(SLStudyLaunchGeometry.shouldCommit(pull: 140, upwardVelocity: 0))

        var pullState = SLStudyLaunchSession()
        pullState.beginTouch()
        pullState.lockPull(originSpaceID: "make", destinationSpaceID: "learn", viewportHeight: 852)
        precondition(pullState.hidesSourceMainAction && pullState.lockedDestinationSpaceID == "learn")
        precondition(!pullState.updatePull(88, viewportHeight: 852))
        precondition(pullState.updatePull(96, viewportHeight: 852))
        precondition(!pullState.updatePull(120, viewportHeight: 852)) // Threshold haptic fires once per crossing
        precondition(!pullState.updatePull(79, viewportHeight: 852))  // Pulling below 80pt re-arms threshold haptic
        precondition(pullState.updatePull(98, viewportHeight: 852))
        pullState.reset()
        precondition(pullState.phase == .idle && !pullState.hidesSourceMainAction && pullState.lockedDestinationSpaceID == nil)

        // Phase A2 (A2.1 + A2.2): 8-module archive snapshot order & 3D projection C0/C1 continuity + boundary checks
        let hallSnap = SLStudyHallSnapshot.capture(from: self)
        precondition(SLStudyHallSnapshot.defaultFocusIndex == 3)
        precondition(hallSnap.items.count == 8)
        precondition(hallSnap.items.map(\.accessibilityID) == [
            "archive-notes", "archive-map", "archive-cards", "archive-practice",
            "archive-mistakes", "archive-exam", "archive-math", "archive-it"
        ])
        precondition(hallSnap.items.map(\.route) == [
            "/knowledge", "/knowledge/map", "/flashcards", "/practice",
            "/wrong-book", "/mock-exam", "/math", "/it-lab"
        ])
        precondition(hallSnap.items[3].title == "刷题")

        precondition(SLStudyHall.overflowRoutes.count == 7)
        precondition(SLStudyHallSnapshot.subjectFilterOptions.map(\.id) == [0, 1, 2, 3, 4])
        precondition(hallSnap.items.compactMap(\.fixedSubjectID) == [3, 4])
        precondition(!hallSnap.items.contains { $0.route == SLStudyHall.subjectsRoute })
        for size in [CGSize(width: 375, height: 500), CGSize(width: 393, height: 637),
                     CGSize(width: 393, height: 759)] {
            let stage = SLStudyHall.stageRect(in: size)
            precondition(stage.minY >= 56 && stage.maxY + 172 <= size.height)
            precondition(stage.width == size.width && stage.height >= 208)
        }
        var previousPoses: [SLGlassArchiveProjection.SlicePose] = []
        for step in 0...56 {
            let q = Double(step) / 8
            let poses = (0..<8).map {
                SLGlassArchiveProjection.pose(index: $0, q: q, stageWidth: 393, stageHeight: 350)
            }
            let focus = poses[Int(q.rounded())]
            let lit = poses.filter { $0.focusWeight > 0 }
            precondition(lit.count == (step.isMultiple(of: 8) ? 1 : 2))
            precondition(abs(lit.reduce(CGFloat.zero) { $0 + $1.focusWeight } - 1) < 1e-6)
            for (before, after) in zip(previousPoses, poses) {
                // A module may cross the seam only after it has faded out.
                if after.signedDistance > before.signedDistance {
                    precondition(before.visibility == 0 || after.visibility == 0)
                } else {
                    let shift = before.centerX - after.centerX
                    precondition(shift > 0 && shift < 22)
                }
                if before.signedDistance > 0 && before.signedDistance <= 1 {
                    precondition(after.scaleB > before.scaleB && after.yawDegrees > before.yawDegrees)
                }
            }
            previousPoses = poses
            precondition(poses.allSatisfy { $0.yawDegrees > -90 && $0.yawDegrees < 0 })
            guard step.isMultiple(of: 8) else { continue }
            precondition(focus.focusWeight == 1 && poses.allSatisfy { $0.visibility == 1 })
            precondition(abs(focus.centerX / 393 - 0.56) < 1e-6)
            precondition(Set(poses.map(\.signedDistance)).count == 8)
            for pose in poses {
                // The exposed spine owns the tap, even where the next sheet covers its centre.
                let spine = SLGlassArchiveProjection.projectLocalPoint(u: -0.66, v: -0.25, pose: pose)
                precondition((0...393).contains(spine.x))
                let hit = SLGlassArchiveProjection.hitTest(
                    point: spine, count: 8, q: q, stageWidth: 393, stageHeight: 350
                )
                precondition(hit == pose.index)
            }
        }
        let poseFocal = SLGlassArchiveProjection.pose(index: 3, q: 3, stageWidth: 393)
        precondition(abs(poseFocal.focalLength - 960.0) < 1e-6)
        let browseLabel = SLGlassArchiveProjection.floatingLabelRect(stageWidth: 393, stageHeight: 350, inspectProgress: 0)
        let inspectLabel = SLGlassArchiveProjection.floatingLabelRect(stageWidth: 393, stageHeight: 350, inspectProgress: 1)
        precondition(abs(browseLabel.width / 393 - 0.464) < 1e-6)
        precondition(abs(inspectLabel.width / 393 - 0.642) < 1e-6 && inspectLabel.minX == browseLabel.minX)
        precondition(abs(browseLabel.minX / 393 - 0.027) < 1e-6)
        precondition(inspectLabel.minY >= 8 && inspectLabel.maxY < 210)
        precondition(abs(browseLabel.height / browseLabel.width - 0.64) < 1e-6)
        let poseInspect = SLGlassArchiveProjection.pose(index: 3, q: 3, stageWidth: 393, inspectProgress: 1)
        precondition(poseInspect.yawDegrees == poseFocal.yawDegrees && poseInspect.pitchDegrees == poseFocal.pitchDegrees)
        let inspectFit = SLGlassArchiveProjection.inspectFit(
            focalIndex: 3,
            q: 3.0,
            stageWidth: 393.0,
            stageHeight: 252.0,
            inspectProgress: 1.0,
            pageProgress: SIMD3<Double>(1, 1, 1)
        )
        precondition(inspectFit.zoomScale >= 1.0 && inspectFit.zoomScale <= SLGlassArchiveProjection.maxInspectZoom + 1e-6)

        let browsePages = SLGlassArchiveProjection.innerPageSpecs(scaleB: 1.0, browseSettle: 1.0, pageProgress: SIMD3<Double>(0, 0, 0))
        precondition(browsePages.count == 3)
        precondition(browsePages.map(\.exposePt) == [-21, -30, -39])
        let inspectPages = SLGlassArchiveProjection.innerPageSpecs(scaleB: 1.0, browseSettle: 1.0, pageProgress: SIMD3<Double>(1, 1, 1))
        precondition(inspectPages.map(\.exposePt) == [3, -7, -17])
        precondition(inspectPages.allSatisfy { $0.tipBendPt <= 4.5 + 1e-6 })
        let overshootPages = SLGlassArchiveProjection.innerPageSpecs(scaleB: 1.0, browseSettle: 1.0, pageProgress: SIMD3<Double>(1.35, 1.35, 1.35))
        for (peak, target) in zip(overshootPages, inspectPages) {
            precondition(peak.exposePt <= target.exposePt + 2)
        }

        // R4 optical absorption & module theme palette sanity
        let practiceSigma = SLArchiveOpticalPalette.absorptionSigmaA(for: .practice, focusWeight: 1.0)
        precondition(practiceSigma.y < practiceSigma.x && practiceSigma.y < practiceSigma.z)

        // R3: Exact button-to-glass morph trajectory endpoints, 1:1 start slope, 0 end slope, short-viewport guard & spring continuity
        let mockButtonB = CGRect(x: 21, y: 744, width: 285, height: 54)
        let mockTargetC = CGPoint(x: 183, y: 268)
        let m0 = SLStudyLaunchMorphMath.evaluate(progress: 0.0, buttonRect: mockButtonB, targetCenter: mockTargetC, stageScaleB: 1.0, viewportHeight: 852, reduceMotion: false)
        let m1 = SLStudyLaunchMorphMath.evaluate(progress: 1.0, buttonRect: mockButtonB, targetCenter: mockTargetC, stageScaleB: 1.0, viewportHeight: 852, reduceMotion: false)
        precondition(abs(m0.center.x - mockButtonB.midX) < 1e-6 && abs(m0.center.y - mockButtonB.midY) < 1e-6)
        precondition(abs(m0.width - mockButtonB.width) < 1e-6 && abs(m0.height - mockButtonB.height) < 1e-6 && abs(m0.cornerRadius - 27.0) < 1e-6)
        precondition(abs(m0.blackBacking - 1.0) < 1e-6 && abs(m0.curvatureWeight) < 1e-6 && abs(m0.backdropAlpha) < 1e-6)
        precondition(abs(m1.center.x - mockTargetC.x) < 1e-6 && abs(m1.center.y - mockTargetC.y) < 1e-6)
        precondition(abs(m1.width - 152.0) < 1e-6 && abs(m1.height - 178.0) < 1e-6 && abs(m1.cornerRadius - 17.0) < 1e-6)
        precondition(abs(m1.blackBacking) < 1e-6 && abs(m1.curvatureWeight - 1.0) < 1e-6 && abs(m1.backdropAlpha - 1.0) < 1e-6 && abs(m1.detailOffsetY) < 1e-6)

        let D852 = SLStudyLaunchGeometry.travelDistance(forViewportHeight: 852)
        let mEps: CGFloat = 1e-4
        let mStartStep = SLStudyLaunchMorphMath.evaluate(progress: mEps, buttonRect: mockButtonB, targetCenter: mockTargetC, stageScaleB: 1.0, viewportHeight: 852, reduceMotion: false)
        let startSlope = (mStartStep.center.y - m0.center.y) / (mEps * D852)
        precondition(abs(startSlope - (-1.0)) < 2e-3) // Exact 1:1 finger lift at p=0
        let mEndStep = SLStudyLaunchMorphMath.evaluate(progress: 1.0 - mEps, buttonRect: mockButtonB, targetCenter: mockTargetC, stageScaleB: 1.0, viewportHeight: 852, reduceMotion: false)
        let endSlope = abs((m1.center.y - mEndStep.center.y) / mEps)
        precondition(endSlope < 0.05) // Zero-slope smooth landing at p=1

        let shortGuardState = SLStudyLaunchMorphMath.evaluate(progress: 0.5, buttonRect: CGRect(x: 21, y: 310, width: 285, height: 54), targetCenter: CGPoint(x: 183, y: 268), stageScaleB: 1.0, viewportHeight: 852, reduceMotion: false)
        precondition(shortGuardState.usedReducedMotionPath)

        // R3 launch controller: commit (ω=21, ζ=1.0), mid-flight re-grab continuity, cancel & reverse close (ω=25, ζ=1.0)
        let launchCtrl = SLStudyLaunchController()
        var launchClock: CFTimeInterval = 20.0
        var commitFinished = false
        launchCtrl.beginOrRegrabDrag(currentPull: 10, viewportHeight: 852)
        launchCtrl.updateDrag(pull: 120, viewportHeight: 852)
        let dragPBeforeRelease = launchCtrl.morphProgress
        precondition(dragPBeforeRelease > 0.45 && dragPBeforeRelease < 0.55)
        launchCtrl.commit(upwardVelocity: 300, viewportHeight: 852, reduceMotion: false, now: launchClock) {
            commitFinished = true
        }
        // Re-grab mid-flight after 33ms: morphProgress must stay continuous (<= 1e-6 delta)
        launchClock += 0.033
        launchCtrl.advanceClock(to: launchClock)
        let midFlightP = launchCtrl.morphProgress
        precondition(midFlightP > dragPBeforeRelease && midFlightP < 1.0)
        launchCtrl.beginOrRegrabDrag(currentPull: 140, viewportHeight: 852)
        precondition(abs(launchCtrl.morphProgress - midFlightP) < 1e-6)
        let resumedPull = launchCtrl.effectivePull(viewportHeight: 852)
        launchCtrl.updateDrag(pull: 110, viewportHeight: 852)
        precondition(abs(launchCtrl.effectivePull(viewportHeight: 852) - resumedPull + 30) < 1e-6)
        launchCtrl.commit(upwardVelocity: 200, viewportHeight: 852, reduceMotion: false, now: launchClock) {
            commitFinished = true
        }
        for _ in 0..<140 {
            launchClock += (1.0 / 120.0)
            launchCtrl.advanceClock(to: launchClock)
            if commitFinished { break }
        }
        precondition(commitFinished && launchCtrl.mode == .idle && abs(launchCtrl.morphProgress - 1.0) < 1e-6)

        var closeFinished = false
        launchCtrl.beginReverseClose(reduceMotion: false, now: launchClock) {
            closeFinished = true
        }
        precondition(launchCtrl.mode == .closing && abs(launchCtrl.morphProgress - 1.0) < 1e-6)
        precondition(!launchCtrl.hasPresentedMorphFrame)
        launchCtrl.markMorphFramePresented()
        precondition(launchCtrl.hasPresentedMorphFrame)
        for _ in 0..<140 {
            launchClock += (1.0 / 120.0)
            launchCtrl.advanceClock(to: launchClock)
            if closeFinished { break }
        }
        precondition(closeFinished && launchCtrl.mode == .idle && abs(launchCtrl.morphProgress) < 1e-6)

        // Subject-filtered snapshot & "暂无" zero-record accuracy check preserved
        var emptyHistory = progress
        emptyHistory.practice.removeAll()
        emptyHistory.exams.removeAll()
        progress = emptyHistory
        let zeroRecordSnap = SLStudyHallSnapshot.capture(from: self, subjectFilter: 0)
        precondition(zeroRecordSnap.accuracyText == "暂无")
        let mathSnap = SLStudyHallSnapshot.capture(from: self, subjectFilter: 3)
        precondition(mathSnap.subjectFilterTitle == "高数一" && mathSnap.accuracyText == "暂无")
        precondition(mathSnap.nodeCount > 0 && mathSnap.nodeCount < zeroRecordSnap.nodeCount)
        precondition(mathSnap.edgeCount > 0 && mathSnap.edgeCount < zeroRecordSnap.edgeCount)
        let englishSnap = SLStudyHallSnapshot.capture(from: self, subjectFilter: 2)
        precondition(englishSnap.activity(for: englishSnap.items[6]).due == mathSnap.dueCardCount)
        precondition(englishSnap.activity(for: englishSnap.items[7]).due == dueCards(subject: 4, at: .now).count)
        precondition(englishSnap.activity(for: englishSnap.items[0]).due == englishSnap.dueCardCount)
        try restore(backup)

        // R1: Commit session lock preserves origin & fixed "learn" destination without drifting
        var commitLockSession = SLStudyLaunchSession()
        commitLockSession.lockCommit(originSpaceID: "personal", destinationSpaceID: "learn")
        precondition(commitLockSession.phase == .committing && commitLockSession.originSpaceID == "personal" && commitLockSession.lockedDestinationSpaceID == "learn")

        // R2: Analytic spring convergence, boundary rubber-band, single-writer focus & zero-ghosting text transaction
        let snapSpring = SLArchiveSpring(
            omega: SLArchiveSpring.horizontalSnapOmega,
            zeta: SLArchiveSpring.horizontalSnapZeta,
            initialPosition: 3.0,
            initialVelocity: 0.0,
            target: 7.0
        )
        let s0 = snapSpring.sample(at: 0.0)
        let sMid = snapSpring.sample(at: 0.10)
        let sEnd = snapSpring.sample(at: 0.60)
        precondition(abs(s0.position - 3.0) < 1e-9 && abs(s0.velocity) < 1e-9)
        precondition(sMid.position > 3.5 && sMid.position < 7.2)
        precondition(abs(sEnd.position - 7.0) < 0.005 && abs(sEnd.velocity) < 0.05)

        let critSpring = SLArchiveSpring(omega: 21.0, zeta: 1.0, initialPosition: 0.0, initialVelocity: 2.0, target: 1.0)
        let c0 = critSpring.sample(at: 0.0)
        let cEnd = critSpring.sample(at: 0.60)
        precondition(abs(c0.position) < 1e-9 && abs(c0.velocity - 2.0) < 1e-9)
        precondition(abs(cEnd.position - 1.0) < 0.005)

        let lowBand = SLArchiveFocusController.applyBoundaryRubberBand(-3.0, itemCount: 8)
        let highBand = SLArchiveFocusController.applyBoundaryRubberBand(10.0, itemCount: 8)
        precondition(lowBand < 0.0 && lowBand > -SLArchiveFocusController.rubberBandLimit)
        precondition(highBand > 7.0 && highBand < 7.0 + SLArchiveFocusController.rubberBandLimit)
        precondition(SLArchiveFocusController.projectedTargetIndex(q: 0.0, velocityQ: -30.0, itemCount: 8) == 0)
        precondition(SLArchiveFocusController.projectedTargetIndex(q: 7.0, velocityQ: 30.0, itemCount: 8) == 7)

        let focusCtrl = SLArchiveFocusController(initialIndex: SLStudyHallSnapshot.defaultFocusIndex, itemCount: 8)
        precondition(focusCtrl.committedIndex == 3 && focusCtrl.isSettled && abs(focusCtrl.textOpacity - 1.0) < 1e-9)
        precondition(abs(focusCtrl.motionState.continuousQ - 3.0) < 1e-9)

        // Fast cross-5-item fling from 3 -> 7 then immediate reverse -> 1: text must vanish before commit, then fade in 90ms
        var commitHistory: [Int] = []
        var pendingInspectFired = false
        focusCtrl.onCommitIndex = { commitHistory.append($0) }
        focusCtrl.onTriggerPendingInspect = { pendingInspectFired = true }

        var simTime: CFTimeInterval = 10.0
        focusCtrl.selectTarget(7, reduceMotion: false, now: simTime)
        precondition(!focusCtrl.isSettled && focusCtrl.committedIndex == 3)
        // Advance 60ms mid-flight (> 0.30 away from 3) -> old text must be invisible and committedIndex unchanged
        simTime += 0.06
        focusCtrl.advanceClock(to: simTime, reduceMotion: false)
        precondition(focusCtrl.committedIndex == 3 && focusCtrl.textOpacity < 0.001 && !focusCtrl.isSettled)
        // Immediate reverse toward 1 with pending inspect on same target
        focusCtrl.selectTarget(1, reduceMotion: false, now: simTime)
        focusCtrl.selectTarget(1, reduceMotion: false, recordInspectIfSameTarget: true, now: simTime)
        precondition(focusCtrl.pendingInspectTarget == 1 && focusCtrl.committedIndex == 3)
        // Step at 120Hz until settled + 90ms text fade-in completes
        var sawCommitAtZeroOpacity = false
        for _ in 0..<180 {
            let prevCommitted = focusCtrl.committedIndex
            simTime += (1.0 / 120.0)
            focusCtrl.advanceClock(to: simTime, reduceMotion: false)
            if prevCommitted != focusCtrl.committedIndex {
                precondition(focusCtrl.textOpacity < 0.001)
                sawCommitAtZeroOpacity = true
            }
        }
        precondition(sawCommitAtZeroOpacity && focusCtrl.committedIndex == 1 && focusCtrl.isSettled)
        precondition(abs(focusCtrl.textOpacity - 1.0) < 1e-6 && commitHistory == [1] && pendingInspectFired)

        // Dragging away and reversing back to same committedIndex restores opacity without mutating committedIndex
        focusCtrl.beginDrag()
        focusCtrl.updateDrag(translationX: -40, velocityX: -200, stageWidth: 393)
        precondition(focusCtrl.committedIndex == 1 && focusCtrl.textOpacity < 0.01)
        precondition(abs(focusCtrl.motionState.continuousQ - 2) < 1e-6)
        focusCtrl.updateDrag(translationX: 0, velocityX: 0, stageWidth: 393)
        precondition(focusCtrl.committedIndex == 1 && abs(focusCtrl.textOpacity - 1.0) < 1e-6)
        focusCtrl.endDrag(velocityX: 0, stageWidth: 393, reduceMotion: true, now: simTime)
        precondition(focusCtrl.committedIndex == 1 && focusCtrl.isSettled && abs(focusCtrl.textOpacity - 1.0) < 1e-6)

        // The camera moves first, then the three sheets lift in sequence.
        focusCtrl.setInspectTarget(true, reduceMotion: false, now: simTime)
        focusCtrl.advanceClock(to: simTime + 0.020, reduceMotion: false)
        precondition(focusCtrl.motionState.inspectProgress > 0 && focusCtrl.motionState.pageProgress == .zero)
        simTime += 0.070
        focusCtrl.advanceClock(to: simTime, reduceMotion: false)
        precondition(focusCtrl.motionState.pageProgress.x > 0.01 && focusCtrl.motionState.pageProgress.y == 0.0 && focusCtrl.motionState.pageProgress.z == 0.0)
        simTime += 0.063
        focusCtrl.advanceClock(to: simTime, reduceMotion: false)
        precondition(abs(focusCtrl.motionState.inspectProgress - 0.46) < 0.02)
        for _ in 0..<120 {
            let before = focusCtrl.motionState.inspectProgress
            simTime += (1.0 / 120.0)
            focusCtrl.advanceClock(to: simTime, reduceMotion: false)
            precondition((before...1.0).contains(focusCtrl.motionState.inspectProgress))
        }
        precondition(abs(focusCtrl.motionState.inspectProgress - 1.0) < 0.01)
        precondition(abs(focusCtrl.motionState.pageProgress.x - 1.0) < 0.01 && abs(focusCtrl.motionState.pageProgress.z - 1.0) < 0.01)
        focusCtrl.setInspectTarget(false, reduceMotion: false, now: simTime)
        simTime += 0.10
        focusCtrl.advanceClock(to: simTime, reduceMotion: false)
        precondition(abs(focusCtrl.motionState.inspectProgress - 0.49) < 0.02)
        for _ in 0..<120 {
            let before = focusCtrl.motionState.inspectProgress
            simTime += (1.0 / 120.0)
            focusCtrl.advanceClock(to: simTime, reduceMotion: false)
            precondition((0.0...before).contains(focusCtrl.motionState.inspectProgress))
        }
        precondition(abs(focusCtrl.motionState.inspectProgress) < 0.01 && abs(focusCtrl.motionState.pageProgress.x) < 0.01)
        focusCtrl.setInteractiveInspectProgress(0.68)
        focusCtrl.setInspectTarget(false, reduceMotion: false, now: simTime)
        simTime += 0.08
        focusCtrl.advanceClock(to: simTime, reduceMotion: false)
        let interrupted = focusCtrl.motionState.inspectProgress
        precondition(interrupted > 0 && interrupted < 0.68)
        focusCtrl.setInspectTarget(true, reduceMotion: false, now: simTime)
        focusCtrl.advanceClock(to: simTime, reduceMotion: false)
        precondition(focusCtrl.motionState.inspectProgress == interrupted)
        focusCtrl.setInspectTarget(false, reduceMotion: true, now: simTime)
        precondition(focusCtrl.motionState.inspectProgress == 0 && focusCtrl.motionState.pageProgress == .zero)
        focusCtrl.pause()

        // R5 & R6: 5-dataset integrity (992 / 300 / 136 / 88 / 153) & Reference B frosted note pocket verification
        precondition(seed.questions.count == 992)
        precondition(seed.flashcards.count == 300)
        precondition(seed.notes.count == 136)
        precondition(seed.knowledge_nodes.count == 88)
        precondition(seed.knowledge_edges.count == 153)

        // R5.1: Right-ear analytical lip geometry & signed distance (t <= 0.39 low left shoulder, t >= 0.55 raised right ear)
        let pocketW: CGFloat = SLNotePocketGeometry.referencePocketWidth
        let earRaise = pocketW * SLNotePocketGeometry.earRaiseRatio
        let lipLeft = SLNotePocketGeometry.lipY(at: pocketW * 0.20, pocketWidth: pocketW)
        let lipMid = SLNotePocketGeometry.lipY(at: pocketW * 0.47, pocketWidth: pocketW)
        let lipRight = SLNotePocketGeometry.lipY(at: pocketW * 0.80, pocketWidth: pocketW)
        precondition(abs(lipLeft.y - earRaise) < 1e-6 && abs(lipLeft.slope) < 1e-6)
        precondition(lipMid.y > 0.0 && lipMid.y < earRaise && lipMid.slope < 0.0)
        precondition(abs(lipRight.y) < 1e-6 && abs(lipRight.slope) < 1e-6)
        let pocketWallH = pocketW * SLNotePocketGeometry.wallHeightRatio
        let pocketBottomCenter = CGPoint(x: 178.5, y: 332.0)
        let pocketOriginLT = CGPoint(x: pocketBottomCenter.x - pocketW * 0.5, y: pocketBottomCenter.y - pocketWallH)
        precondition(SLNotePocketGeometry.signedDistanceToLip(point: CGPoint(x: pocketOriginLT.x + pocketW * 0.80, y: pocketOriginLT.y - 12.0), pocketOriginLT: pocketOriginLT, pocketWidth: pocketW) < 0.0)
        precondition(SLNotePocketGeometry.signedDistanceToLip(point: CGPoint(x: pocketOriginLT.x + pocketW * 0.80, y: pocketOriginLT.y + 18.0), pocketOriginLT: pocketOriginLT, pocketWidth: pocketW) > 0.0)

        // R5.2: Distinct 1/2/3/5-card fan poses (cards 4 & 5 never collapse onto each other)
        let poseSingle = SLNotePocketGeometry.cardPoseTarget(index: 0, count: 1, scale: 1.0)
        precondition(abs(poseSingle.fanOffsetXPt) < 1e-6 && abs(poseSingle.fanAngleDeg) < 1e-6 && abs(poseSingle.fanLiftPt - 75.0) < 1e-6)
        let fivePoses = (0..<5).map { SLNotePocketGeometry.cardPoseTarget(index: $0, count: 5, scale: 1.0) }
        for i in 1..<5 {
            precondition(fivePoses[i].restExposePt < fivePoses[i - 1].restExposePt)
            precondition(fivePoses[i].fanOffsetXPt > fivePoses[i - 1].fanOffsetXPt + 15.0)
            precondition(fivePoses[i].fanAngleDeg > fivePoses[i - 1].fanAngleDeg + 5.0)
        }
        precondition(abs(fivePoses[0].fanAngleDeg - (-12.6)) < 1e-6 && abs(fivePoses[4].fanAngleDeg - 12.6) < 1e-6)
        precondition(abs(fivePoses[0].fanOffsetXPt - (-41.0)) < 1e-4 && abs(fivePoses[4].fanOffsetXPt - 41.0) < 1e-4)
        precondition(abs(fivePoses[2].fanLiftPt - 75.0) < 1e-6 && abs(fivePoses[0].fanLiftPt - 59.0) < 1e-6)

        // R5.3: Pull displacement rubber-band & open release thresholds (68pt or 42pt + 650pt/s)
        precondition(abs(SLNotePocketGeometry.pullDisplacement(rawUpward: 40.0) - 40.0) < 1e-6)
        precondition(abs(SLNotePocketGeometry.pullDisplacement(rawUpward: 68.0) - 68.0) < 1e-6)
        let pullHigh = SLNotePocketGeometry.pullDisplacement(rawUpward: 120.0)
        precondition(pullHigh > 68.0 && pullHigh < 82.0)
        precondition(!SLNotePocketGeometry.shouldOpenOnPullRelease(upwardPull: 40.0, upwardVelocity: 900.0))
        precondition(!SLNotePocketGeometry.shouldOpenOnPullRelease(upwardPull: 60.0, upwardVelocity: 600.0))
        precondition(SLNotePocketGeometry.shouldOpenOnPullRelease(upwardPull: 42.0, upwardVelocity: 650.0))
        precondition(SLNotePocketGeometry.shouldOpenOnPullRelease(upwardPull: 68.0, upwardVelocity: 0.0))

        // R5.4: Single-clock pocket controller staggered expand, lip-occluded hit-test, tap lift, pull rebound (<= 3pt overshoot) & collapse
        let noteShelf = SLNotePocketGroup.grouped(seed.notes, seed: seed, isTopic: false)
        let topicShelf = SLNotePocketGroup.grouped(seed.knowledge_nodes.map(\.pocketArticle), seed: seed, isTopic: true)
        for shelf in [noteShelf, topicShelf] {
            precondition(shelf.map(\.subjectID) == seed.subjects.map(\.id))
            for group in shelf {
                precondition(group.previewArticles.count == 5)
                precondition(group.previewArticles.allSatisfy { $0.subject_id == group.subjectID })
            }
        }
        precondition(noteShelf.reduce(0) { $0 + $1.totalCount } == seed.notes.count)
        precondition(topicShelf.reduce(0) { $0 + $1.totalCount } == seed.knowledge_nodes.count)
        precondition(topicShelf.allSatisfy { $0.isTopic && $0.previewArticles.allSatisfy { $0.node_id == $0.id } })

        let sampleNotes = noteShelf[0].previewArticles
        precondition(sampleNotes.count == 5)
        let pocketCtrl = SLNotePocketController()
        pocketCtrl.syncArticles(sampleNotes)
        var pocketClock: CFTimeInterval = 30.0
        pocketCtrl.setExpanded(true, reduceMotion: false, now: pocketClock)
        precondition(pocketCtrl.isExpanded && pocketCtrl.isAnimating)
        // The first card is already moving before the next spring starts.
        pocketCtrl.advanceClock(to: pocketClock + 0.030)
        precondition((pocketCtrl.cardStates[sampleNotes[0].id]?.expand ?? 0) > 0.05)
        precondition((pocketCtrl.cardStates[sampleNotes[4].id]?.expand ?? 1) < 1e-6)
        for _ in 0..<180 {
            pocketClock += (1.0 / 120.0)
            pocketCtrl.advanceClock(to: pocketClock)
        }
        precondition(!pocketCtrl.isAnimating)
        for art in sampleNotes {
            precondition(abs((pocketCtrl.cardStates[art.id]?.expand ?? 0) - 1.0) < 0.01)
        }

        // Exposed card hit-test succeeds on topmost card's exposed tap point and strictly rejects touches below front lip
        let expandedCards = pocketCtrl.buildRenderCards(articles: sampleNotes, pocketWidthPt: pocketW)
        let topCard = expandedCards[4]
        let topTapPt = SLNotePocketGeometry.exposedTapPoint(for: topCard, pocketBottomCenter: pocketBottomCenter)
        precondition(SLNotePocketGeometry.hitTestExposedCard(point: topTapPt, cards: expandedCards, pocketOriginLT: pocketOriginLT, pocketWidth: pocketW, pocketBottomCenter: pocketBottomCenter) == topCard.articleID)
        let belowLipPt = CGPoint(x: pocketBottomCenter.x, y: pocketBottomCenter.y - 24.0)
        precondition(SLNotePocketGeometry.hitTestExposedCard(point: belowLipPt, cards: expandedCards, pocketOriginLT: pocketOriginLT, pocketWidth: pocketW, pocketBottomCenter: pocketBottomCenter) == nil)

        // Tap card once -> lifts; second tap on same card -> opens; pull below threshold rebounds with <= 3pt overshoot
        precondition(!pocketCtrl.tapCard(articleID: topCard.articleID, reduceMotion: false, now: pocketClock))
        precondition(pocketCtrl.liftedArticleID == topCard.articleID)
        pocketClock += 0.24
        pocketCtrl.advanceClock(to: pocketClock)
        let liftedStack = pocketCtrl.buildRenderCards(articles: sampleNotes, pocketWidthPt: pocketW)
        precondition(liftedStack[4].liftAboveBottomPt > topCard.liftAboveBottomPt + 55)
        precondition(liftedStack[3].xOffsetPt < expandedCards[3].xOffsetPt)
        precondition(liftedStack[4].liftProgress > 0.9)
        precondition(pocketCtrl.tapCard(articleID: topCard.articleID, reduceMotion: false, now: pocketClock))
        pocketCtrl.beginPull(articleID: topCard.articleID)
        pocketCtrl.updatePull(articleID: topCard.articleID, rawUpwardPt: 36.0, upwardVelocity: 240.0)
        precondition(!pocketCtrl.endPull(articleID: topCard.articleID, rawUpwardPt: 36.0, upwardVelocity: 240.0, reduceMotion: false, now: pocketClock))
        pocketClock += 0.05
        pocketCtrl.advanceClock(to: pocketClock)
        let rebound = pocketCtrl.cardStates[topCard.articleID]?.pullPt ?? 0
        precondition(rebound > 0 && rebound < 68)
        pocketCtrl.beginPull(articleID: topCard.articleID)
        pocketCtrl.updatePull(articleID: topCard.articleID, rawUpwardPt: 0, upwardVelocity: 0)
        precondition(abs((pocketCtrl.cardStates[topCard.articleID]?.pullPt ?? 0) - rebound) < 1e-6)
        precondition(!pocketCtrl.endPull(articleID: topCard.articleID, rawUpwardPt: 0, upwardVelocity: 0, reduceMotion: false, now: pocketClock))
        var minReboundPull: Double = 0.0
        for _ in 0..<140 {
            pocketClock += (1.0 / 120.0)
            pocketCtrl.advanceClock(to: pocketClock)
            minReboundPull = min(minReboundPull, pocketCtrl.cardStates[topCard.articleID]?.pullPt ?? 0.0)
        }
        precondition(minReboundPull >= -Double(SLNotePocketGeometry.maxReboundOvershootPt) - 1e-6)

        // Reverse-staggered collapse dips with B07 ~6px floor settle overshoot before resting at 0 and stopping display link
        pocketCtrl.setExpanded(false, reduceMotion: false, now: pocketClock)
        var minCollapseExpand: Double = 1.0
        for _ in 0..<180 {
            pocketClock += (1.0 / 120.0)
            pocketCtrl.advanceClock(to: pocketClock)
            minCollapseExpand = min(minCollapseExpand, pocketCtrl.cardStates[topCard.articleID]?.expand ?? 1.0)
        }
        precondition(minCollapseExpand < -0.025 && minCollapseExpand >= SLNotePocketGeometry.maxCollapseSinkRatio - 1e-6)
        precondition(!pocketCtrl.isExpanded && !pocketCtrl.isAnimating)
        for art in sampleNotes {
            precondition(abs(pocketCtrl.cardStates[art.id]?.expand ?? 1.0) < 0.01)
        }

        // B04 peak elastic fan overshoot, B05 selection reorder on drop, and B06 lip concealment lock/unlock
        pocketCtrl.setExpanded(true, reduceMotion: false, now: pocketClock)
        var peakFanExpand: Double = 0.0
        for _ in 0..<180 {
            pocketClock += (1.0 / 120.0)
            pocketCtrl.advanceClock(to: pocketClock)
            peakFanExpand = max(peakFanExpand, pocketCtrl.cardStates[topCard.articleID]?.expand ?? 0.0)
        }
        precondition(peakFanExpand > 1.08 && peakFanExpand <= SLNotePocketGeometry.maxExpandOvershootRatio + 1e-6)
        let rearCardID = sampleNotes[1].id
        precondition(!pocketCtrl.tapCard(articleID: rearCardID, reduceMotion: false, now: pocketClock))
        pocketClock += 0.055
        pocketCtrl.advanceClock(to: pocketClock)
        let earlyExtract = pocketCtrl.buildRenderCards(articles: sampleNotes, pocketWidthPt: pocketW)
        if let extracting = earlyExtract.first(where: { $0.articleID == rearCardID }) {
            // B05: Early upward pull holds fan angle (< -4.5°) before crossing lip and rotating to 0°
            precondition(extracting.angleRadians * 180.0 / .pi < -4.5)
        }
        for _ in 0..<80 {
            pocketClock += (1.0 / 120.0)
            pocketCtrl.advanceClock(to: pocketClock)
        }
        precondition(pocketCtrl.orderedArticleIDs.last == rearCardID && pocketCtrl.liftedArticleID == rearCardID)
        pocketCtrl.dropLiftedCard(reduceMotion: false, now: pocketClock)
        for _ in 0..<140 {
            pocketClock += (1.0 / 120.0)
            pocketCtrl.advanceClock(to: pocketClock)
        }
        precondition(pocketCtrl.orderedArticleIDs.last == rearCardID)
        let reorderedFan = pocketCtrl.buildRenderCards(articles: sampleNotes, pocketWidthPt: pocketW)
        precondition(reorderedFan.last?.articleID == rearCardID && (reorderedFan.last?.angleRadians ?? 0) > 0.18)
        for card in reorderedFan {
            let original = expandedCards.first { $0.articleID == card.articleID }
            precondition(original?.indexBadge == card.indexBadge)
        }

        // B06: Concealing (locking) pocket retracts all card peeks below the lip; unlocking restores peek
        pocketCtrl.setConcealed(true, reduceMotion: false, now: pocketClock)
        for _ in 0..<160 {
            pocketClock += (1.0 / 120.0)
            pocketCtrl.advanceClock(to: pocketClock)
        }
        precondition(pocketCtrl.isConcealed && !pocketCtrl.isExpanded && abs(pocketCtrl.concealProgress - 1.0) < 0.01)
        let concealedCards = pocketCtrl.buildRenderCards(articles: sampleNotes, pocketWidthPt: pocketW)
        for card in concealedCards {
            let candidatePt = SLNotePocketGeometry.exposedTapPoint(for: card, pocketBottomCenter: pocketBottomCenter)
            precondition(SLNotePocketGeometry.hitTestExposedCard(point: candidatePt, cards: concealedCards, pocketOriginLT: pocketOriginLT, pocketWidth: pocketW, pocketBottomCenter: pocketBottomCenter) == nil)
        }
        pocketCtrl.setConcealed(false, reduceMotion: true, now: pocketClock)
        precondition(!pocketCtrl.isConcealed && abs(pocketCtrl.concealProgress) < 1e-6)

        // Reduce Motion immediate path leaves zero active clock
        pocketCtrl.setExpanded(true, reduceMotion: true, now: pocketClock)
        precondition(pocketCtrl.isExpanded && !pocketCtrl.isAnimating)
        pocketCtrl.setExpanded(false, reduceMotion: true, now: pocketClock)
        precondition(!pocketCtrl.isExpanded && !pocketCtrl.isAnimating)

        let nightNotes = noteShelf[3].previewArticles
        pocketCtrl.syncArticles(nightNotes, reduceMotion: true, now: pocketClock)
        pocketCtrl.setExpanded(true, reduceMotion: true, now: pocketClock)
        let heldID = nightNotes[0].id
        precondition(!pocketCtrl.tapCard(articleID: heldID, reduceMotion: false, now: pocketClock))
        for _ in 0..<90 {
            pocketClock += 1.0 / 120.0
            pocketCtrl.advanceClock(to: pocketClock)
        }
        precondition(pocketCtrl.orderedArticleIDs.first == heldID)
        precondition((pocketCtrl.cardStates[heldID]?.lift ?? 0) > 0.95)
        let preview = pocketCtrl.buildRenderCards(articles: nightNotes, pocketWidthPt: pocketW)
        precondition((preview.first?.angleRadians ?? 0) < -0.2)
        precondition(preview.max(by: { $0.zOrder < $1.zOrder })?.articleID == heldID)
        pocketCtrl.pause()

        // R5.5: Real cover texture left/right split-color diagnostic swap proof (Spec 7.3)
        func sampleRGB(_ img: UIImage, normX: CGFloat, normY: CGFloat) -> (Int, Int, Int) {
            guard let cg = img.cgImage else {
                preconditionFailure("Unable to inspect rendered cover pixels")
            }
            let w = max(1, cg.width)
            let h = max(1, cg.height)
            var rgba = [UInt8](repeating: 0, count: w * h * 4)
            let cs = CGColorSpaceCreateDeviceRGB()
            let ok = rgba.withUnsafeMutableBytes { ptr -> Bool in
                guard let base = ptr.baseAddress,
                      let ctx = CGContext(
                        data: base,
                        width: w,
                        height: h,
                        bitsPerComponent: 8,
                        bytesPerRow: w * 4,
                        space: cs,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                      ) else {
                    return false
                }
                ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
                return true
            }
            precondition(ok)
            let x = min(w - 1, max(0, Int(CGFloat(w) * normX)))
            let y = min(h - 1, max(0, Int(CGFloat(h) * normY)))
            let off = (y * w + x) * 4
            return (Int(rgba[off]), Int(rgba[off + 1]), Int(rgba[off + 2]))
        }
        let coverRedBlue = SLNoteCoverRenderer.renderUIImage(
            articleID: 9901, subjectID: 1, title: "透色验证", indexBadge: "01",
            sizePt: CGSize(width: 120, height: 90), scale: 1.0,
            diagnosticSplitColors: (UIColor(red: 0.92, green: 0.14, blue: 0.14, alpha: 1), UIColor(red: 0.12, green: 0.30, blue: 0.94, alpha: 1))
        )
        let coverBlueRed = SLNoteCoverRenderer.renderUIImage(
            articleID: 9901, subjectID: 1, title: "透色验证", indexBadge: "01",
            sizePt: CGSize(width: 120, height: 90), scale: 1.0,
            diagnosticSplitColors: (UIColor(red: 0.12, green: 0.30, blue: 0.94, alpha: 1), UIColor(red: 0.92, green: 0.14, blue: 0.14, alpha: 1))
        )
        let rbL = sampleRGB(coverRedBlue, normX: 0.20, normY: 0.78)
        let rbR = sampleRGB(coverRedBlue, normX: 0.80, normY: 0.78)
        let brL = sampleRGB(coverBlueRed, normX: 0.20, normY: 0.78)
        let brR = sampleRGB(coverBlueRed, normX: 0.80, normY: 0.78)
        precondition(rbL.0 > rbL.2 + 120 && rbR.2 > rbR.0 + 120)
        precondition(brL.2 > brL.0 + 120 && brR.0 > brR.2 + 120)

        // R7: Unified Hall single-pass snapshot parity, 8x4 bidirectional subject-module linkage, O(1) stamp & 4-tone smoked mineral palette
        let unifiedSnap = SLStudyHallSnapshot.capture(from: self, subjectFilter: 0)
        precondition(unifiedSnap.notePocketGroups.count == 4 && unifiedSnap.topicPocketGroups.count == 4)
        precondition(unifiedSnap.notePocketGroups.reduce(0) { $0 + $1.totalCount } == seed.notes.count)
        precondition(unifiedSnap.topicPocketGroups.reduce(0) { $0 + $1.totalCount } == seed.knowledge_nodes.count)
        for kind in SLStudyModuleKind.allCases {
            for sid in 1...4 {
                guard let m = unifiedSnap.subjectMetric(for: kind, subjectID: sid) else {
                    preconditionFailure("Missing subject metric for \(kind) subject \(sid)")
                }
                precondition(m.subjectID == sid && !m.moduleBadge.isEmpty && !m.quickActionTitle.isEmpty)
            }
        }
        precondition(unifiedSnap.subjectMetric(for: .practice, subjectID: 3)?.targetRoute == "/practice")
        precondition(unifiedSnap.subjectMetric(for: .flashcards, subjectID: 2)?.targetRoute == "/flashcards")
        precondition(unifiedSnap.subjectMetric(for: .knowledgeMap, subjectID: 1)?.targetRoute == "/knowledge/map")
        precondition(unifiedSnap.subjectMetric(for: .mathLab, subjectID: 3)?.isBoundTarget == true)
        precondition(unifiedSnap.subjectMetric(for: .mathLab, subjectID: 1)?.isBoundTarget == false)
        precondition(unifiedSnap.subjectMetric(for: .itLab, subjectID: 4)?.isBoundTarget == true)
        precondition(unifiedSnap.subjectMetric(for: .itLab, subjectID: 2)?.isBoundTarget == false)

        // Smoked mineral palette: 4 distinct subject linear RGBs in translucent mid-dark luminance range (0.015 .. 0.16)
        let smokedLinear = (1...4).map { SLHallSmokedPocketPalette.linearRGB(forSubjectID: $0) }
        for i in 0..<4 {
            let c = smokedLinear[i]
            let lum = 0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z
            precondition(lum > 0.015 && lum < 0.16)
            for j in (i + 1)..<4 {
                let dx = c.x - smokedLinear[j].x
                let dy = c.y - smokedLinear[j].y
                let dz = c.z - smokedLinear[j].z
                precondition(dx * dx + dy * dy + dz * dz > 0.000225)
            }
        }

        // Cache key strictly isolates `.archiveHall` smoked appearance from `.studioPaper`
        let sampleGroup = unifiedSnap.notePocketGroups[0]
        let hallFrame = SLPocketRenderFrame.makeCollapsedHallFrame(group: sampleGroup, slotWidth: 184.5, displayScale: 3.0, lowPower: false)
        let studioFrame = SLPocketRenderFrame(
            subjectID: hallFrame.subjectID,
            appearance: .studioPaper,
            canvasSizePt: hallFrame.canvasSizePt,
            pocketWidthPt: hallFrame.pocketWidthPt,
            pocketBottomCenterPt: hallFrame.pocketBottomCenterPt,
            tone: hallFrame.tone,
            cards: hallFrame.cards,
            fanProgress: 0,
            scale: 3.0,
            lowPower: false
        )
        let hallKey = SLPocketStaticSnapshotCache.makeCacheKey(for: hallFrame, isConcealed: false)
        let studioKey = SLPocketStaticSnapshotCache.makeCacheKey(for: studioFrame, isConcealed: false)
        precondition(hallKey != studioKey)

        // Same-length edits must refresh both the printed cover and the article behind it.
        let hallCache = SLStudyHallCache()
        precondition(hallCache.snapshot(from: self) == unifiedSnap)
        let stampBase = SLStudyHallProgressStamp(from: self, subjectFilter: 0, dayStamp: 100)
        let stampSame = SLStudyHallProgressStamp(from: self, subjectFilter: 0, dayStamp: 100)
        let stampFilter = SLStudyHallProgressStamp(from: self, subjectFilter: 3, dayStamp: 100)
        precondition(stampBase == stampSame && stampBase != stampFilter)
        progress.notes.insert(Article(id: -901, subject_id: 1, title: "初稿", raw_text_md: "内容"), at: 0)
        let stampNoteA = SLStudyHallProgressStamp(from: self, subjectFilter: 0, dayStamp: 100)
        precondition(hallCache.snapshot(from: self, active: false) == unifiedSnap)
        let draftSnapshot = hallCache.snapshot(from: self)
        precondition(draftSnapshot.noteCount == unifiedSnap.noteCount + 1)
        progress.notes[0].title = "改稿"
        let stampNoteB = SLStudyHallProgressStamp(from: self, subjectFilter: 0, dayStamp: 100)
        precondition(stampNoteA != stampBase && stampNoteA != stampNoteB)
        precondition(hallCache.snapshot(from: self).notePocketGroups != draftSnapshot.notePocketGroups)
        progress.notes[0].raw_text_md = "修订"
        let revised = hallCache.snapshot(from: self).notePocketGroups.first { $0.subjectID == 1 }
        precondition(revised?.previewArticles.first?.raw_text_md == "修订")
        try restore(backup)

        try "Practice, mistakes, FSRS, exam, 500-point sections, disk persistence, ZSB import, recovery, layout, graph, models, optical archive, frosted pocket and remote protocol OK".write(to:Desk.directory.appending(path:"checks.txt"),atomically:true,encoding:.utf8)
    }
}
#endif
