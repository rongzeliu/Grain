import { AnimatePresence, motion } from "motion/react";
import { useEffect, useLayoutEffect, useRef, useState, type ReactNode, type RefObject } from "react";
import { DOWNLOAD_URL, type Breakdown as Copy } from "./config";

/** The app's goal wording, only needed for "Try it yourself": fetched once this section is on screen. */
let molds: typeof import("./molds");
const loadMolds = async () => {
  molds ??= await import("./molds");
};

/** The example that plays. Wording and layout follow the app: GoalMoldView.swift, GoalMolds.swift, GoalsSidebarView.swift. */
const VAGUE = "Read more";
const SUBJECT = "Dune";
/** How long each step plays, in ms. Its moments below are measured from its start. */
const LENGTH = [4900, 4900, 4300, 4000] as const;
const DAYS = ["Mon", "Wed", "Fri"];
const TICK = 50;
/** What the pointer does in each step: when it sets off, for which control (its data-cue), and when it clicks. */
const CUES = [
  [{ from: 0, on: "goal", click: 850 }, { from: 3300, on: "break-down", click: 4550 }],
  [{ from: 200, on: "subject", click: 900 }, { from: 2050, on: "unit", click: 2750 }, { from: 3500, on: "next", click: 4550 }],
  [{ from: 200, on: "Mon", click: 900 }, { from: 1200, on: "Wed", click: 1600 }, { from: 1900, on: "Fri", click: 2300 }, { from: 2900, on: "next", click: 3950 }],
  [{ from: 300, on: "tick", click: 1400 }],
];
const PRESS = 180;
const cueFor = (step: number, on: string) => CUES[step]!.find((c) => c.on === on)!;
const clicked = (step: number, on: string, ms: number) => ms >= cueFor(step, on).click;
const pressed = (step: number, on: string, ms: number) => clicked(step, on, ms) && ms < cueFor(step, on).click + PRESS;
/** The pointer has arrived: it travels for about 500 ms. */
const hovered = (step: number, on: string, ms: number) => ms > cueFor(step, on).from + 450;

/** Typed a key at a time, a little unevenly, starting shortly after its field is clicked. */
function typing(text: string, step: number, on: string, ms: number) {
  const start = cueFor(step, on).click + 250;
  const keyAt = (i: number) => start + i * 115 + [0, 35, -20, 45, 10][i % 5]!;
  const shown = [...text].filter((_, i) => ms >= keyAt(i)).join("");
  const busy = ms >= start && shown.length < text.length;
  return { shown, done: shown.length === text.length, caret: clicked(step, on, ms) && (busy || Math.floor(ms / 500) % 2 === 1) };
}

/** One goal going from vague to done, played in a replica of the app. The steps beside it say where it is, and jump.
 *  "Try it yourself" hands the same replica over to the visitor's own goal. */
