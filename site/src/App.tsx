import { AnimatePresence, MotionConfig, motion } from "motion/react";
import { useEffect, useRef, useState, useSyncExternalStore, type CSSProperties, type ReactNode } from "react";
import recordings from "virtual:recordings";
import { Breakdown } from "./Breakdown";
import { DOWNLOAD_URL, type Clip, type Still } from "./config";
import { content } from "./content";
import { Looks } from "./Looks";
import { SETTLE } from "./physics";
import { StressSwitch } from "./stress";

const QUARANTINE_COMMAND = "xattr -cr /Applications/Grain.app";
const DATA_FOLDER = "~/Library/Containers/robinliu.Grain/Data/Library/Application Support/Grain";

/** One column for the whole page, so every section starts on the same line. */
const PAGE = "mx-auto w-full max-w-[1152px] px-6";
/** Which of the two the page offers is up to CSS, so the prerendered page is right before any script runs. */
const ON_TOUCH = "not-pointer-coarse:hidden";
const OFF_TOUCH = "pointer-coarse:hidden";
const REDUCED_MOTION = "(prefers-reduced-motion: reduce)";
const PRIMARY =
  "press inline-flex items-center gap-3 rounded-[10px] bg-forest px-5 py-3 text-base font-medium text-parchment hover:bg-forest-deep";
const LINK = "underline decoration-ink/30 underline-offset-4 transition-colors hover:text-ink hover:decoration-ink";

export default function App() {
  return (
    <MotionConfig reducedMotion="user" transition={SETTLE}>
      <Header />
      <main>
        <Hero />
        <Rhythm />
        <Install />
        <Questions />
        <Privacy />
        <Security />
        <Credits />
      </main>
      <Footer />
      {import.meta.env.DEV && <StressSwitch />}
    </MotionConfig>
  );
}

function Header() {
  const scrolled = useScrolledPast(8);
  const send = useSendToMac();
  return (
    <header
      className={`sticky top-0 z-40 border-b transition-colors duration-200 ${
        scrolled ? "border-line bg-parchment" : "border-transparent"
      }`}
    >
      <div className={`${PAGE} flex items-center justify-between gap-4 py-2`}>
        <a href="#" className="flex items-center gap-2 py-2">
          <img src="/icon-72.webp" alt="" width={36} height={36} className="-ml-1 size-9 shrink-0" />
          <span className="text-lg font-medium">Grain</span>
        </a>
        <nav className="flex items-center gap-4 text-sm text-ink-soft sm:gap-6">
          <a href="#features" className="py-3 transition-colors hover:text-ink max-[374px]:hidden">Features</a>
          <a href="#contact" className="py-3 transition-colors hover:text-ink">Help</a>
          <button type="button" onClick={send.run} className={`press py-3 font-medium text-forest ${ON_TOUCH}`}>
            <span aria-live="polite">{send.copied ? "Copied" : "Share"}</span>
          </button>
          <a href={DOWNLOAD_URL} download className={`press py-3 font-medium text-forest hover:text-forest-deep ${OFF_TOUCH}`}>Download</a>
        </nav>
      </div>
    </header>
  );
}

function Hero() {
  const { hero, version, size, requirements, price } = content;
  const send = useSendToMac();
  return (
    <section className={`${PAGE} pt-10 pb-20 sm:pt-14 lg:pb-28`}>
      <div className="grid gap-8 lg:grid-cols-[minmax(0,1fr)_minmax(0,24rem)] lg:items-end lg:gap-16">
        <div>
          <h1 className="max-w-[13em] text-5xl sm:text-6xl">
            A glass jar for the goals you actually keep
          </h1>
          <p className="mt-5 max-w-[41rem] text-lg text-ink-soft">
            Grain is a goal tracker for your Mac. It turns vague goals into something you can finish. Every time
            you do, a small charm drops into a glass jar on your desk. At the end of the month you seal the jar and put it on the shelf.
          </p>
        </div>
        <div className="flex flex-col items-start gap-3 text-sm text-ink-soft">
          <button type="button" onClick={send.run} className={`${PRIMARY} ${ON_TOUCH}`}>
            <ShareIcon />
            <span aria-live="polite">{send.copied ? "Link copied" : "Send to your Mac"}</span>
          </button>
          <a href={DOWNLOAD_URL} download className={`${PRIMARY} ${OFF_TOUCH}`}>
            <DownloadIcon />
            Download for Mac
          </a>
          <p className={ON_TOUCH}>
            {price}. Requires a Mac with {requirements}. You can also{" "}
            <a href={DOWNLOAD_URL} download className={LINK}>download the {size} zip</a> here.
          </p>
          <p className={OFF_TOUCH}>
            {price}. Version {version}, {size}. Requires {requirements}.{" "}
            <a href="#install" className={`${LINK} whitespace-nowrap`}>How to install</a>
          </p>
        </div>
      </div>
      <figure className="mt-10 sm:mt-12">
        <Frame clip={hero} eager playable sizes="(min-width: 1152px) 1104px, calc(100vw - 48px)" />
        <figcaption className="mt-4 text-sm text-ink-soft">{hero.caption}</figcaption>
      </figure>
    </section>
  );
}

