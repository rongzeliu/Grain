// The app's vague-goal check and molds, for "Try it yourself". Mirrors GoalMolds.swift and GoalVaguenessDetector.swift;
// the words themselves are generated from there (molds.data.ts).
import { DATA } from "./molds.data.ts";

export type Mold = (typeof DATA.molds)[number];

const wordsOf = (text: string) => text.toLowerCase().split(/[^\p{L}\p{N}]+/u).filter(Boolean);
const has = (words: string[], phrases: string[]) => {
  const padded = ` ${words.join(" ")} `;
  return phrases.some((p) => padded.includes(` ${p} `));
};
const capitalized = (s: string) => s.slice(0, 1).toUpperCase() + s.slice(1);

const isErrand = (words: string[]) =>
  words.length > 1 && !has(words, ["pay attention"]) && (DATA.errandVerbs.includes(words[0]!) || DATA.errandPhrases.some((p) => `${words.join(" ")} `.startsWith(`${p} `)));

const isMeasured = (words: string[]) =>
  words.some((w) => /\p{N}/u.test(w) || DATA.numberWords.includes(w) || DATA.units.includes(w) || DATA.timeUnits.includes(w));

const isLengthOfTime = (text: string) =>
  wordsOf(text).some((w) => {
    const unit = w.replace(/^\p{N}+/u, "");
    return DATA.timeUnits.includes(unit) || (unit !== w && ["h", "m"].includes(unit));
  });

const byId = (id: string) => DATA.molds.find((m) => m.id === id)!;

function matching(text: string): Mold | undefined {
  const words = wordsOf(text);
  if (isErrand(words)) return undefined;
  if (words[0] === "read" || words[0] === "reading") return byId("reading");
  const match = DATA.molds.find((m) => has(words, m.keywords));
  return match ?? (has(words, ["learn to"]) ? undefined : DATA.molds.find((m) => has(words, m.looseKeywords)));
}

export const moldFor = (text: string): Mold => matching(text) ?? byId("custom");

export function isVague(text: string) {
  const words = wordsOf(text);
  const last = words.at(-1);
  if (!last || isMeasured(words)) return false;
  // "Call my parents more" is a wish, not an errand.
  if (isErrand(words)) return DATA.wishfulEndings.includes(last);
  if (has(words, DATA.broadPhrases)) return true;
  if (words.length > 1 && DATA.openEndedVerbs.includes(words[0]!)) return true;
  // The words that say something: "Go to the gym" is as bare as "Gym".
  const telling = words.filter((w) => !DATA.quietWords.includes(w));
  if (telling.length <= 1) return !DATA.oneWordChores.includes(last);
  if (DATA.bareGoals.includes(telling.join(" "))) return true;
  return (telling.length <= 3 && (!!matching(text) || has(words, DATA.bareActivities)));
}

/** The part of a broad goal worth carrying into the first question. */
export function subjectOf(mold: Mold, text: string) {
  if (mold.id === "custom") return "";
  if (mold.id === "movement") return DATA.movements.find((m) => has(wordsOf(text), m.keywords))?.action ?? "";
  const bare = (w: string) => w.replace(/^\p{P}+|\p{P}+$/gu, "");
  const words = text.split(/\s+/).filter(Boolean);
  const filler = (w: string) => !bare(w) || DATA.fillers.includes(bare(w).toLowerCase());
  while (words.length && filler(words[0]!)) words.shift();
  const kept = (w: string) => words.length > 1 && DATA.keptAtTheEnd.includes(w.toLowerCase());
  while (words.length && filler(words.at(-1)!) && !kept(words.at(-1)!)) words.pop();
  return bare(words.join(" "));
}

/** The concrete action, e.g. "Read 15 pages of Dune"; empty while there isn't enough to say. */
export function actionOf(mold: Mold, rawSubject: string, rawUnit: string) {
  const subject = rawSubject.trim(), unit = rawUnit.trim(), custom = mold.id === "custom";
  if (!unit) return custom ? capitalized(subject) : "";
  if (custom && !subject) return "";
  const template = isLengthOfTime(unit) ? (subject ? mold.timed : mold.timedAlone) : subject ? mold.counted : mold.countedAlone;
  return capitalized(template.replace(/\{(subject|unit)\}/g, (_, key) => (key === "unit" ? unit : subject)));
}

export function suggestionsFor(text: string) {
  const mold = moldFor(text), words = wordsOf(text);
  // Something to do that no list covers ("Improve my handwriting") is timed in its own words.
  if (mold.id === "custom" && words.length > 1 && ["practice", "practise", "improve", "play", "work"].includes(words[0]!)
    && !mold.rewords.slice(0, -1).some((r) => has(words, r.keywords))) {
    const base = capitalized(text.trim());
    return [`${base} for 10 min`, `${base} for 20 min`];
  }
  const match = mold.rewords.find((r) => !r.keywords.length || has(words, r.keywords));
  return match?.suggestions ?? mold.unitPicks.slice(0, 2).map((u) => actionOf(mold, subjectOf(mold, text), u));
}

/** For the middle of a sentence; "NASA" and "I" stay as they are. */
export const lowercasedFirst = (s: string) => (/^.\p{Ll}/u.test(s) ? s.slice(0, 1).toLowerCase() + s.slice(1) : s);
