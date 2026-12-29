import { AnimatePresence, MotionConfig, motion } from "motion/react";
import { useEffect, useRef, useState, useSyncExternalStore, type CSSProperties, type ReactNode } from "react";
import recordings from "virtual:recordings";
import { DOWNLOAD_URL, type Clip, type Still } from "./config";
import { content } from "./content";
import { SETTLE } from "./physics";
import { StressSwitch } from "./stress";

const QUARANTINE_COMMAND = "xattr -cr /Applications/Grain.app";

/** One column for the whole page, so every section starts on the same line. */
const PAGE = "mx-auto w-full max-w-[1152px] px-6";
const REDUCED_MOTION = "(prefers-reduced-motion: reduce)";
const LINK = "underline decoration-ink/30 underline-offset-4 transition-colors hover:text-ink hover:decoration-ink";

export default function App() {
  return (
    <MotionConfig reducedMotion="user" transition={SETTLE}>
      <Header />
      <main>
        <Hero />
        <Rhythm />
        <Install />
        <Privacy />
        <Credits />
      </main>
      <Footer />
      {import.meta.env.DEV && <StressSwitch />}
    </MotionConfig>
  );
}

function Header() {
  const scrolled = useScrolledPast(8);
  return (
    <header
      className={`sticky top-0 z-40 border-b transition-[background-color,border-color,backdrop-filter] duration-200 ${
        scrolled ? "border-line bg-parchment/90 backdrop-blur-md" : "border-transparent"
      }`}
    >
      <div className={`${PAGE} flex items-center justify-between gap-4 py-2`}>
        <a href="#" className="flex items-center gap-2 py-2">
          <img src="/icon.png" alt="" width={36} height={36} className="-ml-1 size-9 shrink-0" />
          <span className="text-lg font-medium">Grain</span>
        </a>
        <nav className="flex items-center gap-4 text-sm text-ink-soft sm:gap-6">
          <a href="#features" className="py-3 transition-colors hover:text-ink max-[374px]:hidden">Features</a>
          <a href="#install" className="py-3 transition-colors hover:text-ink">Install</a>
          <a href={DOWNLOAD_URL} download className="press py-3 font-medium text-forest hover:text-forest-deep">Download</a>
        </nav>
      </div>
    </header>
  );
}

function Hero() {
  const { hero, version, size, requirements } = content;
  return (
    <section className={`${PAGE} pt-10 pb-20 sm:pt-14 lg:pb-28`}>
      <div className="grid gap-8 lg:grid-cols-[minmax(0,1fr)_minmax(0,24rem)] lg:items-end lg:gap-16">
        <h1 className="max-w-[13em] text-[2.5rem] leading-[1.08] tracking-[-0.01em] sm:text-6xl sm:leading-[1.05]">
          A glass jar for the goals you actually keep
        </h1>
        <div className="flex flex-col items-start gap-3 text-sm text-ink-soft">
          <a
            href={DOWNLOAD_URL}
            download
            className="press inline-flex items-center gap-3 rounded-[10px] bg-forest px-5 py-3 text-base font-medium text-parchment hover:bg-forest-deep"
          >
            <DownloadIcon />
            Download {version} for macOS
          </a>
          <p>
            {requirements}, {size} zip.{" "}
            <a href="#install" className={`${LINK} whitespace-nowrap`}>How to install</a>
          </p>
        </div>
      </div>
      <figure className="mt-10 sm:mt-12">
        <Frame clip={hero} eager sizes="(min-width: 1152px) 1104px, calc(100vw - 48px)" />
        <figcaption className="mt-4 text-sm text-ink-soft">{hero.caption}</figcaption>
      </figure>
    </section>
  );
}

