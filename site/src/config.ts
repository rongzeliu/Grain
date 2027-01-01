// Everything you'll want to swap lives here.

/** Where the Download button points. Set VITE_DOWNLOAD_URL in Vercel to use an external link (for example the
 *  GitHub release asset once the repo is public). Unset, it serves site/public/Grain.zip from this site. */
export const DOWNLOAD_URL: string = import.meta.env.VITE_DOWNLOAD_URL || "/Grain.zip";

export const VERSION = "1.3.1";
export const DOWNLOAD_SIZE = "30\u00a0MB";
export const REQUIREMENTS = "macOS\u00a015 or later (Apple\u00a0silicon or Intel)";
export const PRICE = "Free";
/** Of Grain.zip, as `shasum -a 256` prints it. Update it with every release. */
export const DOWNLOAD_SHA256 = "1c3923553f518cfef57d05f884b62ffd76b393bb9fdd42d39a7fc867b386e7b2";

export const CONTACT = {
  email: "rongzeliu00@gmail.com",
  source: "https://github.com/rongzeliu/Grain",
  issues: "https://github.com/rongzeliu/Grain/issues",
  releases: "https://github.com/rongzeliu/Grain/releases",
  /** Needs private vulnerability reporting turned on in the repo's settings. */
  securityReport: "https://github.com/rongzeliu/Grain/security/advisories/new",
};

/** A screenshot in public/screenshots/ (2x pixels; width and height are in CSS pixels). */
export type Still = {
  src: string;
  /** WebP versions, as a srcset. */
  webp: string;
  width: number;
  height: number;
  alt: string;
  /** A closer crop for phones, where the whole window would be too small to read. */
  narrow?: { webp: string; width: number; height: number };
};

/** One moment of the app: a screenshot, replaced by a recording as soon as `video` exists in public/demo/. */
export type Clip = {
  video: string;
  /** Smaller versions of `video`, for browsers that can play them: AV1, then HEVC (Safari on Macs without AV1). */
  webm?: string;
  hevc?: string;
  /** The recording's first frame, shown until it plays. */
  poster?: string;
  /** Its sizes, as a srcset. */
  posterSet?: string;
  title: string;
  caption: string;
  still: Still;
  /** The recording's own shape, when it differs from the screenshot's, so the frame never cuts its edges off. */
  recorded?: { width: number; height: number };
};

export const HERO_CLIP: Clip = {
  video: "/demo/hero.mp4",
  webm: "/demo/hero.webm",
  poster: "/demo/hero-poster.webp",
  posterSet: "/demo/hero-poster-800.webp 800w, /demo/hero-poster-1100.webp 1100w, /demo/hero-poster.webp 1600w",
  title: "Finishing a goal",
  caption: "Tick a goal and its charm drops into this month’s jar",
  still: {
    src: "/screenshots/hero-desk.png",
    webp: "/screenshots/hero-desk-1100.webp 1100w, /screenshots/hero-desk.webp 2200w",
    width: 1100,
    height: 728,
    alt: "Grain’s desk view: today’s goals in the sidebar, a glass jar partly filled with small charms, and three sealed jars on the shelf",
    narrow: { webp: "/screenshots/hero-desk-narrow.webp", width: 812, height: 728 },
  },
  recorded: { width: 1100, height: 728 },
};

/** The played example beside these steps is in Breakdown.tsx; there are always four. */
export type Breakdown = { title: string; steps: string[] };

export const BREAKDOWN: Breakdown = {
  title: "Turn a vague goal into a small step",
  steps: ["Start with something vague", "Say what one session is", "Choose how often", "Tick it off"],
};

export const CLIPS: Clip[] = [
  {
    video: "/demo/seal.mp4",
    webm: "/demo/seal.webm",
    hevc: "/demo/seal-hevc.mp4",
    poster: "/demo/seal-poster.webp",
    posterSet: "/demo/seal-poster-800.webp 800w, /demo/seal-poster-1100.webp 1100w, /demo/seal-poster.webp 1600w",
    title: "A jar for every month",
    caption: "When the month ends, seal the jar and it joins the shelf. Click it anytime to look back at what you did.",
    still: {
      src: "/screenshots/sealed-shelf.png",
      webp: "/screenshots/sealed-shelf-1100.webp 1100w, /screenshots/sealed-shelf.webp 2200w",
      width: 1100,
      height: 728,
      alt: "Grain’s shelf view: sealed jars for September, October and November, with November open to show 42 tasks by category",
      narrow: { webp: "/screenshots/sealed-shelf-narrow.webp", width: 672, height: 448 },
    },
  },
  {
    video: "/demo/review.mp4",
    webm: "/demo/review.webm",
    poster: "/demo/review-poster.webp",
    title: "Goals that adjust to you",
    caption: "A new month starts with how each goal went. If one kept slipping, Grain suggests a smaller version, because slow progress is better than none.",
    still: {
      src: "/screenshots/month-review.png",
      webp: "/screenshots/month-review.webp 960w",
      width: 480,
      height: 484,
      alt: "Grain’s review, How December went: 27 of 40 planned sessions done. Run 3 km was done 5 of 12 times, with a suggestion to try 2 times a week or run 2 km.",
    },
  },
];

/** One look of the desk, with the names the shop uses. All are shot from the same spot. */
export type Look = { name: string; src: string; srcSet: string; alt: string };
export type Looks = { title: string; caption: string; items: Look[] };

