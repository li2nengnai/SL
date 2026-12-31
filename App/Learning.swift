import SwiftUI
import JavaScriptCore

struct Subject: Codable, Identifiable { let id: Int; let code, name: String }
struct Rubric: Codable { let keyword: String; let description: String; let score: Double }
struct Question: Codable, Identifiable {
    var id: Int
    let uid: String
    let subject, node, blanks: Int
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
    var uid: String? = nil
    var id, subject_id: Int
    var front_md, back_md, mnemonic_hint: String
}
struct Article: Codable, Identifiable {
    var uid: String? = nil
    var id, subject_id: Int
    var title, raw_text_md: String
    var node_id: Int? = nil
}
struct Topic: Codable, Identifiable {
    let id, subject_id: Int
    let uid: String
    let subject_code: String?
    let parent_id: Int?
    let title, summary_md: String
    let level: Int?
    let weight: Int?
    let sort_order: Int?
}
struct KnowledgeEdge: Codable, Identifiable, Equatable {
    let id, subject_id, source_node_id, target_node_id: Int
    let relation_type, label: String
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
    let exam_profiles: [ExamProfile]
    let flashcards: [Card]
    let notes: [Article]
    let knowledge_nodes: [Topic]
    let knowledge_edges: [KnowledgeEdge]
    let schools: [School]
    let score_lines: [ScoreLine]
    func subject(_ id: Int) -> String { subjects.first { $0.id == id }?.name ?? "自建" }
    func subjectCode(_ id: Int) -> String { subjects.first { $0.id == id }?.code ?? "" }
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

struct ExamProfile: Decodable {
    struct Config: Decodable {
        var subject_code: String
        var full_score, duration_min: Int
    }
    var is_default: Bool
    var subject_configs_json: [Config]
}

struct PaperPart: Codable {
    var subject, start, count, minutes, points: Int
    var range: Range<Int> { start..<(start + count) }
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
    var sections = [PaperPart]()
    var currentPart = 0
    var waiting = false
    var range: Range<Int> { sections.isEmpty ? ids.indices : sections[currentPart].range }
    var more: Bool { currentPart + 1 < sections.count }
    func subtotal(_ part: PaperPart) -> Double {
        let values = results[part.range]
        let sum = values.reduce(0.0) { $0 + $1.score / $1.total }
        return sum * Double(part.points) / Double(part.count)
    }
    var score: Double {
        if sections.isEmpty { return results.reduce(0) { $0 + $1.score } }
        return sections.reduce(0) { $0 + subtotal($1) }
    }
    var maximum: Double {
        if sections.isEmpty { return results.reduce(0) { $0 + $1.total } }
        return Double(sections.reduce(0) { $0 + $1.points })
    }
    var validLayout: Bool {
        guard ids.indices.contains(index) else { return false }
        if sections.isEmpty { return !waiting }
        guard sections.indices.contains(currentPart), sections.count <= 4 else { return false }
        var cursor = 0
        for part in sections {
            guard part.start == cursor, (1...ids.count).contains(part.count), (1...300).contains(part.minutes), (1...500).contains(part.points) else { return false }
            cursor += part.count
        }
        return cursor == ids.count && range.contains(index) && (submitted == nil || results.count == ids.count)
    }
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
    var additional = [Int:Question]()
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
    var migratedSeedCount: Int? = nil
}

@MainActor final class Learning: ObservableObject {
    static let legacySeedQuestionCount = 350
    let seed: Seed
    let byID: [Int:Question]
    private let js = JSContext()!
    @Published var storageError: String?
    @Published var progress: ProgressData { didSet { save() } }
    private var canSave = true
    static var file: URL { Desk.directory.appending(path: "StudyProgress.json") }
    var questions: [Question] {
        let importedUIDs = Set(progress.additional.values.map(\.uid))
        return seed.questions.filter { !importedUIDs.contains($0.uid) }
            + progress.additional.values.sorted { $0.id > $1.id }
    }
    func question(_ id: Int) -> Question? { progress.additional[id] ?? byID[id] }
    var cards: [Card] {
        let importedUIDs = Set(progress.cards.compactMap(\.uid))
        return progress.cards + seed.flashcards.filter { card in
            guard let uid = card.uid else { return true }
            return !importedUIDs.contains(uid)
        }
    }
    var articles: [Article] {
        let importedUIDs = Set(progress.notes.compactMap(\.uid))
        return progress.notes + seed.notes.filter { note in
            guard let uid = note.uid else { return true }
            return !importedUIDs.contains(uid)
        }
    }
    var errors: [Question] {
        let all = progress.practice + progress.exams.flatMap(\.results)
        let latest = Dictionary(grouping: all, by: \.question).compactMapValues { group in group.max { $0.date < $1.date } }
        return questions.filter { q in
            if progress.bookmarked.contains(q.id) { return true }
            guard let last = latest[q.id] else { return false }
            return ["wrong","partial","unanswered"].contains(last.status)
        }
    }