/** The week and the month, side by side at the same height: each column is as wide as its picture's shape. */
function Rhythm() {
  const { clips, looks } = content;
  const [open, setOpen] = useState<Clip | null>(null);
  // Closing puts focus back on the card it came from (a new button by then, since the slot replaced the old one).
  const cards = useRef(new Map<Clip, HTMLButtonElement>());
  const lastOpen = useRef<Clip | null>(null);
  useEffect(() => {
    if (!open && lastOpen.current) cards.current.get(lastOpen.current)?.focus({ preventScroll: true });
    lastOpen.current = open;
  }, [open]);
  const reducedMotion = useMedia(REDUCED_MOTION);
  const columns = clips.map(({ still }) => `minmax(0, ${(still.width / still.height).toFixed(4)}fr)`).join(" ");
  return (
    <section id="features" className={`${PAGE} pb-20 lg:pb-28`}>
      {clips.length > 0 && (
        <div className="grid grid-cols-[minmax(0,1fr)] gap-x-8 gap-y-16 lg:grid-cols-(--columns)" style={{ "--columns": columns } as CSSProperties}>
          {[...clips, ...(looks ? [looks] : [])].map((clip) => {
            const tall = clip.still.height > clip.still.width;
            const layout =
              clip === looks
                ? // Its own row on the same columns: words under the first picture, video under the second.
                  "grid grid-cols-[minmax(0,1fr)] content-start gap-6 lg:col-span-full lg:mt-4 lg:grid-cols-subgrid lg:items-center lg:*:first:order-last"
                : tall
                  ? "grid grid-cols-[minmax(0,1fr)] gap-6 sm:max-lg:grid-cols-[minmax(0,300px)_minmax(0,1fr)] sm:max-lg:items-center sm:max-lg:gap-8 lg:content-start"
                  : "grid grid-cols-[minmax(0,1fr)] content-start gap-6";
            const frame = <Frame clip={clip} sizes={tall ? "360px" : "(min-width: 1152px) 716px, calc(100vw - 48px)"} />;
            return (
              <figure key={clip.video} className={layout}>
                <div className={tall ? "w-full max-w-[360px]" : undefined}>
                  {open === clip ? (
                    // While open, the frame lives in the lightbox; an empty slot keeps the page still.
                    <div className={`rounded-xl bg-fold ${ASPECT}`} style={shape(clip)} />
                  ) : (
                    <button
                      type="button"
                      aria-label={`View larger: ${clip.title}`}
                      ref={(card) => {
                        if (card) cards.current.set(clip, card);
                        else cards.current.delete(clip);
                      }}
                      onClick={() => setOpen(clip)}
                      className="block w-full cursor-zoom-in rounded-xl"
                    >
                      {/* The press lives on this frame (not its button), so the expand measures the card at rest. */}
                      <motion.div layoutId={reducedMotion ? undefined : clip.video} whileTap={{ scale: 0.97, transition: { type: "spring", bounce: 0, duration: 0.12 } }}>
                        {frame}
                      </motion.div>
                    </button>
                  )}
                </div>
                <figcaption className="max-w-[34rem]">
                  <h2 className="text-2xl leading-snug wrap-anywhere">{clip.title}</h2>
                  <p className="mt-2 leading-relaxed text-ink-soft">{clip.caption}</p>
                </figcaption>
              </figure>
            );
          })}
        </div>
      )}
      <Lightbox clip={open} onClose={() => setOpen(null)} />
      <div className={`border-t border-line pt-12 ${clips.length > 0 ? "mt-20 lg:mt-24" : ""}`}>
        <p className="max-w-[44rem] text-xl leading-relaxed text-balance">
          Grain has no account, no analytics, and no tracking.{" "}
          <span className="text-ink-soft">Your goals and jars live in a single file on your Mac.</span>
        </p>
      </div>
    </section>
  );
}

