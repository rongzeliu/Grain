import { StrictMode } from "react";
import { createRoot, hydrateRoot } from "react-dom/client";
import "./index.css";
import App from "./App";

const root = document.getElementById("root")!;
const page = (
  <StrictMode>
    <App />
  </StrictMode>
);
// A build arrives with the page already in it (prerender.mjs); the dev server starts empty.
if (root.hasChildNodes()) hydrateRoot(root, page);
else createRoot(root).render(page);
