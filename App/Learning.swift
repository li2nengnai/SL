import SwiftUI
import JavaScriptCore

struct Subject: Codable, Identifiable { let id: Int; let name: String }
struct Rubric: Codable { let keyword: String; let description: String; let score: Double }
struct Question: Codable, Identifiable {
    let id, subject, node, blanks: Int
    let type, text, solution, why, rule: String
    let options: [String:String]
    let tags: [String]
    let rubric: [Rubric]
    var typeTitle: String {
        ["single":"单选", "multiple":"多选", "judge":"判断", "fill":"填空", "calc":"计算", "essay":"简答"][type] ?? "问答"
    }
    var subjective: Bool { type == "calc" || type == "essay" }
    var choices: [String:String] { type == "judge" ? ["A":"正确", "B":"错误"] : options }
}
struct Card: Codable, Identifiable {
    var id, subject_id: Int
    var front_md, back_md, mnemonic_hint: String
}
struct Article: Codable, Identifiable {
    var id, subject_id: Int
    var title, raw_text_md: String
    var node_id: Int? = nil
}
struct Topic: Codable, Identifiable {
    let id, subject_id: Int
    let parent_id: Int?
    let title, summary_md: String
}
struct School: Codable, Identifiable {
    let id: Int
    let city, name, official_url, tuition_note: String
    let majors_json: [String]
}
struct ScoreLine: Codable, Identifiable {
    let id, year: Int
    let school_id: Int?
    let undergrad_major, joint_group, candidate_category: String
    let score, max_score: Double
}
struct Seed: Decodable {
    let subjects: [Subject]
    let questions: [Question]
    let flashcards: [Card]
    let notes: [Article]
    let knowledge_nodes: [Topic]
    let schools: [School]
    let score_lines: [ScoreLine]
    func subject(_ id: Int) -> String { subjects.first { $0.id == id }?.name ?? "自建" }
}

struct Response: Codable {
    var choices = [String]()
    var words = [String]()
    var summary: String { (choices.isEmpty ? words : choices).joined(separator:"、") }
    var answered: Bool { !choices.isEmpty || words.contains { !$0.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty } }
}

struct ResultItem: Codable, Identifiable {
    var id = UUID()
    var question: Int
    var response: Response
    var status: String
    var score, total: Double
    var date = Date()
    var label: String {
        ["correct":"正确","partial":"部分正确","wrong":"错误","pending_review":"待自评","unanswered":"未作答"][status] ?? "已自评"
    }
}

struct Paper: Codable, Identifiable {
    var id = UUID()
    var title: String
    var ids: [Int]
    var deadline: Date
    var index = 0
    var answers = [Int:Response]()
    var results = [ResultItem]()
    var submitted: Date?
    var score: Double { results.reduce(0) { $0 + $1.score } }
    var maximum: Double { results.reduce(0) { $0 + $1.total } }
    var summary: String {
        let pending = results.filter { $0.status == "pending_review" }.count
        return String(format: "%.1f / %.1f", score, maximum) + (pending > 0 ? " · \(pending) 道待自评" : " 分")
    }
}

struct Rating: Codable, Identifiable {
    var id = UUID()
    var card: Int
    var rating: Int
    var date: Date
    var due: Date
    var state: String
    static let labels = ["重来","困难","良好","简单"]
}

struct ProgressData: Codable {
    var version = 1
    var subject = 2
    var cardSubject = 0
    var positions = [Int:Int]()
    var drafts = [Int:Response]()
    var practice = [ResultItem]()
    var ratings = [Rating]()
    var cards = [Card]()
    var notes = [Article]()
    var bookmarked = Set<Int>()
    var exam: Paper?
    var exams = [Paper]()
    var goal = 10
    var focusEnd: Date?
    var focusLog = [Date]()
    var targets = Set<Int>()
    var lastTask = "/practice"
}

@MainActor final class Learning: ObservableObject {
    let seed: Seed
    let byID: [Int:Question]
    private let js = JSContext()!
    @Published var storageError: String?
    @Published var progress: ProgressData { didSet { save() } }
    private var canSave = true
    static var file: URL { Desk.directory.appending(path: "StudyProgress.json") }
    var cards: [Card] { progress.cards + seed.flashcards }
    var articles: [Article] { progress.notes + seed.notes }
    var errors: [Question] {
        let all = progress.practice + progress.exams.flatMap(\.results)
        let latest = Dictionary(grouping: all, by: \.question).compactMapValues { group in group.max { $0.date < $1.date } }
        return seed.questions.filter { q in
            if progress.bookmarked.contains(q.id) { return true }
            guard let last = latest[q.id] else { return false }
            return ["wrong","partial","unanswered"].contains(last.status)
        }
    }

