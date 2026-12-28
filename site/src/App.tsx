import { useEffect, useRef, useState } from "react";
import { CLIPS, CREDITS, DOWNLOAD_SIZE, DOWNLOAD_URL, HERO_CLIP, REQUIREMENTS, VERSION, type Clip } from "./config";

const FEATURES = [
  {
    dot: "bg-clay",
    title: "A glass jar every month",
    body: "Every goal you finish drops a keepsake into this month's jar. At month's end you seal it, and it joins the shelf exactly as it was, with your tasks by pillar and a tally of what you did.",
  },
  {
    dot: "bg-sage",
    title: "Weeks that run Monday to Sunday",
    body: "Weekly goals with a times-per-week target reset every Monday, not when the month turns. Change a target whenever you like without losing what you already did.",
  },
  {
    dot: "bg-slate",
    title: "Made to be touched",
    body: "Charms tumble and settle with real physics, with soft glass tinks and pencil strokes. Spend the coins you earn on desk finishes, jar styles and seasonal window views.",
  },
  {
    dot: "bg-ochre",
    title: "Stays on your Mac",
    body: "No account, no analytics, no tracking. Your goals and jars live in a single file in the app's sandbox.",
  },
];

const QUARANTINE_COMMAND = "xattr -cr /Applications/Grain.app";

export default function App() {
  return (
    <div className="min-h-screen">
      <Header />
      <main>
        <Hero />
        <Showcase />
        <Features />
        <Install />
        <Credits />
      </main>
      <Footer />
    </div>
  );
}

function Header() {
  return (
    <header className="mx-auto flex max-w-6xl items-center justify-between px-6 py-6">
      <a href="#" className="flex items-center gap-2.5">
        <img src="/icon.png" alt="" className="size-8 rounded-[9px] shadow-sm" />
        <span className="font-rounded text-lg font-semibold tracking-tight">Grain</span>
      </a>
      <nav className="flex items-center gap-6 text-sm text-ink/70">
        <a href="#features" className="hidden transition-colors hover:text-ink sm:inline">Features</a>
        <a href="#install" className="transition-colors hover:text-ink">Install</a>
        <a href={DOWNLOAD_URL} download className="font-medium text-forest transition-colors hover:text-forest-deep">
          Download
        </a>
      </nav>
    </header>
  );
}

function Hero() {
  return (
    <section className="mx-auto max-w-6xl px-6 pt-10 pb-16 text-center sm:pt-16">
      <h1 className="font-rounded text-6xl font-semibold tracking-tight sm:text-7xl">Grain</h1>
      <p className="mx-auto mt-5 max-w-xl text-lg text-ink/75 sm:text-xl">A glass jar for the goals you actually keep.</p>
      <div className="mt-9 flex flex-col items-center gap-3">
        <a
          href={DOWNLOAD_URL}
          download
          className="group inline-flex items-center gap-3 rounded-xl bg-forest px-6 py-3.5 font-medium text-parchment shadow-[0_1px_0_rgb(255_255_255/0.15)_inset,0_8px_20px_-8px_rgb(36_63_45/0.6)] transition hover:bg-forest-deep active:translate-y-px"
        >
          <DownloadIcon />
          Download {VERSION} for macOS
        </a>
        <p className="text-sm text-ink/55">
          {REQUIREMENTS} · .zip, {DOWNLOAD_SIZE} ·{" "}
          <a href="#install" className="underline decoration-ink/25 underline-offset-2 hover:text-ink">
            how to install
          </a>
        </p>
      </div>
      <div className="mt-14 sm:mt-16">
        <MacWindow>
          <ClipView clip={HERO_CLIP} poster="/demo/poster.jpg" eager />
        </MacWindow>
        <p className="mt-4 text-sm text-ink/55">{HERO_CLIP.caption}</p>
      </div>
    </section>
  );
}

function Showcase() {
  return (
    <section className="mx-auto max-w-6xl px-6 pb-20">
      <div className="grid gap-6 md:grid-cols-3">
        {CLIPS.map((clip) => (
          <figure key={clip.src}>
            <div className="overflow-hidden rounded-xl border border-ink/10 bg-cream shadow-[0_10px_30px_-18px_rgb(74_51_38/0.5)]">
              <ClipView clip={clip} />
            </div>
            <figcaption className="mt-3 px-1 text-left">
              <span className="font-rounded font-semibold">{clip.title}</span>
              <span className="mt-0.5 block text-sm text-ink/60">{clip.caption}</span>
            </figcaption>
          </figure>
        ))}
      </div>
    </section>
  );
}

