import { AnimatePresence, motion } from "motion/react";
import { useEffect, useRef, useState, type ReactNode } from "react";
import type { Breakdown as Copy } from "./config";

/** The example that plays. Wording and layout follow the app: GoalMoldView.swift, GoalMolds.swift, GoalsSidebarView.swift. */
const VAGUE = "Read more";
const SUBJECT = "Dune";
/** How long each step plays, in ms. Its moments below are measured from its start. */
const LENGTH = [4600, 4800, 3600, 4000] as const;
const TICK = 50;
const typed = (text: string, ms: number, from: number, pace = 110) => text.slice(0, Math.max(0, Math.floor((ms - from) / pace)));

/** One goal going from vague to done, played in a replica of the app. The steps beside it say where it is, and jump. */
export function Breakdown({ copy, reducedMotion }: { copy: Copy; reducedMotion: boolean }) {
  const [at, setAt] = useState({ step: 0, ms: 0 });
  const [paused, setPaused] = useState(false);
  const [seen, setSeen] = useState(false);
  const stage = useRef<HTMLDivElement>(null);
  useEffect(() => {
    const el = stage.current;
    if (!el) return;
    const observer = new IntersectionObserver(([entry]) => setSeen(!!entry?.isIntersecting), { threshold: 0.4 });
    observer.observe(el);
    return () => observer.disconnect();
  }, []);
  const playing = seen && !paused && !reducedMotion;
  useEffect(() => {
    if (!playing) return;
    const timer = window.setInterval(
      () => setAt(({ step, ms }) => (ms + TICK < LENGTH[step]! ? { step, ms: ms + TICK } : { step: (step + 1) % LENGTH.length, ms: 0 })),
      TICK,
    );
    return () => clearInterval(timer);
  }, [playing]);

  const { step } = at;
  // With reduced motion nothing plays: each step shows how it ends.
  const ms = reducedMotion ? LENGTH[step]! : at.ms;
  return (
    <div className="mb-20 grid gap-x-16 gap-y-10 border-t border-line pt-12 lg:mb-24 lg:grid-cols-[minmax(0,22rem)_minmax(0,1fr)] lg:items-center">
      <div>
        <h2 className="text-3xl">{copy.title}</h2>
        <ol className="mt-6">
          {copy.steps.map((label, i) => (
            <li key={label} className="border-t border-line first:border-t-0">
              <button
                type="button"
                aria-current={step === i ? "step" : undefined}
                onClick={() => setAt({ step: i, ms: 0 })}
                className={`flex w-full items-baseline gap-4 py-3 text-left transition-colors ${step === i ? "text-ink" : "text-ink-muted hover:text-ink"}`}
              >
                <span aria-hidden className="w-4 shrink-0 font-display text-xl tabular-nums">{i + 1}</span>
                <span className={`min-w-0 ${step === i ? "font-medium" : ""}`}>{label}</span>
              </button>
            </li>
          ))}
        </ol>
        {!reducedMotion && (
          <button type="button" onClick={() => setPaused((p) => !p)} className="press mt-2 py-2 text-sm text-ink-muted hover:text-ink">
            {paused ? "Play" : "Pause"}
          </button>
        )}
      </div>
      <div ref={stage} className="grid h-[25rem] place-items-center overflow-hidden rounded-xl bg-fold p-4 sm:p-8">
        <p className="sr-only">
          “Read more” becomes “Read 15 pages of Dune”, 4 times a week, and waits in Today to be ticked off.
        </p>
        <div aria-hidden className="w-full max-w-[25rem] select-none">
          <AnimatePresence mode="wait" initial={false}>
            <motion.div
              // The two questions and the rhythm are one sheet in the app, so it stays put between them.
              key={step === 0 ? "add" : step === 3 ? "today" : "mold"}
              initial={{ opacity: 0, y: 8 }}
              animate={{ opacity: 1, y: 0 }}
              exit={{ opacity: 0, y: -8, transition: { duration: 0.15 } }}
              className="rounded-xl bg-parchment p-5 shadow-window"
            >
              {step === 0 ? <QuickAdd ms={ms} /> : step === 3 ? <Today ms={ms} /> : <Mold step={step} ms={ms} />}
            </motion.div>
          </AnimatePresence>
        </div>
      </div>
    </div>
  );
}

