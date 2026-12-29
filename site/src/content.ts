import { type Clip, CLIPS, CONTACT, CREDITS, DOWNLOAD_SHA256, DOWNLOAD_SIZE, HERO_CLIP, LOOKS_CLIP, PRICE, REQUIREMENTS, VERSION } from "./config";
import { stressContent } from "./stress";

const shipped = { hero: HERO_CLIP, clips: CLIPS, looks: LOOKS_CLIP as Clip | null, credits: CREDITS, version: VERSION, size: DOWNLOAD_SIZE, requirements: REQUIREMENTS, price: PRICE, sha256: DOWNLOAD_SHA256, contact: CONTACT };
export type Content = typeof shipped;

/** What the page renders: always config.ts in a build. In dev, ?data=worst|one|empty swaps in awkward data. */
export const content: Content = import.meta.env.DEV ? stressContent(shipped) : shipped;
