import { flushOfflineStorage } from "@/lib/offlineEngine/idbBridge";

declare global {
  interface Window {
    webkit?: { messageHandlers: { sl?: { postMessage(message: object): void } } };
    slFlush?: () => Promise<void>;
  }
}

export function postToSL(message: object) {
  window.webkit?.messageHandlers.sl?.postMessage(message);
}

export function connectStudy() {
  if (!window.webkit?.messageHandlers.sl) return;
  window.slFlush = flushOfflineStorage;
  document.addEventListener("click", (event) => {
    const link = event.target instanceof Element ? event.target.closest("a[download]") : null;
    if (!(link instanceof HTMLAnchorElement) || !/^(blob:|data:)/.test(link.href)) return;
    event.preventDefault();
    void fetch(link.href).then((r) => r.blob()).then((blob) => {
      const reader = new FileReader();
      reader.onload = () => postToSL({ file: link.download, data: reader.result });
      reader.readAsDataURL(blob);
    }).catch(() => window.alert("没有生成导出文件，请重试。"));
  }, true);
}
