function evaluateAnswer(question, response) {
  return JSON.stringify(gradeQuestion({scoring_points_json:[], ...JSON.parse(question)},JSON.parse(response)))
}

function review(state, rating, ms) {
  const now = new Date(ms)
  return JSON.stringify(scheduleFsrs5(state ? JSON.parse(state) : newFsrsState(now), rating, now))
}
