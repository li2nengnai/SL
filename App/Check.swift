#if DEBUG && targetEnvironment(simulator)
import SwiftUI

extension Learning {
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

        let scrubSpaces = [resolverLib.spaces[1], resolverLib.spaces[2]]
        precondition(SLStudyLaunchGeometry.scrubbedSpaceID(deltaX: 20, baseID: "learn", candidates: scrubSpaces) == "learn")
        precondition(SLStudyLaunchGeometry.scrubbedSpaceID(deltaX: 68, baseID: "learn", candidates: scrubSpaces) == "make")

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

        // Angle & scale & centerY & focusWeight boundary checks
        precondition(abs(SLGlassArchiveProjection.angleDegrees(forDistance: 0.0) - 50.0) < 1e-9)
        precondition(SLGlassArchiveProjection.angleDegrees(forDistance: 6.0) > 82.0 && SLGlassArchiveProjection.angleDegrees(forDistance: 6.0) < 83.0)
        precondition(abs(SLGlassArchiveProjection.scale(forDistance: 0.0) - 1.0) < 1e-6)
        precondition(SLGlassArchiveProjection.scale(forDistance: 7.0) > 0.80)
        precondition(abs(SLGlassArchiveProjection.centerY(forDistance: 0.0) - 129.0) < 1e-6)
        precondition(abs(SLGlassArchiveProjection.focusWeight(forSignedDistance: 0.0) - 1.0) < 1e-6)
        precondition(abs(SLGlassArchiveProjection.focusWeight(forSignedDistance: 0.80)) < 1e-6)
        precondition(abs(SLGlassArchiveProjection.focusWeight(forSignedDistance: -0.80)) < 1e-6)

        // X(r) C0 and C1 derivative continuity at r = 1 (value = 88, derivative = 56 on both sides)
        precondition(abs(SLGlassArchiveProjection.horizontalOffset(forDistance: 0.0)) < 1e-9)
        precondition(abs(SLGlassArchiveProjection.horizontalOffset(forDistance: 1.0) - 88.0) < 1e-9)
        let eps = 1e-6
        let xLeft = SLGlassArchiveProjection.horizontalOffset(forDistance: 1.0 - eps)
        let xMid = SLGlassArchiveProjection.horizontalOffset(forDistance: 1.0)
        let xRight = SLGlassArchiveProjection.horizontalOffset(forDistance: 1.0 + eps)
        let slopeLeft = (xMid - xLeft) / eps
        let slopeRight = (xRight - xMid) / eps
        precondition(abs(xRight - xLeft) < 2e-4)
        precondition(abs(slopeLeft - 56.0) < 1e-3 && abs(slopeRight - 56.0) < 1e-3)

        // Symmetry, strict monotonicity, zIndex ordering, and 8-slice hitTest at default focus q = 3.0
        var lastX: CGFloat = -1000
        for idx in 0..<8 {
            let p = SLGlassArchiveProjection.pose(index: idx, q: 3.0, stageWidth: 393.0)
            precondition(p.centerX > lastX)
            lastX = p.centerX
            let hit = SLGlassArchiveProjection.hitTest(point: CGPoint(x: p.centerX, y: p.centerY), count: 8, q: 3.0, stageWidth: 393.0)
            precondition(hit == idx)
        }
        let poseLeft = SLGlassArchiveProjection.pose(index: 2, q: 3.0, stageWidth: 393.0)
        let poseRight = SLGlassArchiveProjection.pose(index: 4, q: 3.0, stageWidth: 393.0)
        precondition(abs((poseLeft.centerX + poseRight.centerX) - 393.0) < 1e-4)
        precondition(SLGlassArchiveProjection.pose(index: 3, q: 3.0, stageWidth: 393.0).zIndex == 100.0)

        // Phase A2 Batch 2 (A2.4 + A2.5): Inspect 36° angle, subject-filtered snapshot, "暂无" zero-record accuracy, and commit target lock
        precondition(abs(SLGlassArchiveProjection.angleDegrees(forDistance: 0.0, inspectProgress: 1.0) - 36.0) < 1e-9)
        precondition(SLGlassArchiveProjection.angleDegrees(forDistance: 2.0, inspectProgress: 1.0) > 75.0)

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
        try restore(backup)

        let w0 = SLStudyLaunchGeometry.archiveMorphWeights(forProgress: 0.0)
        let wMid = SLStudyLaunchGeometry.archiveMorphWeights(forProgress: 0.50)
        let w1 = SLStudyLaunchGeometry.archiveMorphWeights(forProgress: 1.0)
        precondition(w0.capsuleStretch == 0 && w0.sliceSeparation == 0)
        precondition(wMid.capsuleStretch == 1 && wMid.liftAndMist == 1 && wMid.glassFolderAndPages > 0 && wMid.sliceSeparation == 0)
        precondition(w1.glassFolderAndPages == 1 && w1.sliceSeparation == 1)

        var commitLockSession = SLStudyLaunchSession()
        commitLockSession.lockCommit(target: .studyHall(destinationSpaces: []), destinationSpaceID: "learn", archiveFocusIndex: 3)
        precondition(commitLockSession.phase == .committing && commitLockSession.lockedDestinationSpaceID == "learn")
        precondition(commitLockSession.lockedPreviewTarget == .studyHall(destinationSpaces: []))

        try "Practice, mistakes, FSRS, exam, 500-point sections, disk persistence, ZSB import, recovery, layout, graph, models and remote protocol OK".write(to:Desk.directory.appending(path:"checks.txt"),atomically:true,encoding:.utf8)
    }
}
#endif
