import assert from "node:assert/strict"
import fs from "node:fs"
import { stripTypeScriptTypes } from "node:module"
import path from "node:path"
import { fileURLToPath } from "node:url"
import vm from "node:vm"

const engineDir = path.dirname(fileURLToPath(import.meta.url))
const studyPath = path.join(engineDir, "Study.json")

function parseArgs(argv) {
  let seedsDir = null
  let check = false
  let write = false
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i]
    if (arg === "--seeds") {
      seedsDir = argv[++i]
    } else if (arg.startsWith("--seeds=")) {
      seedsDir = arg.slice("--seeds=".length)
    } else if (arg === "--check") {
      check = true
    } else if (arg === "--write") {
      write = true
    } else {
      throw new Error(`Unknown argument: ${arg}`)
    }
  }
  if (!seedsDir) {
    throw new Error("Missing required --seeds <directory> argument")
  }
  if (check === write) {
    throw new Error("Specify exactly one of --check or --write")
  }
  return { seedsDir: path.resolve(seedsDir), check, write }
}

function resolveJudgeBoolean(correct, options) {
  if (typeof correct === "boolean") return correct
  const key = String(correct).trim()
  const optionText = options && typeof options[key] === "string" ? options[key].trim() : ""
  const token = (optionText || key).toLowerCase()
  if (["正确", "对", "true", "t", "√", "yes", "是"].includes(token)) return true
  if (["错误", "错", "false", "f", "×", "no", "否"].includes(token)) return false
  throw new Error(`Cannot infer judge boolean from correct=${JSON.stringify(correct)} options=${JSON.stringify(options)}`)
}

function normalizeAnswer(q) {
  const ans = { ...(q.answer_json || {}) }
  const options = q.options_json && typeof q.options_json === "object" ? q.options_json : {}
  if (q.q_type === "judge" && typeof ans.correct !== "boolean") {
    ans.correct = resolveJudgeBoolean(ans.correct, options)
    return { answer: ans, normalizedKind: "judge" }
  }
  if (q.q_type === "fill" && (!Array.isArray(ans.blanks) || ans.blanks.length === 0)) {
    const raw = ans.correct
    const acceptable = Array.isArray(raw) ? raw.map(v => String(v)) : raw != null && String(raw).length > 0 ? [String(raw)] : []
    if (acceptable.length === 0) {
      throw new Error(`Fill question ${q.uid} missing acceptable answer`)
    }
    const blank = { acceptable }
    if (typeof ans.case_sensitive === "boolean") blank.case_sensitive = ans.case_sensitive
    const next = { ...ans, blanks: [blank] }
    delete next.correct
    return { answer: next, normalizedKind: "fill" }
  }
  if ((q.q_type === "calc" || q.q_type === "essay") && !ans.reference_md) {
    if (ans.correct == null || String(ans.correct).trim().length === 0) {
      throw new Error(`Subjective question ${q.uid} missing reference_md and correct`)
    }
    const next = { ...ans, reference_md: String(ans.correct) }
    delete next.correct
    return { answer: next, normalizedKind: q.q_type }
  }
  return { answer: ans, normalizedKind: null }
}

function loadEvaluator() {
  const source = ["grading", "fsrs5"].map(file => {
    const ts = fs.readFileSync(path.join(engineDir, `${file}.ts`), "utf8")
    return stripTypeScriptTypes(ts).replace(/^export /gm, "")
  }).join("\n")
  const bridge = fs.readFileSync(path.join(engineDir, "bridge.js"), "utf8")
  const ctx = vm.createContext({})
  vm.runInContext(`${source}\n${bridge}`, ctx)
  return ctx
}

