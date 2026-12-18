import { useMemo, useState } from "react";
import { Link } from "react-router-dom";
import { loadOfflineDb } from "@/lib/offlineEngine/storage";

const kinds = ["全部", "答题", "背卡", "模考"];
export function HistoryPage() {
  const [filter, setFilter] = useState("全部");
  const [limit, setLimit] = useState(30);
  const rows = useMemo(() => {
    const db = loadOfflineDb();
    const questions = new Map(db.questions.map(q => [q.id, q]));
    const cards = new Map(db.flashcards.map(c => [c.id, c.front_md]));
    const answers = db.attempt_logs.map(a => {
      const question = questions.get(a.question_id);
      return {
        id: "a" + a.id, kind: "答题", time: a.created_at,
        title: question?.stem_md ?? "已移除的题目",
        detail: a.score_obtained == null ? "待评分" : a.score_obtained + " / " + a.max_score + " 分",
        to: question ? "/practice?subject=" + question.subject_id + "&question_ids=" + question.id : "/practice",
      };
    });
    const reviews = db.fsrs_review_logs.map(r => ({
      id: "r" + r.id, kind: "背卡", time: r.reviewed_at,
      title: cards.get(r.card_id) ?? "复习记录",
      detail: ["", "重来", "困难", "良好", "简单"][r.rating] || "已复习", to: "/flashcards",
    }));
    const exams = db.exam_sessions.map(e => ({
      id: "e" + e.id, kind: "模考", time: e.submitted_at || e.created_at, title: e.paper_title,
      detail: e.status === "in_progress" ? "进行中" : e.auto_graded_score + " 分 · 自动评分",
      to: "/mock-exam?session=" + e.id + "&view=" + (e.status === "in_progress" ? "exam" : "report"),
    }));
    return [...answers, ...reviews, ...exams].sort((a,b) => Date.parse(b.time) - Date.parse(a.time));
  }, []);
  const filtered = filter === "全部" ? rows : rows.filter(r => r.kind === filter);
  return <section className="space-y-4 pt-2 pb-5">
    <h1 className="text-2xl font-bold">学习记录</h1>
    <div className="flex gap-2">{kinds.map(k => <button key={k}
      className="flex-1 rounded-full py-3 text-sm aria-pressed:bg-[var(--zsb-ink)] aria-pressed:text-[var(--zsb-canvas)]"
      aria-pressed={filter === k} onClick={() => { setFilter(k); setLimit(30); }}>{k}</button>)}</div>
    {!filtered.length && <div className="py-16 text-center space-y-5"><p>这里还没有{filter === "全部" ? "学习" : filter}记录</p>
      <Link className="underline" to={filter === "背卡" ? "/flashcards" : filter === "模考" ? "/mock-exam" : "/practice"}>开始学习</Link>
    </div>}
    {filtered.slice(0, limit).map(r => <Link key={r.id} to={r.to} className="block zsb-facet-panel p-4 space-y-2">
      <div className="flex justify-between text-xs opacity-75"><span>{r.kind} · {new Date(r.time).toLocaleString("zh-CN")}</span><span>{r.detail}</span></div>
      <p className="line-clamp-2 text-sm">{r.title}</p>
    </Link>)}
    {filtered.length > limit && <button className="w-full p-4" onClick={() => setLimit(n => n + 30)}>显示更多</button>}
  </section>;
}
