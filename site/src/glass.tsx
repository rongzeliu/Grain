import { useEffect, useId, useState, type ReactNode } from "react";

/** Only Chromium can bend a backdrop through an SVG filter. Elsewhere the glass is a light blur with the same lit rim. */
const CAN_REFRACT = !import.meta.env.SSR && "userAgentData" in navigator;
const SIZE = 44;

/** Which way, and how far, each point of a round lens bends what's behind it: nothing in the middle, most at the rim. */
function lensMap() {
  const px = SIZE * 2;
  const canvas = document.createElement("canvas");
  canvas.width = canvas.height = px;
  const ctx = canvas.getContext("2d");
  if (!ctx) return null;
  const map = ctx.createImageData(px, px);
  for (let y = 0; y < px; y++) {
    for (let x = 0; x < px; x++) {
      const nx = ((x + 0.5) / px) * 2 - 1;
      const ny = ((y + 0.5) / px) * 2 - 1;
      const r = Math.min(1, Math.hypot(nx, ny));
      const bend = Math.max(0, (r - 0.4) / 0.6) ** 2;
      map.data.set([(0.5 - (nx / (r || 1)) * bend * 0.5) * 255, (0.5 - (ny / (r || 1)) * bend * 0.5) * 255, 0, 255], (y * px + x) * 4);
    }
  }
  ctx.putImageData(map, 0, 0);
  return canvas.toDataURL();
}

/** A round button of clear glass, for controls that float over a picture. */
export function GlassButton({ label, onClick, children }: { label: string; onClick: () => void; children: ReactNode }) {
  const id = `lens${useId().replace(/\W/g, "")}`;
  // After the first render, which has to match the prerendered page.
  const [map, setMap] = useState<string | null>(null);
  useEffect(() => setMap(CAN_REFRACT ? lensMap() : null), []);
  return (
    <button
      type="button"
      aria-label={label}
      onClick={onClick}
      className="glass press grid size-11 place-content-center rounded-full text-white outline-white!"
      style={map ? { backdropFilter: `blur(0.6px) url(#${id}) saturate(1.5)` } : undefined}
    >
      {map && (
        <svg aria-hidden width="0" height="0" className="absolute">
          <filter id={id} x="0" y="0" width={SIZE} height={SIZE} filterUnits="userSpaceOnUse" primitiveUnits="userSpaceOnUse" colorInterpolationFilters="sRGB">
            <feImage href={map} x="0" y="0" width={SIZE} height={SIZE} preserveAspectRatio="none" result="lens" />
            <feDisplacementMap in="SourceGraphic" in2="lens" scale="8" xChannelSelector="R" yChannelSelector="G" />
          </filter>
        </svg>
      )}
      {children}
    </button>
  );
}
