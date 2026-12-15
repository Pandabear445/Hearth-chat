// Fixed test vectors for the word filter, made by RUNNING the web client's real public/js/wordfilter.js: the folding
// (fold), the words a text is read as (wordsOf), entries and lists (parseEntry, parseList) and the matcher
// (compile(list).find(text)) over a hand-written corpus (wordfilter.test.js's cases, disguises, scripts without spaces,
// costly texts) and seeded random strings weighted towards the characters the rules are about. cindrly-filter must
// give the same answers (crates/cindrly-filter/tests/vectors.rs).
//   node gen-filter.mjs           writes out/filter.json (commit it)
//   node gen-filter.mjs --check   CI: today's wordfilter.js gives the same answers
// find() is asked with the text as typed only: reading it "as shown" goes through markdown.js and comes with
// cindrly-render (M4 spec §6.7).
import { emit, HEARTH } from './lib/vec.mjs';

const W = await import(HEARTH + 'public/js/wordfilter.js');
const cp = (...n) => String.fromCodePoint(...n);

// A small seeded generator of its own (this file needs no crypto).
let state = 0x2545f491;
const rnd = () => {
  state ^= state << 13; state >>>= 0;
  state ^= state >>> 17;
  state ^= state << 5; state >>>= 0;
  return state / 0x100000000;
};
const pick = (a) => a[Math.floor(rnd() * a.length)];
const ALPHABET = [
  'a', 'c', 't', 'o', 'g', 'd', 'b', 'e', ' ', ' ', ' ', '.', '-', '*', ',', '\n', 'A', 'C', 'T', '1', '2',
  'с', 'а', 'о', 'р', 'т', 'н', 'д', 'ж', 'α', 'ο', 'λ', 'ς', 'Σ', 'é', '́', '̶', '​', '­', 'ß', 'ø',
  'ᴄ', 'ᴀ', 'ｃ', cp(0x1f152), cp(0x1f170), cp(0x1d41c), '猫', '咪', 'ไ', 'ม', '😀', '\u{fe0f}', '\u0000', '\t',
];
const randomText = (max) => Array.from({ length: 1 + Math.floor(rnd() * max) }, () => pick(ALPHABET)).join('');

const texts = [
  '', 'cat', 'Cat!', 'a CAT.', '(cat)', 'my cat, my rules', 'cat\nnext line', '"cat"', 'cat’s', 'category', 'concat',
  'bobcat', 'scatter', 'ca t', 'catcat', 'cat9', 'R2D2 is here', 'a bad apple', 'BAD   apple', 'bad, apple',
  'bad\napple', 'bad-apple', 'bad...apple!', 'bad red apple', 'apple bad', 'bad apples', 'badapple', 'bad', 'badly',
  'BADNESS', 'catfish', 'fish', 'cut', 'coat', 'ct', 'examples', 'example', 'ba', 'abad', 'fishy', 'cute', 'coats',
  'exa mple', 'big badly', 'big red badly', 'ｃａｔ', cp(0x1d41c, 0x1d41a, 0x1d42d), cp(0x24d2, 0x24d0, 0x24e3), 'CÂT',
  'ćàt', 'c̶a̶t̶', 'ć̂̃àt', 'c​at', 'c­at', 'c‍‍at', 'ᴄᴀᴛ', cp(0x1f152, 0x1f150, 0x1f163),
  cp(0x1f172, 0x1f170, 0x1f183), '🇨🇦', 'сat', 'cаt', 'сат', 'my сат is here', 'Закрой pot', 'но это', 'пидоp', 'c a t',
  'c.a.t', 'c-a-t', 'c  a  t', 'c\na\nt', 'c . a . t', 'caaat', 'caaaaaaat', 'caat', 'good', 'god', 'gooood', 'naïve',
  'NAÏVE', 'straße', 'strasse', 'øl', 'łódź', 'ΣΟΦΟΣ', 'σοφος', 'σοφοσ', '我的猫咪很好', '猫咪', 'ไม่ไป', 'ครับผม',
  'x'.repeat(300), 'a'.repeat(300) + 'cat', 'cat ' + 'b'.repeat(400) + ' cat', 'word '.repeat(200),
  '‮cat‬', 'c\u{e0063}at', 'c\u{fe0f}at', 'CİT', 'İstanbul', 'ﬁsh', 'ﬀ', 'Ⅻ', '½', '①②',
];
for (let i = 0; i < 400; i++) texts.push(randomText(i < 300 ? 24 : 120));