function QuickAdd({ ms }: { ms: number }) {
  const text = typed(VAGUE, ms, 400);
  return (
    <>
      <Tabs />
      <p className="mt-4">
        {text ? <>{text}{ms < 1700 && <Caret />}</> : <span className="text-ink-muted">New goal<Caret /></span>}
      </p>
      <Reveal shown={ms > 1900} className="mt-3 text-sm">
        <p className="text-ink-soft">A little vague. Adding a size or count makes it easier to actually do.</p>
        <p className="mt-3 flex flex-wrap gap-2">
          {["Read 15 pages", "Read 1 chapter"].map((s) => <span key={s} className="rounded-md bg-ink/6 px-2.5 py-1 font-medium">{s}</span>)}
        </p>
        <p className={`mt-3 font-medium text-forest underline-offset-4 ${ms > 3700 ? "underline" : ""}`}>Break it down →</p>
      </Reveal>
    </>
  );
}

function Mold({ step, ms }: { step: number; ms: number }) {
  const asking = step === 1;
  const subject = asking ? typed(SUBJECT, ms, 900, 160) : SUBJECT;
  const unit = asking && ms < 2600 ? null : "15 pages";
  const times = !asking && ms > 1300 ? 4 : 3;
  return (
    <>
      <p className="flex items-baseline justify-between gap-4">
        <span className="font-display text-xl">Break down a goal</span>
        <span className="text-xs text-ink-muted tabular-nums">{step + 1} of 3</span>
      </p>
      <div className="mt-4 h-[8.5rem] text-sm">
        {asking ? (
          <>
            <p className="text-ink-soft">Which book or topic?</p>
            <p className="mt-1 border-b border-ink/20 pb-1.5 text-base">{subject}{ms < 2000 ? <Caret /> : "\u200b"}</p>
            <p className="mt-4 text-ink-soft">How much is one session?</p>
            <p className="mt-1.5 flex flex-wrap gap-x-5">
              {["15 pages", "1 chapter", "20 min"].map((u) => <Option key={u} on={u === unit}>{u}</Option>)}
            </p>
          </>
        ) : (
          <>
            <p className="text-ink-soft">How many times a week?</p>
            <p className="mt-1.5 flex flex-wrap gap-x-4 tabular-nums">
              {[1, 2, 3, 4, 5, 6, 7].map((n) => <Option key={n} on={n === times}>{n}×</Option>)}
            </p>
            <p className="mt-3 text-ink-soft">Any day. It waits in Today until the week’s count is met.</p>
          </>
        )}
      </div>
      <p className="min-h-[4.75rem] border-t border-line pt-4 font-display text-xl">
        {unit ? (
          <>This week, I will read 15 pages of {SUBJECT}, {times} times (any day).</>
        ) : (
          <span className="text-ink-muted">This week, I will…</span>
        )}
      </p>
    </>
  );
}

function Today({ ms }: { ms: number }) {
  const done = ms > 1500;
  return (
    <>
      <Tabs />
      <div className="mt-4 flex items-center gap-3">
        <span className={`grid size-5 shrink-0 place-content-center rounded-[5px] border transition-colors ${done ? "border-transparent bg-[#758a9c]" : "border-ink/35"}`}>
          <motion.svg viewBox="0 0 12 12" className="size-3" initial={false} animate={{ scale: done ? 1 : 0.5, opacity: done ? 1 : 0 }}>
            <path d="m2.5 6.5 2.5 2.5 4.5-6" fill="none" stroke="#f6efe4" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" />
          </motion.svg>
        </span>
        <div className="min-w-0 flex-1">
          <p className={`transition-colors ${done ? "text-ink-muted line-through decoration-ink/35" : ""}`}>Read 15 pages of {SUBJECT}</p>
          <p className="text-xs text-ink-muted tabular-nums">Any day · {done ? 1 : 0}/4 this week</p>
        </div>
        <span className="size-2 shrink-0 rounded-full bg-[#758a9c]" />
      </div>
    </>
  );
}

function Tabs() {
  return (
    <p className="flex gap-5 border-b border-line pb-2.5 text-sm font-semibold">
      <span className="underline decoration-2 underline-offset-[6px]">Today</span>
      <span className="text-ink-muted">Week</span>
    </p>
  );
}

function Option({ on, children }: { on: boolean; children: ReactNode }) {
  return <span className={`border-b pb-0.5 transition-colors ${on ? "border-ink/60 font-medium" : "border-transparent text-ink-muted"}`}>{children}</span>;
}

function Reveal({ shown, className, children }: { shown: boolean; className: string; children: ReactNode }) {
  // Always takes its space, so the panel never changes height while it plays.
  return <motion.div initial={false} animate={{ opacity: shown ? 1 : 0, y: shown ? 0 : 4 }} className={className}>{children}</motion.div>;
}

const Caret = () => <span className="ml-px inline-block h-[1.1em] w-px translate-y-[0.2em] bg-ink" />;