export function Breakdown({ copy, reducedMotion }: { copy: Copy; reducedMotion: boolean }) {
  const [at, setAt] = useState({ step: 0, ms: 0 });
  const [seen, setSeen] = useState(false);
  const [own, setOwn] = useState<Draft | null>(null);
  const stage = useRef<HTMLDivElement>(null);
  useEffect(() => {
    const el = stage.current;
    if (!el) return;
    const observer = new IntersectionObserver(([entry]) => {
      setSeen(!!entry?.isIntersecting);
      if (entry?.isIntersecting) loadMolds().catch(() => {}); // Tried again on the click.
    }, { threshold: 0.4 });
    observer.observe(el);
    return () => observer.disconnect();
  }, []);
  const playing = seen && !reducedMotion && !own;
  useEffect(() => {
    if (!playing) return;
    const timer = window.setInterval(
      () => setAt(({ step, ms }) => (ms + TICK < LENGTH[step]! ? { step, ms: ms + TICK } : { step: (step + 1) % LENGTH.length, ms: 0 })),
      TICK,
    );
    return () => clearInterval(timer);
  }, [playing]);

  // On a phone the panel is below the button that starts it.
  const trying = !!own;
  useEffect(() => {
    if (trying) stage.current?.scrollIntoView({ block: "nearest" });
  }, [trying]);

  const step = own ? own.step : at.step;
  // With reduced motion nothing plays: each step shows how it ends.
  const ms = reducedMotion ? LENGTH[at.step]! : at.ms;
  // The two questions and the rhythm are one sheet in the app, so it stays put between them.
  const panel = `${own ? "own" : "demo"}-${step === 0 ? "add" : step === 3 ? "today" : "mold"}`;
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
                // Their own goal only goes back this way; going on is up to its answers.
                disabled={!!own && i > own.step}
                onClick={() => (own ? setOwn({ ...own, step: own.direct ? 0 : i, done: false }) : setAt({ step: i, ms: 0 }))}
                className={`flex w-full items-baseline gap-4 py-3 text-left transition-colors ${step === i ? "text-ink" : "text-ink-muted enabled:hover:text-ink"}`}
              >
                <span aria-hidden className="w-4 shrink-0 font-display text-xl tabular-nums">{i + 1}</span>
                <span className={`min-w-0 ${step === i ? "font-medium" : ""}`}>{label}</span>
              </button>
            </li>
          ))}
        </ol>
        <div className="mt-5 flex flex-wrap items-center gap-x-5 gap-y-2">
          {own ? (
            <button type="button" onClick={() => setOwn(null)} className={QUIET}>Watch the example</button>
          ) : (
            <button type="button" onClick={() => loadMolds().then(() => setOwn(EMPTY), () => location.reload())} className={`${SOLID} px-4 py-2.5`}>Try it yourself</button>
          )}
        </div>
        {own && <p className="mt-1 text-sm text-ink-muted">What you type stays on this page.</p>}
      </div>
      <div ref={stage} className={`relative grid place-items-center overflow-hidden rounded-xl bg-fold p-4 sm:p-8 ${own ? "min-h-[29rem] sm:min-h-[27rem]" : "h-[29rem] sm:h-[27rem]"}`}>
        {!own && (
          <p className="sr-only">
            “Read more” becomes “Read 15 pages of Dune”, 3 times a week on Monday, Wednesday and Friday, and shows up in Today to be ticked off.
          </p>
        )}
        {/* Panels share one cell and cross-fade, so the stage is never empty. */}
        <div aria-hidden={!own} className={`grid w-full max-w-[26.5rem] items-center ${own ? "" : "select-none"}`}>
          <AnimatePresence initial={false}>
            <motion.div
              key={panel}
              data-panel={panel}
              initial={{ opacity: 0, y: 8 }}
              animate={{ opacity: 1, y: 0 }}
              exit={{ opacity: 0, transition: { duration: 0.15 } }}
              className="col-start-1 row-start-1 min-w-0 rounded-xl bg-parchment p-5 shadow-window"
            >
              {own ? (
                <Own draft={own} onChange={setOwn} still={reducedMotion} />
              ) : step === 0 ? <QuickAdd ms={ms} /> : step === 3 ? <Today ms={ms} /> : <Mold step={step} ms={ms} />}
            </motion.div>
          </AnimatePresence>
        </div>
        {!reducedMotion && (own
          ? <Guide key={JSON.stringify(own)} stage={stage} panel={panel} on={nextFor(own)} />
          : <Pointer stage={stage} panel={panel} on={CUES[step]!.filter((c) => ms >= c.from).at(-1)?.on} down={CUES[step]!.some((c) => pressed(step, c.on, ms))} />)}
      </div>
    </div>
  );
}