function Features() {
  return (
    <section id="features" className="border-y border-ink/10 bg-cream/60">
      <div className="mx-auto grid max-w-6xl gap-x-12 gap-y-10 px-6 py-20 sm:grid-cols-2">
        {FEATURES.map((f) => (
          <div key={f.title}>
            <div className="flex items-center gap-2.5">
              <span className={`size-2 rounded-full ${f.dot}`} />
              <h2 className="font-rounded text-xl font-semibold tracking-tight">{f.title}</h2>
            </div>
            <p className="mt-3 max-w-md leading-relaxed text-ink/70">{f.body}</p>
          </div>
        ))}
      </div>
    </section>
  );
}

function Install() {
  return (
    <section id="install" className="mx-auto max-w-3xl scroll-mt-8 px-6 py-20">
      <h2 className="font-rounded text-3xl font-semibold tracking-tight">Installing on macOS</h2>
      <p className="mt-3 text-ink/70">
        Grain isn't notarized by Apple yet, so macOS blocks it the first time. It takes two steps, once.
      </p>
      <ol className="mt-8 space-y-6">
        <Step n={1}>
          Unzip <Code>Grain.zip</Code> and drag <Code>Grain.app</Code> into your <strong className="font-semibold">Applications</strong> folder.
        </Step>
        <Step n={2}>
          <span>Open Terminal and run:</span>
          <CommandLine command={QUARANTINE_COMMAND} />
          <span className="mt-3 block text-sm text-ink/60">
            Or open Grain once, then go to <strong className="font-medium text-ink/80">System Settings › Privacy &amp; Security</strong> and
            click <strong className="font-medium text-ink/80">Open Anyway</strong>.
          </span>
        </Step>
      </ol>
    </section>
  );
}

function Credits() {
  // The footer's Credits link opens the panel, not just scrolls to it.
  const details = useRef<HTMLDetailsElement>(null);
  useEffect(() => {
    const open = () => {
      if (location.hash === "#credits" && details.current) details.current.open = true;
    };
    open();
    window.addEventListener("hashchange", open);
    return () => window.removeEventListener("hashchange", open);
  }, []);
  return (
    <section id="credits" className="mx-auto max-w-3xl scroll-mt-8 px-6 pb-20">
      <details ref={details} className="group rounded-xl border border-ink/10 bg-cream/50 px-5 py-4">
        <summary className="flex cursor-pointer list-none items-center justify-between font-rounded font-semibold [&::-webkit-details-marker]:hidden">
          Credits
          <span className="text-sm font-normal text-ink/50 transition-transform group-open:rotate-90">›</span>
        </summary>
        <p className="mt-3 text-sm text-ink/60">Grain is made with these generously shared assets. Thank you to their creators.</p>
        <div className="mt-4 grid gap-6 sm:grid-cols-3">
          {CREDITS.map((g) => (
            <div key={g.group}>
              <h3 className="text-xs font-semibold tracking-wide text-ink/50 uppercase">{g.group}</h3>
              <ul className="mt-2 space-y-1.5 text-sm">
                {g.items.map((c) => (
                  <li key={c.name} className="leading-snug">
                    {c.url ? (
                      <a href={c.url} target="_blank" rel="noreferrer" className="underline decoration-ink/20 underline-offset-2 hover:decoration-ink/60">
                        {c.name}
                      </a>
                    ) : (
                      c.name
                    )}
                    {c.by && <span className="text-ink/55"> by {c.by}</span>}
                    {c.note && <span className="block text-xs text-ink/45">{c.note}</span>}
                  </li>
                ))}
              </ul>
            </div>
          ))}
        </div>
      </details>
    </section>
  );
}

function Footer() {
  return (
    <footer className="border-t border-ink/10">
      <div className="mx-auto flex max-w-6xl flex-col gap-2 px-6 py-8 text-sm text-ink/55 sm:flex-row sm:items-center sm:justify-between">
        <span>
          Grain {VERSION} · {REQUIREMENTS}
        </span>
        <span className="flex items-center gap-5">
          <a href="#credits" className="hover:text-ink">Credits</a>
          <span>© 2026 Robin Liu</span>
        </span>
      </div>
    </footer>
  );
}

