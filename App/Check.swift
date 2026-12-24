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
        try "Practice, mistakes, FSRS, exam, 500-point sections, disk persistence, ZSB import, recovery, layout and remote protocol OK".write(to:Desk.directory.appending(path:"checks.txt"),atomically:true,encoding:.utf8)
    }
}
#endif