/** The mouse in the example. It finds each control by where the layout put it, so it lands right at any width. */
function Pointer({ stage, panel, on, down }: { stage: RefObject<HTMLDivElement | null>; panel: string; on: string | undefined; down: boolean }) {
  const [spot, setSpot] = useState<{ x: number; y: number } | null>(null);
  useLayoutEffect(() => {
    const el = stage.current;
    if (!el || !on) return;
    const find = () => {
      const target = el.querySelector<HTMLElement>(`[data-panel="${panel}"] [data-cue="${on}"]`);
      if (!target) return;
      // Fields are clicked near where the text starts. Offsets ignore the panel's entrance, which rects would not.
      let x = Math.min(target.offsetWidth * 0.6, 90), y = target.offsetHeight * 0.6;
      for (let n: HTMLElement | null = target; n && n !== el; n = n.offsetParent as HTMLElement | null) {
        x += n.offsetLeft;
        y += n.offsetTop;
      }
      setSpot({ x, y });
    };
    find();
    const observer = new ResizeObserver(find);
    observer.observe(el);
    const card = el.querySelector(`[data-panel="${panel}"]`);
    if (card) observer.observe(card);
    return () => observer.disconnect();
  }, [stage, panel, on]);
  if (!spot) return null;
  return (
    <motion.div
      aria-hidden
      data-pointer
      className="pointer-events-none absolute top-0 left-0"
      initial={{ x: spot.x + 110, y: spot.y + 130, opacity: 0 }}
      animate={{ ...spot, opacity: 1 }}
      transition={{ duration: 0.5, ease: [0.45, 0, 0.15, 1] }}
    >
      {/* The tip of the arrow is the hot spot, so it presses from there. */}
      <svg viewBox="0 0 16 22" className={`-mt-px -ml-px h-[22px] w-4 origin-top-left drop-shadow-sm transition-transform duration-100 ${down ? "scale-[0.86]" : ""}`}>
        <path d="M1 1v16.2l3.9-3.7 2.5 5.9 2.7-1.1-2.5-5.8h5.3z" fill="#1d1510" stroke="#fffaf2" strokeWidth="1.3" strokeLinejoin="round" />
      </svg>
    </motion.div>
  );
}

/** The control that takes a visitor's goal forward from where it stands. */
function nextFor(d: Draft) {
  if (d.step === 0) return d.text.trim() ? "next" : undefined;
  if (d.step === 3) return d.done ? undefined : "tick";
  if (molds.actionOf(molds.moldFor(d.text), d.subject, d.ownUnit.trim() || d.pick)) return "next";
  return d.subject.trim() ? "unit" : "subject";
}

/** While a visitor pauses, a pointer shows what to click next. It only points, and goes as soon as they do anything. */
function Guide({ stage, panel, on }: { stage: RefObject<HTMLDivElement | null>; panel: string; on: string | undefined }) {
  const [idle, setIdle] = useState(0);
  useEffect(() => {
    const timer = window.setInterval(() => setIdle((ms) => ms + PRESS), PRESS);
    const el = stage.current;
    const reset = () => setIdle(0);
    const events = ["pointermove", "pointerdown", "keydown"] as const;
    events.forEach((e) => el?.addEventListener(e, reset));
    return () => {
      clearInterval(timer);
      events.forEach((e) => el?.removeEventListener(e, reset));
    };
  }, [stage]);
  if (!on || idle < 2000) return null;
  return <Pointer stage={stage} panel={panel} on={on} down={idle > 2700 && Math.floor((idle - 2700) / PRESS) % 12 === 0} />;
}

/** Example goals typed into the empty field, one after another. */
const EXAMPLES = ["get in shape", "draw more", "learn Spanish"];
function useTypedExample(on: boolean) {
  const [ms, setMs] = useState(0);
  useEffect(() => {
    if (!on) return;
    setMs(0);
    const timer = window.setInterval(() => setMs((t) => t + TICK), TICK);
    return () => clearInterval(timer);
  }, [on]);
  const EACH = 3600;
  const text = EXAMPLES[Math.floor(ms / EACH) % EXAMPLES.length]!, at = ms % EACH;
  // Typed in, held, then deleted faster than it was typed.
  const count = at < 2700 ? (at - 500) / 100 : text.length - (at - 2700) / 45;
  return text.slice(0, Math.max(0, Math.floor(count)));
}

const SOLID = "press rounded-lg bg-forest text-sm font-medium text-parchment enabled:hover:bg-forest-deep disabled:opacity-40";
const QUIET = "press py-2 text-sm text-ink-muted hover:text-ink";
const WEEK = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"];
const PILLARS: Record<string, string> = { fitness: "#859978", academic: "#758a9c", creative: "#c79e5e", projects: "#b8755c", custom: "#b8755c" };

/** A visitor's goal on its way through the steps. */
type Draft = {
  step: number;
  text: string;
  subject: string;
  pick: string;
  ownUnit: string;
  times: number;
  days: string[];
  /** Clear enough as typed: it skipped the questions, as a one-off. */
  direct: boolean;
  done: boolean;
};
const EMPTY: Draft = { step: 0, text: "", subject: "", pick: "", ownUnit: "", times: 3, days: [], direct: false, done: false };