const entries = [
  '', ' ', '*', '**', 'a', 'ab', 'a*', '*a*', 'cat', 'Cat', ' cat ', 'c*t', 'cat*', '*cat', '*cat*', 'c**t', 'ex*ple*',
  'a*b*c*d*e', 'a*b*c*d*e*f', 'bad apple', 'big bad*', 'one two three four five', 'one two three four five six',
  'x'.repeat(60), 'x'.repeat(61), 'é'.repeat(60), '猫', '猫咪', 'ไม่', '!!', '...', 'c​at', 'cat‮', 'ca\tt',
  'c\na t', 'сat', 'сат', 'σοφος', 'ΣΟΦΟΣ', 'caaaat', 'good', 'naïve', 'straße', '½ off', 'r2d2', '42', '4 2',
  'ab * cd', 'a * b', '* cat', 'ｃａｔ', cp(0x1d41c, 0x1d41a, 0x1d42d), '🇨🇦🇨🇦', '😀😀',
];
for (let i = 0; i < 150; i++) entries.push(randomText(12));

const lists = [
  ['cat'], ['bad apple'], ['bad*', '*fish', 'c*t', 'ex*ple*'], ['big bad*'], ['cat', 'naive'], ['god'], ['caat'],
  ['кот', 'hot'], ['ho'], ['pot'], ['пидор'], ['猫咪'], ['ไม่'], ['r2d2'], ['sofos'], ['σοφος'], ['strasse'], ['ol'],
  ['c*t', 'cat'], ['cat', 'c*t'], ['dog', 'cat', 'bird'], ['a*b', 'b*a', '*ab*'], ['one two three four five'],
  ['x'.repeat(60)], ['a*a*a*a*b'], [], ['', '*', 'a'],
];
for (let i = 0; i < 60; i++) lists.push(Array.from({ length: 1 + Math.floor(rnd() * 6) }, () => randomText(8)));
// Costly: 200 * entries every word of a long text of near misses gets past the quick checks for.
const nearMiss = (n, len) => Array.from({ length: n }, (_, i) => 'a' + i.toString(8).replace(/./g, (d) => 'defghijk'[d]).padEnd(len, 'deg') + 'c').join(' ');
lists.push(Array.from({ length: 200 }, () => 'a*b*c'));
lists.push(Array.from({ length: 200 }, (_, i) => `a*b${'xyz'[i % 3]}*c`));

const find = [];
for (const list of lists) {
  const m = W.compile(list);
  const sample = list.length >= 200 ? [nearMiss(10, 60), nearMiss(40, 60), nearMiss(3, 400), 'abc ' + nearMiss(30, 60), 'cat']
    : texts.filter(() => rnd() < 0.06).concat(texts.slice(0, 6));
  for (const text of sample) find.push({ list, text, out: m.find(text) });
}

const listInputs = [
  '', 'cat\ndog', 'cat, dog', 'cat\nCat\nCAT', 'a\nab\n*\n', ' cat \n\n\ndog ', 'ｃａｔ\ncat',
  Array.from({ length: 205 }, (_, i) => `word${i}`).join('\n'), 'x'.repeat(200) + '\nok', 'c​at\ncat',
];
for (let i = 0; i < 40; i++) listInputs.push(Array.from({ length: 1 + Math.floor(rnd() * 8) }, () => randomText(10)).join(pick(['\n', ','])));

const vectors = {
  limits: W.LIMITS,
  tooCostly: W.TOO_COSTLY,
  fold: texts.map((text) => ({ text, out: W.fold(text) })),
  wordsOf: texts.map((text) => ({ text, out: W.wordsOf(text) })),
  parseEntry: entries.map((entry) => {
    const p = W.parseEntry(entry);
    return { entry, out: p.error ? { error: p.error } : { text: p.text, key: p.key } };
  }),
  parseList: listInputs.map((input) => ({ input, out: W.parseList(input) })),
  find,
};

await emit('filter', vectors, import.meta.url, { sources: ['public/js/wordfilter.js', 'public/js/markdown.js'] });