function verifyMerged(merged) {
  const js = loadEvaluator()
  const qIds = new Set(merged.questions.map(q => q.id))
  const qUids = new Set(merged.questions.map(q => q.uid))
  const cIds = new Set(merged.flashcards.map(c => c.id))
  const cUids = new Set(merged.flashcards.map(c => c.uid))
  const nIds = new Set(merged.notes.map(n => n.id))
  const nUids = new Set(merged.notes.map(n => n.uid))
  const nodeIds = new Set(merged.knowledge_nodes.map(n => n.id))
  const nodeUids = new Set(merged.knowledge_nodes.map(n => n.uid))

  assert.equal(qIds.size, merged.questions.length, "Duplicate question id")
  assert.equal(qUids.size, merged.questions.length, "Duplicate question uid")
  assert.equal(cIds.size, merged.flashcards.length, "Duplicate flashcard id")
  assert.equal(cUids.size, merged.flashcards.length, "Duplicate flashcard uid")
  assert.equal(nIds.size, merged.notes.length, "Duplicate note id")
  assert.equal(nUids.size, merged.notes.length, "Duplicate note uid")
  assert.equal(nodeIds.size, merged.knowledge_nodes.length, "Duplicate node id")
  assert.equal(nodeUids.size, merged.knowledge_nodes.length, "Duplicate node uid")

  let mapped = 0
  let correctCount = 0
  let pendingCount = 0
  for (const q of merged.questions) {
    if (q.node_uid) {
      assert(nodeUids.has(q.node_uid), `Unresolved node_uid ${q.node_uid} on ${q.uid}`)
      assert(q.node_id != null && nodeIds.has(q.node_id), `Unresolved node_id on ${q.uid}`)
    }
    const row = js.questionRow(q, q.id, q.subject_id, q.node_id)
    assert(row, `questionRow failed for ${q.uid} (${q.q_type})`)
    mapped += 1
    const ans = q.answer_json
    const response = q.q_type === "fill"
      ? { blanks: ans.blanks.map(b => b.acceptable[0]) }
      : q.q_type === "judge"
        ? { value: ans.correct }
        : { selected: ans.correct }
    const graded = JSON.parse(js.evaluateAnswer(JSON.stringify(q), JSON.stringify(response)))
    const expected = ["essay", "calc"].includes(q.q_type) ? "pending_review" : "correct"
    assert.equal(graded.grading_status, expected, `Unexpected grading status on ${q.uid}: ${graded.grading_status}`)
    if (graded.grading_status === "pending_review") pendingCount += 1
    else correctCount += 1
  }

  return {
    subjects: merged.subjects.length,
    mapped,
    correct: correctCount,
    pending_review: pendingCount,
    questions: merged.questions.length,
    flashcards: merged.flashcards.length,
    notes: merged.notes.length,
    knowledge_nodes: merged.knowledge_nodes.length,
    knowledge_edges: merged.knowledge_edges.length,
  }
}

