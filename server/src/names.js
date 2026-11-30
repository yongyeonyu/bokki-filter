// What a nickname or a registered look's name may be. The same rules, words and folding as the app's NameRules.swift, so the
// two agree on every case in Shared/tests/name-cases.json. This check is the one that counts.
import rules from "../../Shared/name-rules.json" with { type: "json" };

export const NICKNAME_LENGTH = [3, 16];
export const REGISTRATION_LENGTH = 20;

export const MESSAGES = {
  empty: "Type a name.",
  tooShort: "Use at least 3 characters.",
  tooLong: "That name is too long.",
  characters: "Use English letters, numbers, _ and . only.",
  start: "Start with a letter.",
  symbols: "_ and . can't be doubled or end the name.",
  reserved: "That name is reserved.",
  notAllowed: "That name isn't allowed.",
  taken: "That name is taken.",
};

const squeeze = (text) => text.replace(/(.)\1+/g, "$1");
// A letter said more times than the word has it still spells the word ("jerrrkoff", "gilipooollas"); one said fewer times does
// not ("cons" is not "coons"). Text and word are cut into runs of one letter; the word is found where its runs line up with
// the text's, each text run at least as long.
const runs = (text) => {
  const out = [];
  for (const ch of text) {
    const last = out[out.length - 1];
    if (last && last[0] === ch) last[1] += 1; else out.push([ch, 1]);
  }
  return out;
};
const stretchedAt = (text, word, at) => word.every(([c, k], j) => text[at + j][0] === c && text[at + j][1] >= k);
export const containsStretched = (text, word) => {
  for (let at = 0; at + word.length <= text.length; at += 1) if (stretchedAt(text, word, at)) return true;
  return false;
};
export const isStretched = (text, word) => text.length === word.length && stretchedAt(text, word, 0);
const anywhereRuns = rules.anywhere.map(runs);
const wholeRuns = rules.whole.map(runs);
// Squeezing a word with a double letter makes a shorter one ("coons" -> "cons") that sits in ordinary words; only words with
// no double letter are looked for in the squeezed name.
const anywhereSqueezed = rules.anywhere.filter((w) => squeeze(w) === w);
const wholeSqueezed = new Set(rules.whole.filter((w) => squeeze(w) === w));
const whole = new Set(rules.whole);
const allow = [...rules.allow].sort((a, b) => b.length - a.length);
const reservedWhole = new Set(rules.reservedWhole);
// The stretched spelling is looked for inside one token, never across a space: letters that meet at a word boundary
// ("Bamboo Observatory", "Beef Fennel") are not a stretched letter. A match inside an allowed word, itself stretched or not
// ("shiiitake", "therapisst"), is forgiven: the token squeezed, with the squeezed allowed words taken out, must still hold
// the squeezed word.
const hasStretched = (token) => {
  const tokenRuns = runs(token);
  let squeezed = squeeze(token);
  for (const word of allow) squeezed = squeezed.replaceAll(squeeze(word), "-");
  return anywhereRuns.some((w, i) => containsStretched(tokenRuns, w) && squeezed.includes(squeeze(rules.anywhere[i])));
};

/** Lower case, accents off, digits read as letters, cut into runs of a to z. */
export function fold(text) {
  let mapped = "";
  for (const ch of text.toLowerCase()) mapped += rules.fold[ch] ?? ch;
  const decomposed = mapped.normalize("NFKD").replace(/[\p{Mn}\p{Me}]/gu, "");
  const tokens = [];
  let current = "";
  // The fold list again, letter by letter: an accent on one of its letters (ǿ, ł̣) made a character that is not a key, and
  // only now is the accent off. The same as NameRules.swift.
  for (const ch of [...decomposed].flatMap((c) => [...(rules.fold[c] ?? c)])) {
    const letter = rules.leet[ch] ?? ch;
    if (/^[a-z]$/.test(letter)) current += letter;
    else if (current) { tokens.push(current); current = ""; }
  }
  if (current) tokens.push(current);
  return tokens;
}

export function isClean(text) {
  const tokens = fold(text);
  let joined = tokens.join("");
  let squeezed = squeeze(joined);
  for (const word of allow) {
    joined = joined.replaceAll(word, "-");
    squeezed = squeezed.replaceAll(squeeze(word), "-");
  }
  if (rules.anywhere.some((w) => joined.includes(w))) return false;
  if (tokens.some(hasStretched)) return false;
  if (anywhereSqueezed.some((w) => squeezed.includes(w))) return false;
  return !tokens.some((t) => whole.has(t) || wholeSqueezed.has(squeeze(t)) || wholeRuns.some((w) => isStretched(runs(t), w)));
}

export function isReserved(text) {
  const tokens = fold(text);
  const joined = tokens.join("");
  return rules.reservedAnywhere.some((w) => joined.includes(w)) || tokens.some((t) => reservedWhole.has(t));
}

/** Null when fine, or the problem's code (a key of MESSAGES). */
export function nicknameProblem(text) {
  if (typeof text !== "string" || text === "") return "empty";
  if (!/^[A-Za-z0-9_.]+$/.test(text)) return "characters";
  if (text.length < NICKNAME_LENGTH[0]) return "tooShort";
  if (text.length > NICKNAME_LENGTH[1]) return "tooLong";
  if (!/^[A-Za-z]/.test(text)) return "start";
  if (/[_.]$/.test(text) || /[_.]{2}/.test(text)) return "symbols";
  if (isReserved(text)) return "reserved";
  if (!isClean(text)) return "notAllowed";
  return null;
}

export const nicknameKey = (text) => text.toLowerCase();

export const tidied = (text) => text.split(" ").filter(Boolean).join(" ");

const segmenter = new Intl.Segmenter(undefined, { granularity: "grapheme" });

function isForbidden(ch) {
  if (/[\p{Cc}\p{Cf}\p{Co}\p{Cn}\p{Cs}\p{Zl}\p{Zp}]/u.test(ch)) return true;
  if (/\p{Zs}/u.test(ch)) return ch !== " ";
  if (/\p{Emoji_Presentation}/u.test(ch)) return true;
  if (/\p{Emoji}/u.test(ch) && ch.codePointAt(0) > 0x7f && /\p{So}/u.test(ch)) return true;
  const c = ch.codePointAt(0);
  return (c >= 0xfe00 && c <= 0xfe0f) || (c >= 0xe0000 && c <= 0xe007f);
}

export function registrationProblem(text) {
  if (typeof text !== "string") return "empty";
  const name = tidied(text);
  if (!name) return "empty";
  const graphemes = [...segmenter.segment(name)].map((s) => s.segment);
  if (graphemes.length > REGISTRATION_LENGTH) return "tooLong";
  for (const ch of name) if (isForbidden(ch)) return "characters";
  for (const g of graphemes) if ((g.match(/[\p{Mn}\p{Me}]/gu) ?? []).length > 2) return "characters";
  if (!isClean(name)) return "notAllowed";
  return null;
}
