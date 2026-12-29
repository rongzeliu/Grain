import { type Clip, CLIPS, CREDITS, DOWNLOAD_SIZE, HERO_CLIP, LOOKS_CLIP, REQUIREMENTS, VERSION } from "./config";
import { stressContent } from "./stress";

const shipped = { hero: HERO_CLIP, clips: CLIPS, looks: LOOKS_CLIP as Clip | null, credits: CREDITS, version: VERSION, size: DOWNLOAD_SIZE, requirements: REQUIREMENTS };
export type Content = typeof shipped;

/** What the page renders: always config.ts in a build. In dev, ?data=worst|one|empty swaps in awkward data. */
export const content: Content = import.meta.env.DEV ? stressContent(shipped) : shipped;
