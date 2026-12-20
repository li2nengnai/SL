#if DEBUG && targetEnvironment(simulator)
import SwiftUI

extension Learning {
    func checkOfflineStudy() throws {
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
        startStandardExam(limit:3)
        for i in 0..<4 {
            precondition(progress.exam?.currentPart == i && progress.exam?.range.count == 3)
            submitSection()
            if i < 3 { precondition(progress.exam?.waiting == true); startNextSection() }
        }
        precondition(progress.exams.first?.maximum == 500 && progress.exams.first?.score == 0)
        try restore(backup)
        var home = Library()
        let originalSpaces = home.spaces
        let remoteID = Tool.remoteDesktopID
        precondition(home.active.id == "personal" && home.active.pins.filter { $0.id == remoteID }.count == 1)
        precondition(home.spaces.dropFirst().allSatisfy { space in !space.pins.contains { $0.id == remoteID } })
        let area = CGSize(width: 351, height: 460)
        precondition(!home.addPin(Tool.remoteDesktop, in: area))
        var old = home
        old.active.pins.removeAll { $0.id == remoteID }
        old.active.pins[0].y = 0.42
        let restoredLayout = try Library.restored(from: JSONEncoder().encode(old))
        precondition(restoredLayout.spaces == old.spaces && restoredLayout.tool(remoteID) != nil)
        home.active.pins.append(Pin(id: "graph", x: 0, y: 0.65))
        home.active.primary = "graph"
        home.active.recent = ["graph"]
        home = try Library.restored(from: JSONEncoder().encode(home))
        precondition(home.spaces == originalSpaces && home.tool("graph") == nil)
        precondition(home.tool("/ai-tools")?.folder == .personal)
        precondition(home.tool("/practice")?.folder == .study)
        precondition(home.tool("make")?.folder == .spaces && Tool.remoteDesktop.folder == nil)
        let desk = Space(name:"试验")
        home.spaces.append(desk)
        home.current = desk.id
        let practice = home.tool("/practice")!
        precondition(home.addPin(practice, in: area))
        precondition(!home.addPin(practice, in: area))
        home.touch("/practice")
        let decoded = try JSONDecoder().decode(Library.self,from:JSONEncoder().encode(home))
        precondition(decoded.active.pins.first?.id == "/practice" && decoded.active.recent == ["/practice"])
        let otherSpaces = Array(home.spaces.dropLast())
        for item in Tool.builtins where item.kind == .study {
            _ = home.addPin(item, in: area)
        }
        let full = home.active.pins
        precondition(full.count == 12)
        precondition(!home.addPin(Tool.remoteDesktop, in: area))
        precondition(!home.addPin(Tool.builtins[0], in: area) && home.active.pins == full)
        var overlap = full[0]
        overlap.x = full[1].x
        precondition(!home.active.canPlace(overlap, in: area))
        overlap = full[0]
        overlap.size = 2
        precondition(!home.active.canPlace(overlap, in: area))
        home.active.pins.removeFirst()
        precondition(home.addPin(Tool.remoteDesktop, in: area))
        home.active.pins.removeAll { $0.id == Tool.remoteDesktopID }
        let reopened = try JSONDecoder().decode(Library.self, from: JSONEncoder().encode(home))
        precondition(reopened.active.pins == Array(full.dropFirst()))
        precondition(Array(reopened.spaces.dropLast()) == otherSpaces)
        home.remove(desk.id)
        precondition(home.active.id == "personal")
        try "Practice, mistakes, FSRS, exam, 500-point sections, disk persistence, ZSB import, recovery and layout OK".write(to:Desk.directory.appending(path:"checks.txt"),atomically:true,encoding:.utf8)
    }
}
#endif