function Own({ draft, onChange, still }: { draft: Draft; onChange: (d: Draft) => void; still: boolean }) {
  const example = useTypedExample(!still && draft.step === 0 && !draft.text);
  const mold = molds.moldFor(draft.text);
  const custom = mold.id === "custom";
  const vague = molds.isVague(draft.text);
  const typedText = draft.text.trim();
  const unit = draft.ownUnit.trim() || draft.pick;
  const action = molds.actionOf(mold, draft.subject, unit);
  const title = draft.direct ? typedText : action;
  const set = (change: Partial<Draft>) => onChange({ ...draft, ...change });
  // Each step's first field takes the keyboard, without the page jumping to it.
  const field = useRef<HTMLInputElement>(null);
  useEffect(() => field.current?.focus({ preventScroll: true }), [draft.step]);

  const breakDown = () => set({
    step: 1, direct: false, times: 3, days: [], ownUnit: "",
    subject: custom && !vague ? typedText : molds.subjectOf(mold, draft.text), pick: custom ? "" : mold.unitPicks[0]!,
  });
  const addDirect = () => set({ step: 3, direct: true, done: false });

  if (draft.step === 0) {
    return (
      <form onSubmit={(e) => { e.preventDefault(); if (typedText) (vague ? breakDown : addDirect)(); }}>
        <Tabs />
        <input
          ref={field} value={draft.text} onChange={(e) => set({ text: e.target.value })} maxLength={60} enterKeyHint="go"
          aria-label="Your goal" placeholder={still ? "A goal you keep putting off" : example} className={`${FIELD} mt-3`}
        />
        <div className="mt-3 min-h-[8.25rem] text-sm" aria-live="polite">
          {vague ? (
            <>
              <p className="text-ink-soft">A little vague. Adding a size or count makes it easier to actually do.</p>
              <p className="mt-3 flex flex-wrap gap-2">
                {molds.suggestionsFor(draft.text).map((s) => (
                  <button key={s} type="button" onClick={() => { set({ text: s }); field.current?.focus({ preventScroll: true }); }} className="press rounded-md bg-ink/6 px-2.5 py-1 text-left font-medium wrap-anywhere hover:bg-ink/10">{s}</button>
                ))}
              </p>
              <button type="submit" data-cue="next" className={`${SOLID} mt-3 px-3 py-1.5`}>Break it down</button>
            </>
          ) : typedText ? (
            <>
              <p className="text-ink-soft">That’s clear enough to do. Add it as it is, or make it a weekly goal.</p>
              <p className="mt-3 flex flex-wrap items-center gap-x-5 gap-y-2">
                <button type="submit" data-cue="next" className={`${SOLID} px-3 py-1.5`}>Add to Today</button>
                <button type="button" onClick={breakDown} className="press py-1 font-medium text-forest underline-offset-4 hover:underline">Break it down →</button>
              </p>
            </>
          ) : (
            <p className="text-ink-soft">{still ? "Try “get in shape”, “draw more” or “learn Spanish”." : "Type a goal you keep putting off. Vague is fine."}</p>
          )}
        </div>
      </form>
    );
  }

  if (draft.step === 3) {
    const schedule = draft.days.length === 7 ? "Daily" : WEEK.filter((d) => draft.days.includes(d)).map((d) => d[0]).join(" ") || "Any day";
    return (
      <>
        <Tabs added={!draft.done} />
        <button type="button" role="checkbox" aria-checked={draft.done} onClick={() => set({ done: !draft.done })} className="mt-3 flex w-full items-center gap-3 py-1 text-left">
          <GoalRow title={title} note={draft.direct ? null : `${schedule} · ${draft.done ? 1 : 0}/${draft.times} this week`} done={draft.done} color={PILLARS[mold.category]!} />
        </button>
        <div className="mt-4 border-t border-line pt-4 text-sm" aria-live="polite">
          <p className="text-ink-soft">
            {draft.done ? "In Grain, that just dropped a charm into this month’s jar." : "There it is, small enough to finish. Tick it off."}
          </p>
          <p className="mt-3 flex flex-wrap items-center gap-x-5 gap-y-2">
            {draft.done && <a href={DOWNLOAD_URL} download className={`${SOLID} px-3 py-1.5 hover:bg-forest-deep pointer-coarse:hidden`}>Download for Mac</a>}
            <button type="button" onClick={() => onChange(EMPTY)} className="press py-1 font-medium text-forest underline-offset-4 hover:underline">Try another goal</button>
          </p>
        </div>
      </>
    );
  }

  const asking = draft.step === 1;
  const toggle = (day: string) => {
    const days = draft.days.includes(day) ? draft.days.filter((d) => d !== day) : [...draft.days, day];
    set({ days, times: days.length || draft.times });
  };
  const when = draft.days.length === 7 ? "every day" : WEEK.filter((d) => draft.days.includes(d)).join(", ") || "any day";
  return (
    <form onSubmit={(e) => { e.preventDefault(); if (action) set({ step: draft.step + 1, done: false }); }}>
      <p className="flex items-baseline justify-between gap-4">
        <span className="font-display text-xl">Break down a goal</span>
        <span className="text-xs text-ink-muted tabular-nums">{draft.step + 1} of 3</span>
      </p>
      <div className="mt-4 min-h-[9.5rem] text-sm">
        {asking ? (
          <>
            <label className="block text-ink-soft">
              {mold.subjectPrompt}
              <input ref={field} data-cue="subject" value={draft.subject} onChange={(e) => set({ subject: e.target.value })} maxLength={40} placeholder={mold.subjectExample} className={FIELD} />
            </label>
            <p className="mt-4 text-ink-soft">{mold.unitPrompt}</p>
            <div data-cue="unit" className="mt-1 flex flex-wrap items-baseline gap-x-5">
              {mold.unitPicks.map((u) => (
                <Choice key={u} on={unit === u} onClick={() => set({ pick: custom && unit === u ? "" : u, ownUnit: "" })}>{u}</Choice>
              ))}
              <input value={draft.ownUnit} onChange={(e) => set({ ownUnit: e.target.value })} maxLength={20} aria-label="Your own session size" placeholder="Or your own" className={`${FIELD} mt-0! w-auto! min-w-0 flex-[1_1_6rem]`} />
            </div>
          </>
        ) : (
          <>
            <div className="flex flex-wrap justify-between gap-x-4 gap-y-3">
              <div role="group" aria-label="How many times a week?">
                <p className="text-ink-soft">How many times a week?</p>
                <p className="mt-1 flex gap-x-2.5 tabular-nums">
                  {[1, 2, 3, 4, 5, 6, 7].map((n) => (
                    <Choice key={n} on={draft.times === n} onClick={() => set({ times: n, days: draft.days.length === n ? draft.days : [] })}>{n}×</Choice>
                  ))}
                </p>
              </div>
              <div role="group" aria-label="On which days?">
                <p className="text-ink-soft">On which days?</p>
                <p className="mt-1 flex gap-x-1.5">
                  <Choice on={!draft.days.length} onClick={() => set({ days: [] })}>Any day</Choice>
                  <span className="mx-0.5 my-2 w-px bg-ink/15" />
                  {WEEK.map((d) => <Choice key={d} label={d} on={draft.days.includes(d)} onClick={() => toggle(d)}>{d[0]}</Choice>)}
                </p>
              </div>
            </div>
            <p className="mt-2 text-ink-soft">
              {draft.days.length ? "It shows up in Today on those days." : "It waits in Today until the week’s count is met."}
            </p>
          </>
        )}
      </div>
      <p className="min-h-[6.5rem] border-t sm:min-h-[4.75rem] border-line pt-4 font-display text-xl wrap-anywhere">
        {action ? (
          <>This week, I will {molds.lowercasedFirst(action)}, {draft.times} {draft.times === 1 ? "time" : "times"} ({when}).</>
        ) : (
          <span className="text-ink-muted">This week, I will…</span>
        )}
      </p>
      <p className="mt-3 flex items-center justify-between">
        <button type="button" onClick={() => set({ step: draft.step - 1 })} className={QUIET}>Back</button>
        <button type="submit" data-cue="next" disabled={!action} className={`${SOLID} px-3 py-1.5`}>{asking ? "Continue" : "Add goal"}</button>
      </p>
    </form>
  );
}