/** Sealing the month and reviewing it, side by side at the same height: each column is as wide as its picture's shape. */
function Rhythm() {
  const { breakdown, clips, looks, corner } = content;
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
      <Breakdown copy={breakdown} reducedMotion={reducedMotion} />
      {clips.length > 0 && (
        <div className="grid grid-cols-[minmax(0,1fr)] gap-x-8 gap-y-16 lg:grid-cols-(--columns)" style={{ "--columns": columns } as CSSProperties}>
          {clips.map((clip) => {
            const tall = clip.still.height > clip.still.width;
            const layout = tall
              ? "grid grid-cols-[minmax(0,1fr)] gap-6 sm:max-lg:grid-cols-[minmax(0,360px)_minmax(0,1fr)] sm:max-lg:items-center sm:max-lg:gap-8 lg:content-start"
              : "grid grid-cols-[minmax(0,1fr)] content-start gap-6";
            const frame = <Frame clip={clip} sizes={tall ? "(min-width: 640px) 480px, calc(100vw - 48px)" : "(min-width: 1152px) 643px, calc(100vw - 48px)"} />;
            return (
              <figure key={clip.video} className={layout}>
                <div className={tall ? "w-full sm:max-lg:max-w-[360px]" : undefined}>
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
                  <h2 className="text-2xl wrap-anywhere">{clip.title}</h2>
                  <p className="mt-2 text-balance text-ink-soft">{clip.caption}</p>
                </figcaption>
              </figure>
            );
          })}
          {looks && (
            // Its own row on the same columns: looks under the first picture, words under the second.
            <Looks
              looks={looks}
              className="grid grid-cols-[minmax(0,1fr)] content-start gap-6 lg:col-span-full lg:mt-4 lg:grid-cols-subgrid lg:items-center lg:gap-x-8"
            />
          )}
          {corner && (
            // The other way round: words under the first picture, the small window at the page's right edge.
            <figure className="grid grid-cols-[minmax(0,1fr)] content-start gap-6 lg:col-span-full lg:mt-4 lg:grid-cols-subgrid lg:items-center lg:gap-x-8">
              <div className="w-full max-w-[360px] lg:order-2 lg:justify-self-end">
                <Frame clip={corner} playable sizes="360px" />
              </div>
              <figcaption className="max-w-[34rem]">
                <h2 className="text-2xl wrap-anywhere">{corner.title}</h2>
                <p className="mt-2 text-balance text-ink-soft">{corner.caption}</p>
              </figcaption>
            </figure>
          )}
        </div>
      )}
      <Lightbox clip={open} onClose={() => setOpen(null)} />
      <div className={`border-t border-line pt-12 ${clips.length > 0 ? "mt-20 lg:mt-24" : ""}`}>
        <p className="max-w-[44rem] text-xl text-balance">
          Grain has no account, no analytics, and no tracking.{" "}
          <span className="text-ink-soft">Your goals and jars live in a single file on your Mac, and the hints about vague goals are worked out there too.</span>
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
              <Frame clip={clip} eager playable sizes="1100px" />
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
      <div className="grid gap-x-16 gap-y-10 border-t border-line pt-12 lg:grid-cols-[minmax(0,22rem)_minmax(0,1fr)] lg:items-baseline">
        <div>
          <h2 className="text-3xl">Installing on macOS</h2>
          <p className="mt-3 max-w-[34rem] text-balance text-ink-soft">
            Grain isn’t notarized by Apple yet, so macOS blocks it the first time. You only need to do this once.{" "}
            <a href="#security" className={`${LINK} whitespace-nowrap`}>Is this safe?</a>
          </p>
        </div>
        <ol className="space-y-8">
          <Step n={1}>
            <a href={DOWNLOAD_URL} download className={LINK}>Download Grain.zip</a>, unzip it and drag <Code>Grain.app</Code> into your Applications folder.
          </Step>
          <Step n={2}>
            Open Terminal and run:
            <CommandLine command={QUARANTINE_COMMAND} />
            <span className="mt-3 block text-sm text-ink-soft">
              Or open Grain once, then go to System Settings &gt; Privacy &amp; Security and click Open Anyway.
            </span>
          </Step>
        </ol>
      </div>
    </section>
  );
}

