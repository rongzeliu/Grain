// Run by prerender.mjs after a build. Must render the same tree as main.tsx.
import { StrictMode } from "react";
import { renderToString } from "react-dom/server";
import App from "./App";

export const render = () =>
  renderToString(
    <StrictMode>
      <App />
    </StrictMode>,
  );