    init() {
        // These two files are produced and verified together before packaging.
        let source = Bundle.main.url(forResource: "Study", withExtension: "json")!
        let loadedSeed = try! JSONDecoder().decode(Seed.self,from:Data(contentsOf:source))
        seed = loadedSeed
        byID = Dictionary(uniqueKeysWithValues: loadedSeed.questions.map { ($0.id,$0) })
        js.evaluateScript(try! String(contentsOf: Bundle.main.url(forResource:"Grading",withExtension:"js")!,encoding:.utf8))
        var migrated = false
        if FileManager.default.fileExists(atPath: Self.file.path) {
            do {
                var loaded = try JSONDecoder().decode(ProgressData.self,from:Data(contentsOf:Self.file))
                migrated = Self.migrateIfNeeded(&loaded, seed: loadedSeed)
                progress = loaded
            } catch {
                progress = ProgressData(migratedSeedCount: loadedSeed.questions.count)
                canSave = false
                storageError = "进度文件无法读取。已保留原文件，请恢复备份。"
            }
        } else {
            progress = ProgressData(migratedSeedCount: loadedSeed.questions.count)
        }
        if migrated { save() }
    }

    @discardableResult
    private static func migrateIfNeeded(_ data: inout ProgressData, seed: Seed) -> Bool {
        let currentCount = seed.questions.count
        if data.migratedSeedCount == currentCount { return false }
        let previousCount = min(data.migratedSeedCount ?? legacySeedQuestionCount, currentCount)
        let importedUIDs = Set(data.additional.values.map(\.uid))
        var remapped = data.positions
        for (subject, oldIndex) in data.positions {
            let importedForSubject = data.additional.values
                .filter { $0.subject == subject }
                .sorted { $0.id > $1.id }
            let oldBuiltins = seed.questions.filter {
                $0.id <= previousCount && $0.subject == subject && !importedUIDs.contains($0.uid)
            }
            let oldOrder = oldBuiltins + importedForSubject
            guard !oldOrder.isEmpty else { continue }
            let clamped = min(max(0, oldIndex), oldOrder.count - 1)
            let targetID = oldOrder[clamped].id
            let newBuiltins = seed.questions.filter {
                $0.subject == subject && !importedUIDs.contains($0.uid)
            }
            let newOrder = newBuiltins + importedForSubject
            if let mapped = newOrder.firstIndex(where: { $0.id == targetID }) {
                remapped[subject] = mapped
            }
        }
        data.positions = remapped
        data.migratedSeedCount = currentCount
        return true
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

    func startStandardExam(limit: Int) {
        guard let config = seed.exam_profiles.first(where:\.is_default) else { return }
        var ids = [Int]()
        var parts = [PaperPart]()
        for spec in config.subject_configs_json {
            guard let subject = seed.subjects.first(where:{ $0.code == spec.subject_code }) else { return }
            let group = questions.filter { $0.subject == subject.id }.shuffled().prefix(limit).map(\.id)
            guard !group.isEmpty else { return }
            parts.append(PaperPart(subject:subject.id,start:ids.count,count:group.count,minutes:spec.duration_min,points:spec.full_score))
            ids.append(contentsOf:group)
        }
        guard let first = parts.first else { return }
        progress.exam = Paper(title:"四科模考 · " + Date().formatted(date:.abbreviated,time:.shortened),
                              ids:ids,deadline:Date().addingTimeInterval(Double(first.minutes * 60)),sections:parts)
    }

    func submitSection() {
        guard var paper = progress.exam else { return }
        if paper.more {
            paper.currentPart += 1
            paper.index = paper.range.lowerBound
            paper.waiting = true
            progress.exam = paper
        } else {
            finishExam()
        }
    }

    func startNextSection() {
        guard var paper = progress.exam, paper.waiting else { return }
        paper.deadline = Date().addingTimeInterval(Double(paper.sections[paper.currentPart].minutes * 60))
        paper.waiting = false
        progress.exam = paper
    }

    func finishExam() {
        guard var paper = progress.exam else { return }
        for id in paper.ids {
            guard let q = question(id), let result = grade(q,paper.answers[id] ?? Response()) else { return }
            paper.results.append(result)
        }
        paper.submitted = .now
        var next = progress
        next.exams.insert(paper, at: 0)
        next.exam = nil
        progress = next
    }

    func restore(_ data: Data) throws {
        var p = try JSONDecoder().decode(ProgressData.self, from:data)
        let ids = Set(p.cards.map(\.id))
        let noteIDs = Set(p.notes.map(\.id))
        guard p.version == 1, (1...500).contains(p.goal), p.additional.allSatisfy({ $0.key < 0 && $0.key == $0.value.id }), ids.count == p.cards.count, noteIDs.count == p.notes.count,
              ids.allSatisfy({ $0 < 0 }), noteIDs.allSatisfy({ $0 < 0 }),
              p.ratings.allSatisfy({ (1...4).contains($0.rating) }),
              seed.subjects.contains(where: { $0.id == p.subject }),
              (p.exams + [p.exam].compactMap { $0 }).allSatisfy({ paper in
                  paper.validLayout && paper.ids.allSatisfy { byID[$0] != nil || p.additional[$0] != nil }
              }) else { throw CocoaError(.fileReadCorruptFile) }
        Self.migrateIfNeeded(&p, seed: seed)
        let encoded = try JSONEncoder().encode(p)
        try encoded.write(to:Self.file,options:.atomic)
        canSave = true
        progress = p
    }
}

struct ContentImport: Decodable {
    var questions: [Question]
    var cards: [Card]
    var notes: [Article]
    var count: Int
    var skipped: Int { count - questions.count - cards.count - notes.count }
    var summary: String { "\(questions.count) 题 · \(cards.count) 张卡 · \(notes.count) 篇笔记，跳过 \(skipped) 项" }
}

extension Learning {
    func importedContent(_ data: Data) throws -> ContentImport {
        let subjects = Dictionary(uniqueKeysWithValues:seed.subjects.map { ($0.code,$0.id) })
        let nodes = Dictionary(uniqueKeysWithValues:seed.knowledge_nodes.map { ($0.uid,$0.id) })
        guard let text = String(data:data,encoding:.utf8),
              let value = js.objectForKeyedSubscript("zsbPackage")?.call(withArguments:[text, subjects, nodes]),
              value.isString, let converted = value.toString() else { throw CocoaError(.fileReadCorruptFile) }
        var incoming = try JSONDecoder().decode(ContentImport.self,from:Data(converted.utf8))
        var q = Set(questions.map(\.uid) + seed.questions.map(\.uid))
        var c = Set(cards.compactMap(\.uid) + seed.flashcards.compactMap(\.uid))
        var n = Set(articles.compactMap(\.uid) + seed.notes.compactMap(\.uid))
        incoming.questions = incoming.questions.filter { q.insert($0.uid).inserted }
        incoming.cards = incoming.cards.filter { guard let uid = $0.uid else { return false }; return c.insert(uid).inserted }
        incoming.notes = incoming.notes.filter { guard let uid = $0.uid else { return false }; return n.insert(uid).inserted }
        return incoming
    }

    func add(_ imported: ContentImport) {
        var next = progress
        var key = min(0, next.additional.keys.min() ?? 0)
        for var q in imported.questions {
            key -= 1
            q.id = key
            next.additional[key] = q
        }
        var cid = next.cards.map(\.id).min() ?? 0
        for var c in imported.cards {
            cid -= 1
            c.id = cid
            next.cards.append(c)
        }
        var nid = next.notes.map(\.id).min() ?? 0
        for var n in imported.notes {
            nid -= 1
            n.id = nid
            next.notes.append(n)
        }
        progress = next
    }
}
