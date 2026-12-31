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

        // Round 1/2 tap suppression window check
        var launchCheck = SLStudyLaunchSession()
        launchCheck.armTapSuppression(0.35)
        precondition(launchCheck.shouldSuppressTap)
        launchCheck.reset()
        precondition(launchCheck.shouldSuppressTap)

        try "Practice, mistakes, FSRS, exam, 500-point sections, disk persistence, ZSB import, recovery, layout, graph, models and remote protocol OK".write(to:Desk.directory.appending(path:"checks.txt"),atomically:true,encoding:.utf8)
    }
}
#endif
