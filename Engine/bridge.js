function evaluateAnswer(question, response) {
  return JSON.stringify(gradeQuestion({scoring_points_json:[], ...JSON.parse(question)},JSON.parse(response)))
}

function review(state, rating, ms) {
  const now = new Date(ms)
  return JSON.stringify(scheduleFsrs5(state ? JSON.parse(state) : newFsrsState(now), rating, now))
}

function questionRow(q, id, subject, node) {
  const ans = q.answer_json
  const type = q.q_type
  const options = q.options_json || {}
  if (!q.uid || !q.stem_md || !subject || !ans || q.needs_review) return null
  let solution
  const option = k => typeof k === "string" && typeof options[k] === "string"
  switch (type) {
    case "judge":
      if (typeof ans.correct !== "boolean") return null
      solution = ans.correct ? "正确" : "错误"
      break
    case "single":
      if (!option(ans.correct)) return null
      solution = ans.correct
      break
    case "multiple":
      if (!Array.isArray(ans.correct) || !ans.correct.length || !ans.correct.every(option)) return null
      solution = ans.correct.join("、")
      break
    case "fill":
      if (!Array.isArray(ans.blanks) || !ans.blanks.length ||
        !ans.blanks.every(b => Array.isArray(b?.acceptable) && b.acceptable.length && b.acceptable.every(x=>typeof x==="string"))) return null
      solution = ans.blanks.map(b => b.acceptable.join(" / ")).join("；")
      break
    case "essay":
    case "calc":
      if (!ans.reference_md) return null
      solution = ans.reference_md
      break
    default: return null
  }
  const points = q.scoring_points_json?.length ? q.scoring_points_json : ans.scoring_points || []
  if (!Array.isArray(points) || points.some(p=>!Number.isFinite(p.score) || p.score<0 || p.score>500)) return null
  return {
    id,uid:q.uid,subject,node:node ?? -1,type,text:q.stem_md,
    options,solution,why:q.analysis_md || "",blanks:ans.blanks?.length || 1,
    rubric:points.map(p=>({keyword:p.keyword||"",description:p.description||"",score:p.score})),
    tags:q.tags_json || q.tags || [],
    rule:JSON.stringify({q_type:type,answer_json:ans,scoring_points_json:points})
  }
}

function zsbPackage(raw, subjects, nodes) {
  const b = JSON.parse(raw)
  if (b.schema_version !== "1.0" || !b.meta?.title || !Array.isArray(b.questions) ||
      !Array.isArray(b.flashcards) || !Array.isArray(b.knowledge_notes)) return null
  const questions = b.questions.map((q,i) => questionRow(q, -1-i, subjects[q.subject_code], nodes[q.node_uid])).filter(Boolean)
  const cards = b.flashcards.filter(c => c.uid && !c.needs_review && c.front_md && c.back_md && subjects[c.subject_code])
    .map((c,i) => ({id:-1-i,uid:c.uid,subject_id:subjects[c.subject_code],front_md:c.front_md,back_md:c.back_md,mnemonic_hint:c.mnemonic_hint||""}))
  const notes = b.knowledge_notes.filter(n => n.uid && !n.needs_review && n.title && n.raw_text_md && subjects[n.subject_code])
    .map((n,i) => ({id:-1-i,uid:n.uid,subject_id:subjects[n.subject_code],title:n.title,raw_text_md:n.raw_text_md,node_id:nodes[n.node_uid]}))
  return JSON.stringify({questions,cards,notes,count:b.questions.length + b.flashcards.length + b.knowledge_notes.length})
}