function main() {
  const { seedsDir, check, write } = parseArgs(process.argv.slice(2))
  assert(fs.existsSync(seedsDir), `Seeds directory does not exist: ${seedsDir}`)
  const seedFiles = fs.readdirSync(seedsDir).filter(f => f.endsWith(".zsb.json")).sort()
  assert(seedFiles.length > 0, `No .zsb.json files found in ${seedsDir}`)

  const base = JSON.parse(fs.readFileSync(studyPath, "utf8"))
  const merged = structuredClone(base)

  const subjectByCode = new Map(merged.subjects.map(s => [s.code, s.id]))
  const nodeByUid = new Map(merged.knowledge_nodes.map(n => [n.uid, n]))
  const qUidSet = new Set(merged.questions.map(q => q.uid))
  const cUidSet = new Set(merged.flashcards.map(c => c.uid))
  const nUidSet = new Set(merged.notes.map(n => n.uid))

  let nextNodeId = merged.knowledge_nodes.reduce((m, n) => Math.max(m, n.id), 0)
  let nextQuestionId = merged.questions.reduce((m, q) => Math.max(m, q.id), 0)
  let nextCardId = merged.flashcards.reduce((m, c) => Math.max(m, c.id), 0)
  let nextNoteId = merged.notes.reduce((m, n) => Math.max(m, n.id), 0)

  const seedDocs = seedFiles.map(file => ({
    file,
    doc: JSON.parse(fs.readFileSync(path.join(seedsDir, file), "utf8")),
  }))

  // Collect candidate node definitions from all seed files (first definition wins).
  const candidateNodes = new Map()
  for (const { doc } of seedDocs) {
    for (const nd of doc.knowledge_nodes || []) {
      if (nd?.uid && !candidateNodes.has(nd.uid)) {
        candidateNodes.set(nd.uid, nd)
      }
    }
  }

  // Only add missing nodes referenced by incoming questions/notes/cards (plus their ancestors).
  const neededNodeUids = new Set()
  for (const { doc } of seedDocs) {
    for (const q of doc.questions || []) {
      if (q.node_uid && !nodeByUid.has(q.node_uid)) neededNodeUids.add(q.node_uid)
    }
    for (const c of doc.flashcards || []) {
      if (c.node_uid && !nodeByUid.has(c.node_uid)) neededNodeUids.add(c.node_uid)
    }
    for (const n of doc.knowledge_notes || doc.notes || []) {
      if (n.node_uid && !nodeByUid.has(n.node_uid)) neededNodeUids.add(n.node_uid)
    }
  }

  const addedNodes = []
  function ensureNode(uid) {
    if (!uid || nodeByUid.has(uid)) return nodeByUid.get(uid) || null
    const raw = candidateNodes.get(uid)
    if (!raw) throw new Error(`Referenced missing knowledge node not found in seeds: ${uid}`)
    const parent = raw.parent_uid ? ensureNode(raw.parent_uid) : null
    const subjectId = raw.subject_id ?? subjectByCode.get(raw.subject_code)
    assert(subjectId, `Unknown subject_code ${raw.subject_code} on node ${uid}`)
    nextNodeId += 1
    const record = {
      id: nextNodeId,
      uid: raw.uid,
      subject_id: subjectId,
      subject_code: raw.subject_code,
      parent_id: parent ? parent.id : null,
      parent_uid: raw.parent_uid ?? null,
      title: raw.title,
      level: raw.level ?? (parent ? parent.level + 1 : 1),
      weight: raw.weight ?? 1,
      verification_status: raw.verification_status ?? "verified",
      summary_md: raw.summary_md ?? "",
      sort_order: raw.sort_order ?? nextNodeId,
    }
    merged.knowledge_nodes.push(record)
    nodeByUid.set(record.uid, record)
    addedNodes.push(record)
    return record
  }
  for (const uid of [...neededNodeUids].sort()) {
    ensureNode(uid)
  }

  const stats = {
    seedFiles: seedFiles.length,
    addedNodes: addedNodes.length,
    addedQuestions: 0,
    addedFlashcards: 0,
    addedNotes: 0,
    skippedQuestions: 0,
    skippedFlashcards: 0,
    skippedNotes: 0,
    normalized: { judge: 0, fill: 0, calc: 0, essay: 0 },
    unverifiedPreserved: 0,
  }

  const generatedFrom = Array.isArray(merged.generated_from) ? [...merged.generated_from] : []

  for (const { file, doc } of seedDocs) {
    if (!generatedFrom.includes(file)) generatedFrom.push(file)

    for (const q of doc.questions || []) {
      if (qUidSet.has(q.uid)) {
        stats.skippedQuestions += 1
        continue
      }
      const subjectId = q.subject_id ?? subjectByCode.get(q.subject_code)
      assert(subjectId, `Unknown subject_code ${q.subject_code} on question ${q.uid}`)
      const node = q.node_uid ? nodeByUid.get(q.node_uid) : null
      if (q.node_uid) assert(node, `Missing node ${q.node_uid} on question ${q.uid}`)

      const { answer, normalizedKind } = normalizeAnswer(q)
      if (normalizedKind) stats.normalized[normalizedKind] += 1

      nextQuestionId += 1
      const tags = Array.isArray(q.tags_json) ? q.tags_json : Array.isArray(q.tags) ? q.tags : []
      const scoringPoints = Array.isArray(q.scoring_points_json) ? q.scoring_points_json : []
      const record = {
        source_origin: q.source_origin ?? "seed_pack",
        needs_review: Boolean(q.needs_review),
        id: nextQuestionId,
        uid: q.uid,
        subject_id: subjectId,
        subject_code: q.subject_code,
        node_id: node ? node.id : null,
        node_uid: q.node_uid ?? null,
        q_type: q.q_type,
        stem_md: q.stem_md,
        options_json: q.options_json && typeof q.options_json === "object" ? q.options_json : {},
        answer_json: answer,
        analysis_md: q.analysis_md ?? "",
        scoring_points_json: scoringPoints,
        difficulty: q.difficulty ?? 2,
        source_type: q.source_type ?? (q.verification_status === "unverified" ? "past_paper" : "seed"),
        source_year: q.source_year ?? null,
        tags_json: tags,
        version: q.version ?? 1,
      }
      if (q.verification_status !== undefined) {
        record.verification_status = q.verification_status
        if (q.verification_status === "unverified") stats.unverifiedPreserved += 1
      }
      if (q.source_ref !== undefined) record.source_ref = q.source_ref
      if (q.source_label !== undefined) record.source_label = q.source_label
      if (q.license !== undefined) record.license = q.license

      merged.questions.push(record)
      qUidSet.add(record.uid)
      stats.addedQuestions += 1
    }

    for (const c of doc.flashcards || []) {
      if (cUidSet.has(c.uid)) {
        stats.skippedFlashcards += 1
        continue
      }
      const subjectId = c.subject_id ?? subjectByCode.get(c.subject_code)
      assert(subjectId, `Unknown subject_code ${c.subject_code} on flashcard ${c.uid}`)
      const node = c.node_uid ? nodeByUid.get(c.node_uid) : null
      nextCardId += 1
      const tags = Array.isArray(c.tags_json) ? c.tags_json : Array.isArray(c.tags) ? c.tags : []
      const record = {
        source_origin: c.source_origin ?? "seed_pack",
        needs_review: Boolean(c.needs_review),
        id: nextCardId,
        uid: c.uid,
        subject_id: subjectId,
        node_id: node ? node.id : null,
        source_question_id: c.source_question_id ?? null,
        card_type: c.card_type ?? "qa",
        front_md: c.front_md,
        back_md: c.back_md,
        mnemonic_hint: c.mnemonic_hint ?? "",
        tags_json: tags,
      }
      if (c.source_ref !== undefined) record.source_ref = c.source_ref
      if (c.license !== undefined) record.license = c.license

      merged.flashcards.push(record)
      cUidSet.add(record.uid)
      stats.addedFlashcards += 1
    }

    for (const n of doc.knowledge_notes || doc.notes || []) {
      if (nUidSet.has(n.uid)) {
        stats.skippedNotes += 1
        continue
      }
      const subjectId = n.subject_id ?? subjectByCode.get(n.subject_code)
      assert(subjectId, `Unknown subject_code ${n.subject_code} on note ${n.uid}`)
      const node = n.node_uid ? nodeByUid.get(n.node_uid) : null
      nextNoteId += 1
      const record = {
        source_origin: n.source_origin ?? "seed_pack",
        needs_review: Boolean(n.needs_review),
        id: nextNoteId,
        uid: n.uid,
        subject_id: subjectId,
        node_id: node ? node.id : null,
        title: n.title,
        raw_text_md: n.raw_text_md,
        annotations_json: Array.isArray(n.annotations_json) ? n.annotations_json : [],
        mnemonic_text: n.mnemonic_text ?? "",
        confusable_pairs_json: Array.isArray(n.confusable_pairs_json) ? n.confusable_pairs_json : [],
      }
      if (n.source_ref !== undefined) record.source_ref = n.source_ref
      if (n.license !== undefined) record.license = n.license

      merged.notes.push(record)
      nUidSet.add(record.uid)
      stats.addedNotes += 1
    }
  }

  merged.generated_from = generatedFrom
  merged.manifest = {
    ...(merged.manifest || {}),
    subjects: merged.subjects.length,
    knowledge_nodes: merged.knowledge_nodes.length,
    knowledge_edges: merged.knowledge_edges.length,
    questions: merged.questions.length,
    flashcards: merged.flashcards.length,
    notes: merged.notes.length,
    major_mappings: (merged.major_mappings || []).length,
    schools: (merged.schools || []).length,
    score_lines: (merged.score_lines || []).length,
  }

  const verified = verifyMerged(merged)
  const totalAdded = stats.addedNodes + stats.addedQuestions + stats.addedFlashcards + stats.addedNotes

  if (write) {
    fs.writeFileSync(studyPath, `${JSON.stringify(merged)}\n`, "utf8")
  }

  const summary = {
    mode: write ? "write" : "check",
    seedsDir,
    seedFiles: stats.seedFiles,
    added: {
      nodes: stats.addedNodes,
      questions: stats.addedQuestions,
      flashcards: stats.addedFlashcards,
      notes: stats.addedNotes,
    },
    skipped: {
      questions: stats.skippedQuestions,
      flashcards: stats.skippedFlashcards,
      notes: stats.skippedNotes,
    },
    normalized: stats.normalized,
    unverifiedPreserved: stats.unverifiedPreserved,
    verified,
  }
  console.log(JSON.stringify(summary, null, 2))

  if (check && totalAdded > 0) {
    console.error(`Check failed: ${totalAdded} pending items not merged into Engine/Study.json`)
    process.exit(1)
  }
}

main()
