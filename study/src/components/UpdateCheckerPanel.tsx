import { APP_TAG } from "@/lib/appVersion";
import { Link } from "react-router-dom";

export function UpdateCheckerPanel() {
  return (
    <section className="zsb-facet-panel p-5 space-y-3" id="app-update-panel">
      <h2 className="font-bold">SL · 学习空间</h2>
      <p className="text-sm">内置 ZSB {APP_TAG} 离线引擎。题库和学习进度保存在这台设备上，随 SL 一起更新学习引擎。</p>
      <Link to="/history" className="inline-block underline py-2">查看学习记录</Link>
    </section>
  );
}
