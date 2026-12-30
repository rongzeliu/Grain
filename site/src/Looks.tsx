import { motion } from "motion/react";
import { useRef, useState } from "react";
import type { Look, Looks as LooksContent } from "./config";
import { GlassButton } from "./glass";

const SIZES = "(min-width: 1152px) 643px, calc(100vw - 48px)";
const FADE = { duration: 0.5, ease: [0.4, 0, 0.2, 1] } as const;

/** The desk in a few looks, one at a time. The camera never moves, so each look fades in over the last in place. */
export function Looks({ looks, className }: { looks: LooksContent; className: string }) {
  const { items } = looks;
  const next = useRef(1);
  // Newest on top. A press mid-fade just adds another layer, so nothing ever jumps or has to be waited for.
  const [layers, setLayers] = useState([{ key: 0, index: 0 }]);
  const index = layers.at(-1)?.index ?? 0;
  const look = items[index];
  const step = (by: number) =>
    setLayers((all) => [...all, { key: next.current++, index: ((all.at(-1)?.index ?? 0) + by + items.length) % items.length }]);
  return (
    <figure className={className} role="group" aria-roledescription="carousel" aria-label={looks.title}>
      <div className="relative aspect-1100/728 w-full overflow-hidden rounded-xl bg-fold shadow-window">
        {/* Fetched as the section comes near, so a look is ready before it's asked for. */}
        {items.map((item) => (
          <Picture key={item.src} look={item} hidden decoding="async" />
        ))}
        {layers.map(({ key, index: i }, at) => (
          <motion.div
            key={key}
            className="absolute inset-0"
            initial={key === 0 ? false : { opacity: 0 }}
            animate={{ opacity: 1 }}
            transition={FADE}
            // Covered completely: the layers under this one are done.
            onAnimationComplete={() => setLayers((all) => all.slice(Math.max(0, all.findIndex((l) => l.key === key))))}
          >
            <Picture look={items[i]!} hidden={at < layers.length - 1} decoding={key === 0 ? "async" : "sync"} />
          </motion.div>
        ))}
        {items.length > 1 && (
          <div className="absolute right-3 bottom-3 flex gap-2 sm:right-4 sm:bottom-4">
            <GlassButton label="Previous look" onClick={() => step(-1)}>
              <Chevron d="m12 4.5-5.5 5.5 5.5 5.5" />
            </GlassButton>
            <GlassButton label="Next look" onClick={() => step(1)}>
              <Chevron d="m8 4.5 5.5 5.5L8 15.5" />
            </GlassButton>
          </div>
        )}
      </div>
      <figcaption className="max-w-[34rem]">
        <h2 className="text-2xl wrap-anywhere">{looks.title}</h2>
        <p className="mt-2 text-ink-soft">{looks.caption}</p>
        <p aria-live="polite" className="mt-3 text-sm text-ink-muted">{look?.name}</p>
      </figcaption>
    </figure>
  );
}

/** Full-size pictures take a while to decode. While the page scrolls in, that mustn't hold it up (async); a look that was just
 *  asked for was fetched already, and mustn't flash in empty (sync). */
function Picture({ look, hidden = false, decoding }: { look: Look; hidden?: boolean; decoding: "async" | "sync" }) {
  return (
    <img
      src={look.src}
      srcSet={look.srcSet}
      sizes={SIZES}
      alt={hidden ? "" : look.alt}
      aria-hidden={hidden || undefined}
      loading="lazy"
      decoding={decoding}
      draggable={false}
      className="absolute inset-0 size-full object-cover"
    />
  );
}

function Chevron({ d }: { d: string }) {
  return (
    <svg aria-hidden viewBox="0 0 20 20" className="size-5" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
      <path d={d} />
    </svg>
  );
}