    init() {
        // These two files are produced and verified together before packaging.
        let source = Bundle.main.url(forResource: "Study", withExtension: "json")!
        seed = try! JSONDecoder().decode(Seed.self,from:Data(contentsOf:source))
        byID = Dictionary(uniqueKeysWithValues: seed.questions.map { ($0.id,$0) })
        js.evaluateScript(try! String(contentsOf: Bundle.main.url(forResource:"Grading",withExtension:"js")!,encoding:.utf8))
        if FileManager.default.fileExists(atPath: Self.file.path) {
            do { progress = try JSONDecoder().decode(ProgressData.self,from:Data(contentsOf:Self.file)) }
            catch {
                progress = ProgressData()
                canSave = false
                storageError = "进度文件无法读取。已保留原文件，请恢复备份。"
            }
        } else { progress = ProgressData() }
    }

    private func save() {
        guard canSave else { return }
        do { try JSONEncoder().encode(progress).write(to: Self.file, options: .atomic) }
        catch { storageError = "进度保存失败，请检查设备空间。" }
    }

    func grade(_ q: Question, _ response: Response) -> ResultItem? {
        let payload: [String:Any]
        switch q.type {
        case "judge": payload = response.choices.isEmpty ? [:] : ["value":response.choices.first == "A"]
        case "single": payload = ["selected":response.choices.first ?? ""]
        case "multiple": payload = ["selected":response.choices]
        default: payload = ["blanks":response.words]
        }
        guard let raw = try? JSONSerialization.data(withJSONObject:payload),
              let script = js.objectForKeyedSubscript("evaluateAnswer"),
              let text = script.call(withArguments:[q.rule,String(decoding:raw,as:UTF8.self)])?.toString(),
              let result = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String:Any],
              let status = result["grading_status"] as? String, let score = result["score_obtained"] as? Double,
              let max = result["max_score"] as? Double else {
            storageError = "判分没有完成，作答已保留。"
            return nil
        }
        return ResultItem(question:q.id,response:response,status:response.answered ? status : "unanswered",score:score,total:max)
    }

    func review(_ card: Card, rating: Int) {
        let now = Date()
        let state = progress.ratings.last { $0.card == card.id }?.state ?? ""
        let date = ISO8601DateFormatter()
        date.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
        guard let raw = js.objectForKeyedSubscript("review")?.call(withArguments:[state,rating,now.timeIntervalSince1970*1000])?.toString(),
              let result = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String:Any],
              let stamp = result["due_at"] as? String, let due = date.date(from:stamp) else {
            storageError = "复习没有保存，请重试。"; return
        }
        progress.ratings.append(Rating(card:card.id,rating:rating,date:now,due:due,state:raw))
    }

    func dueCards(subject: Int, at now: Date) -> [Card] {
        var due = [Int:Date]()
        for r in progress.ratings { due[r.card] = r.due }
        let eligible = cards.filter { subject == 0 || $0.subject_id == subject }
        let ready = eligible.filter { (due[$0.id] ?? .distantFuture) <= now }
        return ready.sorted { (due[$0.id] ?? .distantFuture) < (due[$1.id] ?? .distantFuture) }
            + eligible.filter { due[$0.id] == nil }
    }

    func finishExam() {
        guard var paper = progress.exam else { return }
        for id in paper.ids {
            guard let q = byID[id], let result = grade(q,paper.answers[id] ?? Response()) else { return }
            paper.results.append(result)
        }
        paper.submitted = .now
        var next = progress
        next.exams.insert(paper, at: 0)
        next.exam = nil
        progress = next
    }

    func restore(_ data: Data) throws {
        let p = try JSONDecoder().decode(ProgressData.self, from:data)
        let ids = Set(p.cards.map(\.id))
        let noteIDs = Set(p.notes.map(\.id))
        guard p.version == 1, ids.count == p.cards.count, noteIDs.count == p.notes.count,
              ids.allSatisfy({ $0 < 0 }), noteIDs.allSatisfy({ $0 < 0 }),
              p.ratings.allSatisfy({ (1...4).contains($0.rating) }),
              seed.subjects.contains(where: { $0.id == p.subject }),
              (p.exams + [p.exam].compactMap { $0 }).allSatisfy({ paper in
                  paper.ids.indices.contains(paper.index) && paper.ids.allSatisfy { byID[$0] != nil }
              }) else { throw CocoaError(.fileReadCorruptFile) }
        try data.write(to:Self.file,options:.atomic)
        canSave = true
        progress = p
    }
}