/** The picture, grown out of its card; it shrinks back into the same card on close, and can be reversed mid-way. */
function Lightbox({ clip, onClose }: { clip: Clip | null; onClose: () => void }) {
  const reducedMotion = useMedia(REDUCED_MOTION);
  const close = useRef<HTMLButtonElement>(null);
  const latestClose = useRef(onClose);
  latestClose.current = onClose;
  useEffect(() => {
    if (!clip) return;
    const onKey = (e: KeyboardEvent) => {
      if (e.key === "Escape") latestClose.current();
      // Close is the only control, so Tab stays on it.
      if (e.key === "Tab") {
        e.preventDefault();
        close.current?.focus();
      }
    };
    window.addEventListener("keydown", onKey);
    const { overflow, paddingRight } = document.body.style;
    const scrollbar = window.innerWidth - document.documentElement.clientWidth;
    document.body.style.overflow = "hidden";
    if (scrollbar > 0) document.body.style.paddingRight = `${scrollbar}px`;
    close.current?.focus({ preventScroll: true });
    return () => {
      window.removeEventListener("keydown", onKey);
      Object.assign(document.body.style, { overflow, paddingRight });
    };
  }, [clip]);
  return (
    <AnimatePresence>
      {clip && (
        <div className="fixed inset-0 z-50 flex items-center justify-center p-3 sm:p-6" role="dialog" aria-modal="true" aria-label={clip.title}>
          <motion.div
            className="absolute inset-0 bg-[#2a1d15]/90"
            initial={{ opacity: 0 }}
            animate={{ opacity: 1 }}
            exit={{ opacity: 0 }}
            onClick={onClose}
          />
          {/* As wide as fits, without ever being taller than the window or stretched past what the screenshot can fill. */}
          <div className="relative" style={{ width: `min(100%, ${Math.min(1100, clip.still.width * 1.6)}px, calc((100dvh - 152px) * ${clip.still.width / clip.still.height}))` }}>
            {/* With reduced motion it fades in place instead of travelling from its card. */}
            <motion.div {...(reducedMotion ? { initial: { opacity: 0 }, animate: { opacity: 1 }, exit: { opacity: 0 } } : { layoutId: clip.video })}>
              <Frame clip={clip} eager sizes="1100px" />
            </motion.div>
            <motion.div
              className="mt-4 flex items-center justify-between gap-6 text-parchment"
              initial={{ opacity: 0 }}
              animate={{ opacity: 1 }}
              exit={{ opacity: 0, transition: { duration: 0.12 } }}
            >
              <p className="line-clamp-2 min-w-0">{clip.title}</p>
              <button ref={close} type="button" onClick={onClose} className="press shrink-0 rounded-lg bg-parchment/15 px-4 py-2 text-sm font-medium outline-parchment! hover:bg-parchment/25">
                Close
              </button>
            </motion.div>
          </div>
        </div>
      )}
    </AnimatePresence>
  );
}

function Install() {
  return (
    <section id="install" className={`${PAGE} pb-20 lg:pb-28`}>
      <div className="grid gap-x-16 gap-y-10 border-t border-line pt-12 lg:grid-cols-[minmax(0,22rem)_minmax(0,1fr)]">
        <div>
          <h2 className="text-3xl leading-tight">Installing on macOS</h2>
          <p className="mt-3 max-w-[34rem] leading-relaxed text-balance text-ink-soft">
            Grain isn't notarized by Apple yet, so macOS blocks it the first time. You only need to do this once.
          </p>
        </div>
        <ol className="space-y-8">
          <Step n={1}>
            Unzip <Code>Grain.zip</Code> and drag <Code>Grain.app</Code> into your Applications folder.
          </Step>
          <Step n={2}>
            Open Terminal and run:
            <CommandLine command={QUARANTINE_COMMAND} />
            <span className="mt-3 block text-sm text-ink-soft">
              Or open Grain once, then go to System Settings › Privacy &amp; Security and click Open Anyway.
            </span>
          </Step>
        </ol>
      </div>
    </section>
  );
}

/** A section that folds away behind its title. Any link to `#id` on the page opens it and brings it into view. */
function Panel({ id, title, children }: { id: string; title: string; children: ReactNode }) {
  const [open, setOpen] = useState(false);
  const section = useRef<HTMLElement>(null);
  const reveal = useRef(false);
  useEffect(() => {
    const show = () => {
      reveal.current = true;
      setOpen(true);
    };
    const onHash = () => location.hash === `#${id}` && show();
    // Clicks too: following a link to the hash that's already in the address bar changes nothing.
    const onClick = (e: MouseEvent) => e.target instanceof Element && e.target.closest(`a[href="#${id}"]`) && show();
    onHash();
    window.addEventListener("hashchange", onHash);
    document.addEventListener("click", onClick);
    return () => {
      window.removeEventListener("hashchange", onHash);
      document.removeEventListener("click", onClick);
    };
  }, [id]);
  return (
    <section ref={section} id={id} className={PAGE}>
      <div className="border-t border-line">
        <h2 className="font-sans">
          <button
            type="button"
            aria-expanded={open}
            aria-controls={`${id}-panel`}
            onClick={() => {
              reveal.current = false;
              setOpen((o) => !o);
            }}
            className="flex w-full items-center justify-between gap-4 py-5 text-left font-medium"
          >
            {title}
            <motion.svg aria-hidden viewBox="0 0 16 16" className="size-4 shrink-0 text-ink-muted" animate={{ rotate: open ? 90 : 0 }}>
              <path d="m6 3 5 5-5 5" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" />
            </motion.svg>
          </button>
        </h2>
        <AnimatePresence initial={false}>
          {open && (
            <motion.div
              id={`${id}-panel`}
              initial={{ height: 0, opacity: 0 }}
              animate={{ height: "auto", opacity: 1 }}
              exit={{ height: 0, opacity: 0 }}
              // Opened from a link: only now is the page tall enough to scroll the panel into view.
              onAnimationComplete={() => {
                if (reveal.current) section.current?.scrollIntoView();
                reveal.current = false;
              }}
              className="overflow-hidden"
            >
              <div className="pb-10">{children}</div>
            </motion.div>
          )}
        </AnimatePresence>
      </div>
    </section>
  );
}

