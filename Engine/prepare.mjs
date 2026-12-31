import { stripTypeScriptTypes } from "node:module"
import fs from "node:fs"
import assert from "node:assert/strict"
import vm from "node:vm"

const seed = JSON.parse(fs.readFileSync("Study.json","utf8"))
const source = ["grading","fsrs5"].map(file => {
  const ts = fs.readFileSync(file + ".ts", "utf8")
  return stripTypeScriptTypes(ts).replace(/^export /gm,"")
}).join("\n")
const bridge = fs.readFileSync("bridge.js","utf8")
const script = source + "\n" + bridge
const js = vm.createContext({})
vm.runInContext(script,js)
assert.equal(new Set(seed.questions.map(q=>q.id)).size, seed.questions.length)
assert.equal(seed.questions.length, 992)
assert.equal(seed.flashcards.length, 300)
assert.equal(seed.notes.length, 136)
assert.equal(seed.knowledge_nodes.length, 88)
assert.equal(seed.knowledge_edges.length, 153)
let correctCount = 0
let pendingCount = 0
for (const q of seed.questions) {
  const ans = q.answer_json
  const response = q.q_type === "fill" ? {blanks:ans.blanks.map(b=>b.acceptable[0])} :
    q.q_type === "judge" ? {value:ans.correct} : {selected:ans.correct}
  const result = JSON.parse(js.evaluateAnswer(JSON.stringify(q),JSON.stringify(response)))
  const expected = ["essay","calc"].includes(q.q_type) ? "pending_review" : "correct"
  assert.equal(result.grading_status, expected, "Question "+q.id)
  if (result.grading_status === "pending_review") pendingCount += 1
  else correctCount += 1
}
assert.equal(correctCount, 872)
assert.equal(pendingCount, 120)
const single = seed.questions.find(q=>q.q_type==="single")
assert.equal(JSON.parse(js.evaluateAnswer(JSON.stringify(single),'{"selected":"?"}')).grading_status,"wrong")
for (const rating of [1,2,3,4]) {
  const state = JSON.parse(js.review("",rating,1000000))
  assert.equal(state.reps,1)
  assert(Date.parse(state.due_at)>1000000)
  assert.equal(JSON.parse(js.review(JSON.stringify(state),rating,6000000)).reps,2)
}
fs.mkdirSync("../build",{recursive:true})
fs.writeFileSync("../build/Grading.js",script)
console.log(`Verified all ${seed.questions.length} answers (${correctCount} correct, ${pendingCount} pending_review) and four FSRS review ratings`)
const subjects = Object.fromEntries(seed.subjects.map(s=>[s.code,s.id]))
const nodes = Object.fromEntries(seed.knowledge_nodes.map(n=>[n.uid,n.id]))
const bundle = {schema_version:"1.0",meta:{title:"test"},questions:seed.questions,
  flashcards:seed.flashcards.map(c=>({...c,subject_code:seed.subjects.find(s=>s.id===c.subject_id).code})),
  knowledge_notes:seed.notes.map(n=>({...n,subject_code:seed.subjects.find(s=>s.id===n.subject_id).code}))}
const restored = JSON.parse(js.zsbPackage(JSON.stringify(bundle),subjects,nodes))
assert.deepEqual([restored.questions.length,restored.cards.length,restored.notes.length],[992,300,136])
assert.equal(js.zsbPackage("{}",subjects,nodes),null)
const output = {...seed, questions:seed.questions.map(q=>js.questionRow(q,q.id,q.subject_id,q.node_id))}
assert.equal(output.questions.length, 992)
assert(output.questions.every(Boolean))
fs.writeFileSync("../build/Study.json",JSON.stringify(output))
console.log("Verified ZSB 1.0 content mapping (992 questions, 300 cards, 136 notes, 88 nodes, 153 edges)")
