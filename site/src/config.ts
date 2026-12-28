// Everything you'll want to swap lives here.

/** Where the Download button points. Set VITE_DOWNLOAD_URL in Vercel to use an external link (for example the
 *  GitHub release asset once the repo is public). Unset, it serves site/public/Grain.zip from this site. */
export const DOWNLOAD_URL: string = import.meta.env.VITE_DOWNLOAD_URL || "/Grain.zip";

export const VERSION = "v1.0";
export const DOWNLOAD_SIZE = "28 MB";
export const REQUIREMENTS = "macOS 15.0+ (Apple Silicon & Intel)";

/** Screen recordings in public/demo/. A clip that isn't there yet shows a placeholder frame instead. */
export type Clip = { src: string; webm?: string; title: string; caption: string };

export const HERO_CLIP: Clip = {
  src: "/demo/hero.mp4",
  webm: "/demo/hero.webm",
  title: "Finishing a goal",
  caption: "Tick a goal and its charm drops into this month's jar.",
};

export const CLIPS: Clip[] = [
  { src: "/demo/finishes.mp4", title: "Desk finishes", caption: "Warm Oak, Dark Walnut, Matte Cedar and the felt mat." },
  { src: "/demo/seal.mp4", title: "Sealing the month", caption: "Cork it, shelve it, and look back any time." },
  { src: "/demo/onboarding.mp4", title: "The opening story", caption: "Why big resolutions fade, and small goals stick." },
];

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
    group: "Textures",
    items: [
      { name: "Curly Teddy Natural", by: "Rico Cilliers and colormass", url: "https://polyhaven.com/a/curly_teddy_natural", note: "CC0, the felt mat" },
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
