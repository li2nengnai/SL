import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { HashRouter } from "react-router-dom";
import { MotionConfig } from "framer-motion";
import App from "./App";
import { connectStudy } from "./sl";
import { hydrateOfflineStorage } from "./lib/offlineEngine/idbBridge";
import { initBakedPaperTextures } from "./lib/paperTexture";
import "./index.css";

initBakedPaperTextures();

const queryClient = new QueryClient({
  defaultOptions: {
    queries: {
      retry: 1,
      refetchOnWindowFocus: false,
    },
  },
});

async function mountApp(): Promise<void> {
  await hydrateOfflineStorage();
  createRoot(document.getElementById("root")!).render(
    <StrictMode>
      <QueryClientProvider client={queryClient}>
        <HashRouter>
          <MotionConfig reducedMotion="user">
            <App />
          </MotionConfig>
        </HashRouter>
      </QueryClientProvider>
    </StrictMode>
  );
  return new Promise((resolve) => {
    requestAnimationFrame(() => resolve());
  });
}

connectStudy();
void mountApp();
