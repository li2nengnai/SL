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
assert.equal(seed.questions.length,350)
for (const q of seed.questions) {
  const ans = q.answer_json
  const response = q.q_type === "fill" ? {blanks:ans.blanks.map(b=>b.acceptable[0])} :
    q.q_type === "judge" ? {value:ans.correct} : {selected:ans.correct}
  const result = JSON.parse(js.evaluateAnswer(JSON.stringify(q),JSON.stringify(response)))
  assert.equal(result.grading_status, ["essay","calc"].includes(q.q_type) ? "pending_review" : "correct", "Question "+q.id)
}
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
console.log("Verified all 350 answers and four FSRS review ratings")
const output = {
  ...seed, questions:seed.questions.map(q=>{
    const ans = q.answer_json
    const solution = q.q_type === "judge" ? (ans.correct ? "正确":"错误") :
      q.q_type === "multiple" ? ans.correct.join("、") :
      q.q_type === "fill" ? ans.blanks.map(b=>b.acceptable.join(" / ")).join("；") :
      ans.correct || ans.reference_md
    return {
      id:q.id, subject:q.subject_id, node:q.node_id, type:q.q_type, text:q.stem_md,
      options:q.options_json || {}, solution, why:q.analysis_md, blanks:ans.blanks?.length || 1,
      rubric:ans.scoring_points || [], tags:q.tags_json,
      rule:JSON.stringify({q_type:q.q_type,answer_json:ans,scoring_points_json:q.scoring_points_json || []})
    }
  })
}
fs.writeFileSync("../build/Study.json",JSON.stringify(output))