function Privacy() {
  return (
    <Panel id="privacy" title="Privacy">
      <dl className="grid gap-8 text-sm leading-relaxed md:grid-cols-3">
        <div>
          <dt className="font-medium">No data collection</dt>
          <dd className="mt-2 text-ink-soft">Grain has no accounts, no analytics, no telemetry and no third-party tracking.</dd>
        </div>
        <div>
          <dt className="font-medium">Stored locally</dt>
          <dd className="mt-2 text-ink-soft">
            Your goals, weekly progress and sealed jars are saved on your Mac, in <Code>state.json</Code> inside Grain's app sandbox container.
            Nothing leaves your device.
          </dd>
        </div>
        <div>
          <dt className="font-medium">This website</dt>
          <dd className="mt-2 text-ink-soft">
            This site collects no personal information and sets no tracking cookies. Its host, Vercel, processes IP addresses to deliver
            the page.
          </dd>
        </div>
      </dl>
      <p className="mt-8 text-sm text-ink-muted">
        Applies to Grain v1.0. Effective December 2026. Questions? Reach Robin Liu{" "}
        <a href="https://github.com/rongzeliu" target="_blank" rel="noreferrer" className={LINK}>on GitHub</a>.
      </p>
    </Panel>
  );
}

function Credits() {
  const { credits } = content;
  if (credits.length === 0) return null;
  return (
    <Panel id="credits" title="Credits">
      <p className="text-sm text-ink-soft">Grain is made with these generously shared assets. Thank you to their creators.</p>
      <div className="mt-6 grid gap-8 md:grid-cols-3">
        {credits.map((g) => (
          <div key={g.group} className="min-w-0">
            <h3 className="text-sm font-medium">{g.group}</h3>
            <ul className="mt-3 space-y-2 text-sm">
              {g.items.map((c) => (
                <li key={c.name} className="leading-snug wrap-anywhere">
                  {c.url ? (
                    <a href={c.url} target="_blank" rel="noreferrer" className={LINK}>
                      <bdi>{c.name}</bdi>
                    </a>
                  ) : (
                    <bdi>{c.name}</bdi>
                  )}
                  {c.by && <span className="text-ink-soft"> by <bdi>{c.by}</bdi></span>}
                  {c.note && <span className="mt-0.5 block text-xs text-ink-muted">{c.note}</span>}
                </li>
              ))}
            </ul>
          </div>
        ))}
      </div>
    </Panel>
  );
}

function Footer() {
  const { credits, version, requirements } = content;
  return (
    <footer className={PAGE}>
      <div className="flex flex-col gap-2 border-t border-line py-8 text-sm text-ink-muted sm:flex-row sm:items-center sm:justify-between sm:gap-8">
        <span>
          Grain {version}, {requirements}
        </span>
        <span className="flex shrink-0 items-center gap-6">
          <a href="#privacy" className="py-2 transition-colors hover:text-ink">Privacy</a>
          {credits.length > 0 && <a href="#credits" className="py-2 transition-colors hover:text-ink">Credits</a>}
          <span>© 2026 Robin Liu</span>
        </span>
      </div>
    </footer>
  );
}

const hasRecording = (clip: Clip) => recordings.includes(clip.video) || (!!clip.webm && recordings.includes(clip.webm));
/** The picture's shape, which on a phone is that of its closer crop. Goes with `shape`. */
const ASPECT = "w-full aspect-(--narrow) sm:aspect-(--wide)";
const shape = (clip: Clip) => {
  const still: Pick<Still, "width" | "height" | "narrow"> = { ...clip.still, ...(hasRecording(clip) && clip.recorded) };
  const narrow = still.narrow ?? still;
  return { "--narrow": `${narrow.width} / ${narrow.height}`, "--wide": `${still.width} / ${still.height}` } as CSSProperties;
};

