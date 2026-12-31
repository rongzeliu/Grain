// The second half of `npm run build`: writes the rendered page and its CSS into dist/index.html, so it shows
// before any script has loaded. The script then takes over (main.tsx).
import { readFileSync, rmSync, writeFileSync } from "node:fs";
import { fileURLToPath, pathToFileURL } from "node:url";
import { build } from "vite";

const at = (path) => fileURLToPath(new URL(path, import.meta.url));
const temp = at("./node_modules/.prerender");

await build({ logLevel: "warn", build: { ssr: "src/prerender.tsx", outDir: temp, emptyOutDir: true, copyPublicDir: false } });
const { render } = await import(pathToFileURL(`${temp}/prerender.js`).href);
const body = render();
rmSync(temp, { recursive: true });

const replaceOnce = (text, pattern, make) => {
  if (!pattern.test(text)) throw new Error(`prerender: ${pattern} isn't in dist/index.html`);
  return text.replace(pattern, make); // A function, so "$" in the page stays as it is.
};
let html = readFileSync(at("./dist/index.html"), "utf8");
html = replaceOnce(html, /<link rel="stylesheet"[^>]*href="\/(assets\/[^"]+\.css)"[^>]*>/, (_, css) => `<style>${readFileSync(at(`./dist/${css}`), "utf8")}</style>`);
html = replaceOnce(html, /<div id="root"><\/div>/, () => `<div id="root">${body}</div>`);
writeFileSync(at("./dist/index.html"), html);
console.log(`prerendered dist/index.html (${Math.round(html.length / 1024)} kB)`);