/** Sits in its own row under CLIPS, with its words beside it. */
export const LOOKS: Looks = {
  title: "A cozy desk in every season",
  caption: "The window follows the time of year. Finishing goals earns coins for new desks, jars and views.",
  items: [
    {
      name: "Warm Oak, Golden Summer",
      src: "/looks/oak-summer.webp",
      srcSet: "/looks/oak-summer-1100.webp 1100w, /looks/oak-summer.webp 2200w",
      alt: "Grain’s desk in light oak, with a green summer garden outside the window",
    },
    {
      name: "Dark Walnut, Crisp Autumn",
      src: "/looks/walnut-autumn.webp",
      srcSet: "/looks/walnut-autumn-1100.webp 1100w, /looks/walnut-autumn.webp 2200w",
      alt: "The same desk in dark walnut, with an orange autumn tree outside",
    },
    {
      name: "Matte Cedar, Winter Snow",
      src: "/looks/cedar-winter.webp",
      srcSet: "/looks/cedar-winter-1100.webp 1100w, /looks/cedar-winter.webp 2200w",
      alt: "The same desk in red cedar, with snow and a lit tree outside",
    },
    {
      name: "Forest Felt Mat, Spring Rain",
      src: "/looks/felt-spring.webp",
      srcSet: "/looks/felt-spring-1100.webp 1100w, /looks/felt-spring.webp 2200w",
      alt: "The same desk with a green felt mat under the jar, and a pink blossoming tree outside",
    },
  ],
};

/** The last feature row: a small picture, with its words on the other side from LOOKS. */
export const CORNER: Clip = {
  video: "/demo/small.mp4",
  webm: "/demo/small.webm",
  poster: "/demo/small-poster.webp",
  title: "Leave it open in a corner",
  caption: "Shrink Grain to the jar and your next goal. It stays out of the way while you work, and ticking a goal off takes one click.",
  still: {
    src: "/screenshots/small-window.png",
    webp: "/screenshots/small-window.webp 720w",
    width: 360,
    height: 400,
    alt: "Grain’s small window: the month’s jar half full of charms, and under it one goal, Run 3 km, with 1 of 6 done today",
  },
};

/** Mirrors CREDITS.md and the in-app Grain > Credits. */
export const CREDITS: { group: string; items: { name: string; by?: string; url?: string; note?: string }[] }[] = [
  {
    group: "3D models",
    items: [
      { name: "Dumbbells", by: "IBRA", url: "https://skfb.ly/6WW6w", note: "CC BY 4.0" },
      { name: "Mini Piano", by: "ElOsitoAzul", url: "https://skfb.ly/ovtB9", note: "CC BY 4.0" },
      { name: "Dining Room Furniture - With Materials", by: "ATD-London", url: "https://skfb.ly/6RHpK", note: "CC BY 4.0, table baked into the desk" },
      { name: "Old Books Stack / Spell Books - Low Poly", by: "wallstreetgoat", url: "https://skfb.ly/pQICJ", note: "CC BY 4.0" },
      { name: "Simple Claude Code Mascot - Clawd", by: "akmiller01", note: "CC BY 4.0, converted to USDZ" },
      { name: "Bird", note: "Original model made for Grain" },
    ],
  },
  {
    group: "Textures (Poly Haven)",
    items: [
      { name: "Beige Wall 001", by: "Dimitrios Savva and Rico Cilliers", url: "https://polyhaven.com/a/beige_wall_001", note: "CC0, the walls" },
      { name: "Chinese Cedar Bark", by: "Charlotte Baglioni", url: "https://polyhaven.com/a/chinese_cedar_bark", note: "CC0, the coaster’s rim" },
      { name: "Curly Teddy Natural", by: "Rico Cilliers and colormass", url: "https://polyhaven.com/a/curly_teddy_natural", note: "CC0, the felt mat" },
      { name: "Oak Veneer 04", by: "Jenelle van Heerden", url: "https://polyhaven.com/a/oak_veneer_04", note: "CC0, the desk, shelves and window" },
    ],
  },
  {
    group: "Sounds (Pixabay)",
    items: [
      { name: "Click", url: "https://pixabay.com/sound-effects/film-special-effects-click-345983/" },
      { name: "Thwop", url: "https://pixabay.com/sound-effects/film-special-effects-thwop-91757/" },
      { name: "Short Success Sound – Glockenspiel Treasure Video Game", url: "https://pixabay.com/de/sound-effects/film-spezialeffekte-short-success-sound-glockenspiel-treasure-video-game-6346/" },
      { name: "Bubble Pop" },
      { name: "Tink and Thud", by: "freesound_community" },
      { name: "Poof", by: "freesound_community" },
      { name: "Coin", by: "freesound_gamestudio" },
      { name: "Writing with Pencil", by: "Sarthak Raj", url: "https://pixabay.com/sound-effects/film-special-effects-writing-with-pencil-290381/" },
      { name: "Book Foley Finger Slide 1", by: "floraphonic", url: "https://pixabay.com/sound-effects/film-special-effects-book-foley-finger-slide-1-186130/" },
      { name: "Air Whoosh", by: "Advik Singh (Scratchonix)", url: "https://pixabay.com/sound-effects/film-special-effects-air-whoosh-380651/" },
    ],
  },
];