const FIELD = "mt-1 block w-full border-b border-ink/20 bg-transparent pb-1.5 text-base text-ink outline-none placeholder:text-ink-muted/70 focus:border-forest";

function Choice({ on, label, onClick, children }: { on: boolean; label?: string; onClick: () => void; children: ReactNode }) {
  return (
    <button type="button" aria-pressed={on} aria-label={label} onClick={onClick} className="py-1 enabled:hover:text-ink">
      <Option on={on}>{children}</Option>
    </button>
  );
}

function QuickAdd({ ms }: { ms: number }) {
  const { shown: text, done, caret } = typing(VAGUE, 0, "goal", ms);
  return (
    <>
      <Tabs />
      <p data-cue="goal" className={`mt-3 border-b pb-1.5 transition-colors ${clicked(0, "goal", ms) ? "border-forest" : "border-ink/20"}`}>
        {text}<Caret on={caret} />{!text && <span className="text-ink-muted">New goal</span>}
      </p>
      <Reveal shown={done && ms > 2400} className="mt-3 text-sm">
        <p className="text-ink-soft">A little vague. Adding a size or count makes it easier to actually do.</p>
        <p className="mt-3 flex flex-wrap gap-2">
          {["Read 15 pages", "Read 1 chapter"].map((s) => <span key={s} className="rounded-md bg-ink/6 px-2.5 py-1 font-medium">{s}</span>)}
        </p>
        <p className="mt-3">
          <span data-cue="break-down" className={`inline-block font-medium text-forest underline-offset-4 transition-transform duration-100 ${hovered(0, "break-down", ms) ? "underline" : ""} ${pressed(0, "break-down", ms) ? "scale-[0.97]" : ""}`}>Break it down →</span>
        </p>
      </Reveal>
    </>
  );
}