function Questions() {
  const { contact, version } = content;
  return (
    <section id="contact" className={`${PAGE} pb-20 lg:pb-28`}>
      <div className="grid gap-x-16 gap-y-10 border-t border-line pt-12 lg:grid-cols-[minmax(0,22rem)_minmax(0,1fr)] lg:items-baseline">
        <h2 className="text-3xl">Questions and contact</h2>
        <dl className="space-y-8">
          <Question ask="Found a bug, or have a question?">
            Post on <Out href={contact.issues}>GitHub Issues</Out>, or email{" "}
            <a href={`mailto:${contact.email}`} className={`${LINK} wrap-anywhere`}>{contact.email}</a>.
          </Question>
          <Question ask="Is there an iPhone version?">No. Grain is only for the Mac, and it doesn’t sync between Macs.</Question>
          <Question ask="How do I update?">
            Choose <Code>Check for Updates…</Code> in the Grain menu. Versions 1.2 and earlier can’t update themselves, so{" "}
            <a href={DOWNLOAD_URL} download className={LINK}>download Grain {version}</a> and replace the old app once. Your jars stay either way,
            because they’re stored separately.
          </Question>
          <Question ask="How do I back up my jars?">
            In the Finder, choose Go &gt; Go to Folder and paste this path. Then copy the file named <Code>state.json</Code>.
            <CommandLine command={DATA_FOLDER} />
          </Question>
        </dl>
      </div>
    </section>
  );
}

function Question({ ask, children }: { ask: string; children: ReactNode }) {
  return (
    <div>
      <dt className="font-semibold">{ask}</dt>
      <dd className="mt-1 text-ink-soft">{children}</dd>
    </div>
  );
}