/** The app's window: its recording if public/demo has one, otherwise its screenshot. */
function Frame({ clip, sizes, eager = false }: { clip: Clip; sizes: string; eager?: boolean }) {
  const { still } = clip;
  const [broken, setBroken] = useState(false);
  const [missing, setMissing] = useState(false);
  const reducedMotion = useMedia(REDUCED_MOTION);
  return (
    <div className={`relative overflow-hidden rounded-xl bg-fold shadow-window ${ASPECT}`} style={shape(clip)}>
      {hasRecording(clip) && !broken ? (
        <video
          className="absolute inset-0 size-full object-cover object-left"
          autoPlay={!reducedMotion}
          controls={reducedMotion}
          muted
          loop
          playsInline
          preload={eager ? "auto" : "metadata"}
          poster={still.src}
          aria-label={still.alt}
          onError={() => setBroken(true)}
        >
          {clip.webm && recordings.includes(clip.webm) && <source src={clip.webm} type="video/webm" />}
          {recordings.includes(clip.video) && <source src={clip.video} type="video/mp4" />}
        </video>
      ) : missing ? (
        <p className="absolute inset-0 grid place-content-center p-6 text-center text-sm text-ink-soft">{still.alt}</p>
      ) : (
        <picture>
          {still.narrow && <source media="(max-width: 639px)" type="image/webp" srcSet={still.narrow.webp} />}
          <source type="image/webp" srcSet={still.webp} sizes={sizes} />
          <img
            src={still.src}
            alt={still.alt}
            loading={eager ? "eager" : "lazy"}
            fetchPriority={eager ? "high" : "auto"}
            draggable={false}
            onError={() => setMissing(true)}
            className="absolute inset-0 size-full object-cover"
          />
        </picture>
      )}
    </div>
  );
}

function useScrolledPast(distance: number) {
  return useSyncExternalStore(
    (changed) => {
      window.addEventListener("scroll", changed, { passive: true });
      return () => window.removeEventListener("scroll", changed);
    },
    () => window.scrollY > distance,
  );
}

function useMedia(query: string) {
  return useSyncExternalStore(
    (changed) => {
      const list = window.matchMedia(query);
      list.addEventListener("change", changed);
      return () => list.removeEventListener("change", changed);
    },
    () => window.matchMedia(query).matches,
  );
}

function Step({ n, children }: { n: number; children: ReactNode }) {
  return (
    <li className="flex gap-4">
      <span aria-hidden className="w-6 shrink-0 font-display text-2xl leading-7 text-ink-muted tabular-nums">{n}</span>
      <div className="min-w-0 flex-1 leading-7">{children}</div>
    </li>
  );
}

function Code({ children }: { children: ReactNode }) {
  return <code className="rounded bg-ink/5 px-1.5 py-0.5 font-mono text-[0.9em]">{children}</code>;
}

function CommandLine({ command }: { command: string }) {
  const [copied, setCopied] = useState(false);
  const timer = useRef(0);
  useEffect(() => () => clearTimeout(timer.current), []);
  const copy = async () => {
    try {
      await navigator.clipboard.writeText(command);
      setCopied(true);
      clearTimeout(timer.current);
      timer.current = window.setTimeout(() => setCopied(false), 1600);
    } catch {
      /* Clipboard unavailable: the command is still selectable. */
    }
  };
  return (
    <div className="mt-3 flex flex-wrap items-center justify-between gap-x-2 rounded-[10px] bg-ink py-1.5 pr-1.5 pl-4 text-sm text-parchment">
      {/* Wraps at its space on a phone, and keeps room for the whole path: Copy drops below it if it must. */}
      <code className="min-w-0 flex-[1_1_23ch] py-1.5 font-mono leading-6 wrap-anywhere select-all">{command}</code>
      <button
        type="button"
        onClick={copy}
        className="press min-h-10 min-w-18 shrink-0 self-start rounded-md ml-auto px-3 text-sm text-parchment/85 outline-parchment! hover:bg-parchment/10 hover:text-parchment"
      >
        <span aria-live="polite">{copied ? "Copied" : "Copy"}</span>
      </button>
    </div>
  );
}

function DownloadIcon() {
  return (
    <svg viewBox="0 0 20 20" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" className="size-[18px] shrink-0" aria-hidden>
      <path d="M10 3v10m0 0-4-4m4 4 4-4M4 16h12" />
    </svg>
  );
}