/** A quiet macOS window frame around the hero clip. */
function MacWindow({ children }: { children: React.ReactNode }) {
  return (
    <div className="mx-auto max-w-5xl overflow-hidden rounded-2xl border border-ink/15 bg-cream shadow-[0_30px_80px_-30px_rgb(74_51_38/0.55),0_2px_6px_rgb(74_51_38/0.08)]">
      <div className="flex h-9 items-center gap-2 border-b border-ink/10 bg-parchment px-4">
        <span className="size-3 rounded-full bg-[#ec6a5e]" />
        <span className="size-3 rounded-full bg-[#f4bf4f]" />
        <span className="size-3 rounded-full bg-[#61c554]" />
      </div>
      {children}
    </div>
  );
}

/** Plays a recording from public/demo; until the file exists, shows a placeholder frame (or the poster). */
function ClipView({ clip, poster, eager = false }: { clip: Clip; poster?: string; eager?: boolean }) {
  const [missing, setMissing] = useState(false);
  return (
    <div className="relative aspect-[1100/760] w-full bg-cream">
      {!missing && (
        <video
          className="absolute inset-0 size-full object-cover"
          autoPlay
          muted
          loop
          playsInline
          preload={eager ? "auto" : "metadata"}
          poster={poster}
          aria-label={clip.title}
          onError={() => setMissing(true)}
        >
          {clip.webm && <source src={clip.webm} type="video/webm" />}
          <source src={clip.src} type="video/mp4" onError={() => setMissing(true)} />
        </video>
      )}
      {missing &&
        (poster ? (
          <img src={poster} alt="Grain's desk: a glass jar of charms by a snowy window" className="absolute inset-0 size-full object-cover" />
        ) : (
          <div className="absolute inset-0 flex flex-col items-center justify-center gap-2 text-ink/45">
            <PlayIcon />
            <span className="text-sm">Clip coming soon</span>
            <span className="font-mono text-xs text-ink/35">{clip.src}</span>
          </div>
        ))}
    </div>
  );
}

function Step({ n, children }: { n: number; children: React.ReactNode }) {
  return (
    <li className="flex gap-4">
      <span className="flex size-7 shrink-0 items-center justify-center rounded-full bg-forest font-rounded text-sm font-semibold text-parchment">
        {n}
      </span>
      <div className="min-w-0 flex-1 pt-0.5 leading-relaxed text-ink/80">{children}</div>
    </li>
  );
}

function Code({ children }: { children: React.ReactNode }) {
  return <code className="rounded bg-ink/[0.07] px-1.5 py-0.5 font-mono text-[0.9em]">{children}</code>;
}

function CommandLine({ command }: { command: string }) {
  const [copied, setCopied] = useState(false);
  const copy = async () => {
    try {
      await navigator.clipboard.writeText(command);
      setCopied(true);
      setTimeout(() => setCopied(false), 1600);
    } catch {
      /* Clipboard unavailable: the command is still selectable. */
    }
  };
  return (
    <div className="mt-3 flex items-center justify-between gap-3 rounded-lg bg-ink px-4 py-3 font-mono text-sm text-parchment">
      <code className="overflow-x-auto whitespace-nowrap select-all">{command}</code>
      <button
        type="button"
        onClick={copy}
        className="shrink-0 rounded-md px-2 py-1 font-sans text-xs text-parchment/70 transition-colors hover:bg-parchment/10 hover:text-parchment"
        aria-label="Copy command"
      >
        {copied ? "Copied" : "Copy"}
      </button>
    </div>
  );
}

function DownloadIcon() {
  return (
    <svg viewBox="0 0 20 20" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" className="size-5" aria-hidden>
      <path d="M10 3v10m0 0-4-4m4 4 4-4M4 16h12" />
    </svg>
  );
}

function PlayIcon() {
  return (
    <svg viewBox="0 0 24 24" className="size-8" aria-hidden>
      <circle cx="12" cy="12" r="11" fill="none" stroke="currentColor" strokeWidth="1.2" />
      <path d="M10 8.5v7l6-3.5z" fill="currentColor" />
    </svg>
  );
}