function Out({ href, children }: { href: string; children: ReactNode }) {
  return (
    <a href={href} target="_blank" rel="noreferrer" className={LINK}>{children}</a>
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
            className="flex w-full items-center justify-between gap-4 py-5 text-left font-semibold"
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
  const { contact, version } = content;
  return (
    <Panel id="privacy" title="Privacy">
      <dl className="grid gap-8 text-sm md:grid-cols-3">
        <div>
          <dt className="font-semibold">No data collection</dt>
          <dd className="mt-2 text-ink-soft">Grain has no accounts, no analytics, no telemetry and no third-party tracking.</dd>
        </div>
        <div>
          <dt className="font-semibold">Stored locally</dt>
          <dd className="mt-2 text-ink-soft">
            Your goals, weekly progress and sealed jars are saved on your Mac, in <Code>state.json</Code> inside Grain’s app sandbox container.
            They never leave your device. Spotting a vague goal is simple word matching inside the app, with no AI service involved.
          </dd>
        </div>
        <div>
          <dt className="font-semibold">Updates and this website</dt>
          <dd className="mt-2 text-ink-soft">
            Grain only goes online to look for updates, and asks before it does so on its own. It reads a list of versions from this site and
            downloads from GitHub, sending its version number but nothing about your goals. This site collects no personal information and sets
            no tracking cookies. Its host, Vercel, processes IP addresses to deliver it. If you email me, I only use your address to reply.
          </dd>
        </div>
      </dl>
      <p className="mt-8 text-sm text-ink-muted">
        Applies to Grain {version}. Effective December 2026. Questions? Email Robin Liu at{" "}
        <a href={`mailto:${contact.email}`} className={`${LINK} wrap-anywhere`}>{contact.email}</a>.
      </p>
    </Panel>
  );
}

function Security() {
  const { contact, sha256 } = content;
  return (
    <Panel id="security" title="Security">
      <dl className="grid gap-8 text-sm md:grid-cols-3">
        <div>
          <dt className="font-semibold">Why macOS warns you</dt>
          <dd className="mt-2 text-ink-soft">
            Grain isn’t notarized, which means Apple hasn’t scanned it for malware. The Terminal command removes the “downloaded from the
            internet” mark from Grain and changes nothing else on your Mac.
          </dd>
        </div>
        <div>
          <dt className="font-semibold">What Grain can reach</dt>
          <dd className="mt-2 text-ink-soft">
            Grain runs in Apple’s app sandbox, so macOS keeps it out of your documents, photos and other personal files. You can read{" "}
            <Out href={contact.source}>its source code on GitHub</Out>.
          </dd>
        </div>
        <div>
          <dt className="font-semibold">Report a security problem</dt>
          <dd className="mt-2 text-ink-soft">
            Use <Out href={contact.securityReport}>GitHub’s private report form</Out>, or email{" "}
            <a href={`mailto:${contact.email}`} className={`${LINK} wrap-anywhere`}>{contact.email}</a>. Please don’t post it as a public
            issue.
          </dd>
        </div>
      </dl>
      <div className="mt-8 max-w-[44rem] text-sm">
        <h3 className="font-semibold">Check your download</h3>
        <p className="mt-2 text-ink-soft">Run this in Terminal:</p>
        <CommandLine command="shasum -a 256 ~/Downloads/Grain.zip" />
        <p className="mt-3 text-ink-soft">
          It should print <code className="font-mono text-[0.9em] break-all select-all">{sha256}</code>
        </p>
      </div>
    </Panel>
  );
}

function Credits() {
  const { credits } = content;
  if (credits.length === 0) return null;
  return (
    <Panel id="credits" title="Credits">
      <p className="text-sm text-ink-soft">
        Grain’s approach to goal setting is inspired by the Harada Method, created by Takashi Harada. The app is made with these generously
        shared assets. Thank you to their creators.
      </p>
      <div className="mt-6 grid gap-8 md:grid-cols-3">
        {credits.map((g) => (
          <div key={g.group} className="min-w-0">
            <h3 className="text-sm font-semibold">{g.group}</h3>
            <ul className="mt-3 space-y-2 text-sm">
              {g.items.map((c) => (
                <li key={c.name} className="wrap-anywhere">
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
          Grain {version} for {requirements}
        </span>
        <span className="flex flex-wrap items-center gap-x-6">
          <a href="#contact" className="py-2 transition-colors hover:text-ink">Contact</a>
          <a href="#privacy" className="py-2 transition-colors hover:text-ink">Privacy</a>
          <a href="#security" className="py-2 transition-colors hover:text-ink">Security</a>
          {credits.length > 0 && <a href="#credits" className="py-2 transition-colors hover:text-ink">Credits</a>}
          <span>© 2026 Robin Liu</span>
        </span>
      </div>
    </footer>
  );
}

/** The clip's recordings that exist, smallest first: a browser takes the first it can play. */
const sourcesOf = (clip: Clip) =>
  [
    { src: clip.webm, type: 'video/webm; codecs="av01.0.09M.10"' },
    { src: clip.hevc, type: 'video/mp4; codecs="hvc1.1.6.L123.B0"' },
    { src: clip.video, type: "video/mp4" },
  ].filter(({ src }) => src && recordings.includes(src));
const hasRecording = (clip: Clip) => sourcesOf(clip).length > 0;
/** The picture's shape, which on a phone is that of its closer crop. Goes with `shape`. */
const ASPECT = "w-full aspect-(--narrow) sm:aspect-(--wide)";
const shape = (clip: Clip) => {
  const still: Pick<Still, "width" | "height" | "narrow"> = { ...clip.still, ...(hasRecording(clip) && clip.recorded) };
  const narrow = still.narrow ?? still;
  return { "--narrow": `${narrow.width} / ${narrow.height}`, "--wide": `${still.width} / ${still.height}` } as CSSProperties;
};

/** The app's window: its recording if public/demo has one, otherwise its screenshot. */
function Frame({ clip, sizes, eager = false, playable = false }: { clip: Clip; sizes: string; eager?: boolean; playable?: boolean }) {
  const { still } = clip;
  const [broken, setBroken] = useState(false);
  const [missing, setMissing] = useState(false);
  const reducedMotion = useMedia(REDUCED_MOTION);
  // Phones refuse to autoplay in Low Power Mode; then the frame offers a play button instead.
  const [blocked, setBlocked] = useState(false);
  const video = useRef<HTMLVideoElement>(null);
  const play = () => {
    video.current?.play().catch((e: DOMException) => e.name === "NotAllowedError" && setBlocked(true));
  };
  useEffect(() => {
    const el = video.current;
    if (!el || reducedMotion) return;
    // Plays only while on screen.
    const seen = new IntersectionObserver(([entry]) => (entry?.isIntersecting ? play() : el.pause()));
    seen.observe(el);
    // Nothing is fetched until the clip is about to scroll in.
    const near = new IntersectionObserver(([entry]) => {
      if (!entry?.isIntersecting) return;
      el.preload = "auto";
      near.disconnect();
    }, { rootMargin: "400px 0px" });
    near.observe(el);
    return () => {
      seen.disconnect();
      near.disconnect();
    };
  }, [reducedMotion, broken]);
  return (
    <div className={`relative overflow-hidden rounded-xl bg-fold shadow-window ${ASPECT}`} style={shape(clip)}>
      {hasRecording(clip) && !broken ? (
        <>
        {/* The first frame, as an ordinary picture under the video: unlike a poster, it can load lazily and come in sizes. */}
        <img
          src={clip.poster ?? still.src}
          srcSet={clip.posterSet}
          sizes={sizes}
          alt=""
          loading={eager ? "eager" : "lazy"}
          fetchPriority={eager ? "high" : "auto"}
          decoding="async"
          draggable={false}
          className="absolute inset-0 size-full object-cover object-left"
        />
        <video
          ref={video}
          className="absolute inset-0 size-full object-cover object-left"
          onPlaying={() => setBlocked(false)}
          controls={reducedMotion}
          muted
          loop
          playsInline
          preload="none"
          // With controls, an unloaded video is a grey box, which would hide the picture.
          poster={reducedMotion ? (clip.poster ?? still.src) : undefined}
          aria-label={still.alt}
          onError={() => setBroken(true)}
        >
          {sourcesOf(clip).map(({ src, type }) => <source key={src} src={src} type={type} />)}
        </video>
        </>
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
      {blocked && !broken && !reducedMotion && (
        // A card is already a button that opens the lightbox, so there it's only a picture of one.
        playable ? (
          <button type="button" aria-label={`Play: ${clip.title}`} onClick={play} className="absolute inset-0 grid place-content-center">
            <PlayIcon />
          </button>
        ) : (
          <span className="absolute inset-0 grid place-content-center"><PlayIcon /></span>
        )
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
    () => false,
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
    () => false,
  );
}

function Step({ n, children }: { n: number; children: ReactNode }) {
  return (
    <li className="flex items-baseline gap-4">
      <span aria-hidden className="w-6 shrink-0 font-display text-2xl text-ink-muted tabular-nums">{n}</span>
      <div className="min-w-0 flex-1">{children}</div>
    </li>
  );
}

function Code({ children }: { children: ReactNode }) {
  return <code className="rounded bg-ink/5 px-1 py-0.5 font-mono text-[0.9em]">{children}</code>;
}

function useCopy(text: string) {
  const [copied, setCopied] = useState(false);
  const timer = useRef(0);
  useEffect(() => () => clearTimeout(timer.current), []);
  const copy = async () => {
    try {
      await navigator.clipboard.writeText(text);
      setCopied(true);
      clearTimeout(timer.current);
      timer.current = window.setTimeout(() => setCopied(false), 1600);
    } catch {
      /* Clipboard unavailable: what's being copied is on the page anyway. */
    }
  };
  return { copied, copy };
}

/** Grain can't run on a phone, so there the page offers itself: the share sheet, or its link on the clipboard. */
function useSendToMac() {
  const url = import.meta.env.SSR ? "" : `${location.origin}/`;
  const { copied, copy } = useCopy(url);
  const run = async () => {
    if (!navigator.share) return copy();
    try {
      await navigator.share({ title: "Grain, a goal tracker for Mac", url });
    } catch (e) {
      // Closing the share sheet is not a failure.
      if ((e as DOMException).name !== "AbortError") await copy();
    }
  };
  return { copied, run };
}

function CommandLine({ command }: { command: string }) {
  const { copied, copy } = useCopy(command);
  return (
    <div className="mt-3 flex flex-wrap items-center justify-between gap-x-2 rounded-[10px] bg-ink py-1.5 pr-1.5 pl-4 text-sm text-parchment">
      {/* Wraps at its space on a phone, and keeps room for the whole path: Copy drops below it if it must. */}
      <code className="min-w-0 flex-[1_1_23ch] py-1.5 font-mono text-[0.8125rem] leading-6 wrap-anywhere select-all">{command}</code>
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

function ShareIcon() {
  return (
    <svg viewBox="0 0 20 20" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" className="size-[18px] shrink-0" aria-hidden>
      <path d="M10 12V2.5m0 0L7 5.5m3-3 3 3M6 8.5H4.5v9h11v-9H14" />
    </svg>
  );
}

function PlayIcon() {
  return (
    <span className="grid size-16 place-content-center rounded-full bg-parchment/90 text-ink shadow-window">
      <svg viewBox="0 0 20 20" fill="currentColor" className="size-7 translate-x-0.5" aria-hidden>
        <path d="M5 3.5v13l11-6.5z" />
      </svg>
    </span>
  );
}

function DownloadIcon() {
  return (
    <svg viewBox="0 0 20 20" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" className="size-[18px] shrink-0" aria-hidden>
      <path d="M10 3v10m0 0-4-4m4 4 4-4M4 16h12" />
    </svg>
  );
}