function Mold({ step, ms }: { step: number; ms: number }) {
  const asking = step === 1;
  const subject = typing(SUBJECT, 1, "subject", asking ? ms : LENGTH[1]);
  const unit = asking && !clicked(1, "unit", ms) ? null : "15 pages";
  // Picking days sets the count, as in the app.
  const days = asking ? [] : DAYS.filter((d) => clicked(2, d, ms));
  const times = days.length || 3;
  return (
    <>
      <p className="flex items-baseline justify-between gap-2 whitespace-nowrap">
        <span className="font-display text-xl">Break down a goal</span>
        <span className="flex items-center gap-2 text-xs sm:gap-3 text-ink-muted tabular-nums">
          {step + 1} of 3
          <svg viewBox="0 0 10 10" className="size-2.5">
            <path d="m1.5 1.5 7 7m0-7-7 7" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" />
          </svg>
        </span>
      </p>
      <div className="mt-4 h-[8.5rem] text-sm">
        {asking ? (
          <>
            <p className="text-ink-soft">Which book or topic?</p>
            <p data-cue="subject" className={`mt-1 border-b pb-1.5 text-base transition-colors ${clicked(1, "subject", ms) && !unit ? "border-forest" : "border-ink/20"}`}>
              {subject.shown}<Caret on={subject.caret && !unit} />
            </p>
            <p className="mt-4 text-ink-soft">How much is one session?</p>
            <p className="mt-1.5 flex flex-wrap gap-x-5">
              {["15 pages", "1 chapter", "20 min"].map((u) => <Option key={u} cue={u === "15 pages" ? "unit" : undefined} on={u === unit}>{u}</Option>)}
            </p>
          </>
        ) : (
          <>
            <div className="flex flex-wrap justify-between gap-x-4 gap-y-3">
              <div>
                <p className="text-ink-soft">How many times a week?</p>
                <p className="mt-1.5 flex gap-x-2.5 tabular-nums">
                  {[1, 2, 3, 4, 5, 6, 7].map((n) => <Option key={n} on={n === times}>{n}×</Option>)}
                </p>
              </div>
              <div>
                <p className="text-ink-soft">On which days?</p>
                <p className="mt-1.5 flex gap-x-1.5">
                  <Option on={days.length === 0}>Any day</Option>
                  <span className="mx-0.5 my-1 w-px bg-ink/15" />
                  {["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"].map((d) => <Option key={d} cue={d} on={days.includes(d)}>{d[0]}</Option>)}
                </p>
              </div>
            </div>
            <p className="mt-3 text-ink-soft max-sm:hidden">
              {days.length ? "It shows up in Today on those days." : "It waits in Today until the week’s count is met."}
            </p>
          </>
        )}
      </div>
      <p className="min-h-[6.5rem] border-t sm:min-h-[4.75rem] border-line pt-4 font-display text-xl">
        {unit ? (
          <>This week, I will read 15 pages of {SUBJECT}, {times} {times === 1 ? "time" : "times"} ({days.length ? days.join(", ") : "any day"}).</>
        ) : (
          <span className="text-ink-muted">This week, I will…</span>
        )}
      </p>
      <p className="mt-3 flex items-center justify-between text-sm">
        <span className="text-ink-muted">Back</span>
        <span
          data-cue="next"
          className={`rounded-lg px-3 py-1.5 font-medium text-parchment transition duration-100 ${hovered(step, "next", ms) ? "bg-forest-deep" : "bg-forest"} ${unit ? "" : "opacity-40"} ${pressed(step, "next", ms) ? "scale-[0.97]" : ""}`}
        >
          {asking ? "Continue" : "Add goal"}
        </span>
      </p>
    </>
  );
}

