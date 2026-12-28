import { existsSync, readdirSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { defineConfig, type Plugin } from "vite";
import react from "@vitejs/plugin-react";
import tailwindcss from "@tailwindcss/vite";

/** `virtual:recordings`: the clips that exist in public/demo, so the page never requests one that doesn't. */
function recordings(): Plugin {
  const dir = fileURLToPath(new URL("./public/demo", import.meta.url));
  const id = "\0virtual:recordings";
  return {
    name: "grain-recordings",
    resolveId: (source) => (source === "virtual:recordings" ? id : undefined),
    load(loaded) {
      if (loaded !== id) return;
      const files = existsSync(dir) ? readdirSync(dir).filter((f) => /\.(mp4|webm)$/.test(f)) : [];
      return `export default ${JSON.stringify(files.map((f) => `/demo/${f}`))}`;
    },
    // Dropping a clip in while the dev server runs shows it straight away.
    configureServer(server) {
      const refresh = (path: string) => {
        if (!path.startsWith(dir)) return;
        const mod = server.moduleGraph.getModuleById(id);
        if (mod) server.moduleGraph.invalidateModule(mod);
        server.ws.send({ type: "full-reload" });
      };
      server.watcher.on("add", refresh).on("unlink", refresh);
    },
  };
}

export default defineConfig({
  plugins: [react(), tailwindcss(), recordings()],
});