function Today({ ms }: { ms: number }) {
  const done = clicked(3, "tick", ms);
  return (
    <>
      <Tabs added={ms < 2400} />
      <div className="mt-4 flex items-center gap-3">
        <GoalRow title={`Read 15 pages of ${SUBJECT}`} note={`M W F · ${done ? 1 : 0}/3 this week`} done={done} color={PILLARS.academic!} />
      </div>
    </>
  );
}

function GoalRow({ title, note, done, color }: { title: string; note: string | null; done: boolean; color: string }) {
  return (
    <>
      <span data-cue="tick" className={`grid size-5 shrink-0 place-content-center rounded-[5px] border transition-colors ${done ? "border-transparent" : "border-ink/35"}`} style={done ? { background: color } : undefined}>
        <motion.svg viewBox="0 0 12 12" className="size-3" initial={false} animate={{ scale: done ? 1 : 0.5, opacity: done ? 1 : 0 }}>
          <path d="m2.5 6.5 2.5 2.5 4.5-6" fill="none" stroke="#f6efe4" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" />
        </motion.svg>
      </span>
      <span className="min-w-0 flex-1">
        <span className={`block transition-colors wrap-anywhere ${done ? "text-ink-muted line-through decoration-ink/35" : ""}`}>{title}</span>
        {note && <span className="block text-xs text-ink-muted tabular-nums">{note}</span>}
      </span>
      <span className="size-2 shrink-0 rounded-full" style={{ background: color }} />
    </>
  );
}

/** `added` shows that the goal was saved, beside the tabs so nothing below it moves. */
function Tabs({ added = false }: { added?: boolean }) {
  return (
    <p className="flex gap-5 border-b border-line pb-2.5 text-sm font-semibold">
      <span className="underline decoration-2 underline-offset-[6px]">Today</span>
      <span className="text-ink-muted">Week</span>
      <AnimatePresence>
        {added && (
          <motion.span
            role="status"
            className="ml-auto flex items-center gap-1.5 font-medium text-forest"
            initial={{ opacity: 0, x: 6 }}
            animate={{ opacity: 1, x: 0, transition: { delay: 0.2, duration: 0.25 } }}
            exit={{ opacity: 0, transition: { duration: 0.2 } }}
          >
            <svg aria-hidden viewBox="0 0 12 12" className="size-3.5">
              <motion.path
                d="m2 6.5 2.8 2.8L10 3.2" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round"
                initial={{ pathLength: 0 }} animate={{ pathLength: 1 }} transition={{ delay: 0.35, duration: 0.3, ease: "easeOut" }}
              />
            </svg>
            Goal added
          </motion.span>
        )}
      </AnimatePresence>
    </p>
  );
}

function Option({ on, cue, children }: { on: boolean; cue?: string; children: ReactNode }) {
  return <span data-cue={cue} className={`border-b pb-0.5 transition-colors ${on ? "border-ink/60 font-medium" : "border-transparent text-ink-muted"}`}>{children}</span>;
}

function Reveal({ shown, className, children }: { shown: boolean; className: string; children: ReactNode }) {
  // Always takes its space, so the panel never changes height while it plays.
  return <motion.div initial={false} animate={{ opacity: shown ? 1 : 0, y: shown ? 0 : 4 }} className={className}>{children}</motion.div>;
}

const Caret = ({ on }: { on: boolean }) => <span className={`ml-px inline-block h-[1.1em] w-px translate-y-[0.2em] bg-ink ${on ? "" : "opacity-0"}`} />;
