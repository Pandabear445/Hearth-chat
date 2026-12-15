// Vectors for cindrly-render (M4 spec §6.8), made by RUNNING the web client's own markdown.js, linkpreview.js,
// attachments.js, disappear.js and binding.js (and secure.js's cleanPoll, cut out of the file):
//   node gen-render.mjs           writes out/render.json (commit it)
//   node gen-render.mjs --check   CI: today's JavaScript gives the same answers
//
// Inputs: every string literal in the web client's own tests of those files, a hand-written edge corpus, and 2000
// seeded random strings from an alphabet weighted towards the special characters. Resolvers (custom emoji, roles,
// channels) are fixed maps written into the file, and Intl and Date.now are fixed stand-ins, so the output does not
// depend on the machine's time zone, language or clock; the Rust test uses the same maps and stand-ins.
//
// Each render case also records `dom`: markdown.js's HTML as Chromium parses and writes it back (innerHTML). Overlapping
// formatting makes HTML whose tree is not the string's nesting, and the tree is what a reader sees, so cindrly-render's
// tree is compared with that. Chromium comes from Playwright when it is installed; without it, --check keeps the
// committed `dom` values (they depend on the HTML only, which is checked).
import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';
import { HEARTH, emit, CHECK, OUT } from './lib/vec.mjs';

const NOW = 1_800_000_000_000;
Date.now = () => NOW;
// formatStamp's Intl, as plain strings the Rust test writes the same way.
const RealIntl = globalThis.Intl;
globalThis.Intl = {
  ...RealIntl,
  DateTimeFormat: class {
    constructor(_l, o) { this.o = o; }
    format(d) { return `D[${Object.entries(this.o).map(([k, v]) => `${k}=${v}`).join(',')}]${d.getTime()}`; }
  },
  RelativeTimeFormat: class {
    format(v, u) { return `R[${v} ${u}]`; }
  },
};

const js = (f) => import(path.join(HEARTH, 'public/js', f));
const MD = await js('markdown.js');
const LP = await js('linkpreview.js');
const AT = await js('attachments.js');
const DS = await js('disappear.js');
const BD = await js('binding.js');
const { icons } = await js('util.js');
const secureText = fs.readFileSync(path.join(HEARTH, 'public/js/secure.js'), 'utf8');
const pollSrc = secureText.slice(secureText.indexOf('function cleanPoll(p) {'), secureText.indexOf('\n}\n', secureText.indexOf('function cleanPoll(p) {')) + 2);
const cleanPoll = new Function(`${pollSrc}; return cleanPoll;`)();

const RESOLVERS = {
  emoji: { e0abcdef: { url: '/emoji/e0abcdef.png' }, e1aaaaaa: { url: '/emoji/x"&.gif' } },
  role: {
    role000001: { name: 'mods', color: '' },
    r0aaaaaa: { name: 'Team & co', mine: true, color: '#c0ffee' },
    r1bbbbbb: { name: '<b>', mine: false },
  },
  channel: {
    '0mfr2k3ab1c2d3e4f5': { name: 'rules', type: 'text', serverId: 'srv0000001' },
    '0mfr2k3ab1c2d3e4f6': { name: '<script>alert(1)</script>', type: 'text', serverId: 'srv0000001' },
    '0mfr2k3ab1c2d3e4f7': { name: 'Lounge', type: 'voice', serverId: 'srv0000001' },
    c0aaaaaa: { name: 'general', type: 'text' },
    c1vvvvvv: { name: 'Voice "1"', type: 'voice', serverId: 's1' },
  },
};
MD.setResolvers({
  emoji: (id) => RESOLVERS.emoji[id] || null,
  role: (id) => RESOLVERS.role[id] || null,
  channel: (id) => RESOLVERS.channel[id] || null,
});

// ------------------------------------------------------------------------------------------------- inputs
const TESTS = ['markdown-client', 'linkpreview-client', 'attachments-client', 'linkpreview', 'disappearing'];
const literals = new Set();
for (const t of TESTS) {
  const src = fs.readFileSync(path.join(HEARTH, 'test', `${t}.test.js`), 'utf8');
  for (const m of src.matchAll(/'(?:[^'\\\n]|\\.)*'|"(?:[^"\\\n]|\\.)*"|`(?:[^`\\$]|\\.)*`/g)) {
    try {
      const v = new Function(`return ${m[0]}`)();
      if (typeof v === 'string' && v.length <= 4000) literals.add(v);
    } catch { /* not a literal */ }
  }
}
const EDGE = [
  '', ' ', '\n', '\n\n', 'plain', '**bold** __under__ *em* _em_ ~~s~~ ||sp||', '***', '***a***', '**a*', '*a**', '_a_b_', 'a_b_c',
  '__a_b__', '*a __b* c__', '*a ||b* c||', '||a *b|| c*', '~~a **b~~ c**', '**a ||b** c||', '`code *x*`', '```js\nconst a = 1;\n```',
  '```\nno lang\n```', '```toolonglanguagename123\nx```', 'unclosed ```fence', '`unclosed', '``', '````', 'a ` b ` c',
  'https://example.com.', 'https://example.com/path?q=1&x=2)', '(https://a.b/c)', 'xhttps://a.b', 'http://a', 'https://a.b/"x"',
  'https://a.b/<x>', 'https://ex.com/**bold**', '<t:0>', '<t:1800000000:R>', '<t:-1:t>', '<t:9999999999999>', '<t:8640000000000:F>',
  '<t:8640000000001>', '<t:12345678901234>', '<t:1:x>', '<:smile:e0abcdef>', '<a:wave:e1aaaaaa>', '<:no:zzzzzz>', '<:x:e0abcdef>',
  '<@&role000001> <@&r0aaaaaa> <@&r1bbbbbb> <@&r9999999>', '<#c0aaaaaa> <#c1vvvvvv> <#cnotthere>', '@bob @Bob @everyone @here @channel @me',
  'a@bob', '@b', '@abcdefghijklmnopqrstuvwxyz', '# Title', '## Two', '### Three', '#### Four', '#tag', '# ', '-# small', '- a\n- b\n  - c\n    - d',
  '1. a\n1. b\n1. c', '1. a\n   1. x\n2. b', '10. ten\n007. seven', '* star', '-  ', '> quote\nnot', '>>> all\nof\nthis', '>no space',
  '> # quoted heading', 'line\n\nafter blank', 'a\n# h\nb', '# h\n\nb', 'tab\there', 'cr\r\nlf', 'lone\rcr', 'nbsp x', '\u0000', '\u00000\u0000',
  '\u00005\u0000 `a`', '`a`\u00000\u0000', 'x\u00001\u0000', '\u0000007\u0000', 'emoji 🔥🔥', '🔥', '👍🏽', '1️⃣', '#️⃣', '❤️', '🙂 🙂', '<:smile:e0abcdef>',
  '<:smile:e0abcdef> hi', '👨‍👩‍👧', '🔥'.repeat(27), '🔥'.repeat(28), 'é **ü** _ñ_', 'Ünïcödé @bob', '&amp; &lt; "q" \'s\'',
  '<script>alert(1)</script>', '‮evil', 'https://‮example.com', 'a'.repeat(10000), `**${'b'.repeat(10000)}**`,
  `${'*a '.repeat(2000)}`, `${'```'.repeat(500)}`, `${'`'.repeat(1001)}`, `${'||x'.repeat(1500)}`, '\ud83d', 'x\udc00y',
];
let seed = 0x5eed1234;
const rnd = () => { seed = (seed + 0x6d2b79f5) | 0; let t = Math.imul(seed ^ (seed >>> 15), 1 | seed); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
const TOKENS = ['*', '**', '_', '__', '~~', '||', '`', '```', '\n', ' ', '  ', '#', '-', '>', '>>>', '1.', '@', 'bob', 'everyone', 'https://', 'http://',
  'x.com', '/', '.', ',', ')', '(', '<', '>', '&', '"', "'", ':', '<#', '<@&', '<:', '<a:', '<t:', 'c0aaaaaa', 'role000001', 'e0abcdef', '123', '-5',
  'R', 'F', 'abc', 'Z', '🔥', '‍', '️', ' ', '\t', '\r', '\u0000', '0', 'é', 'js\n', '-#', '\\', '|', '~'];
const RANDOM = Array.from({ length: 2000 }, () => Array.from({ length: 1 + Math.floor(rnd() * 40) }, () => TOKENS[Math.floor(rnd() * TOKENS.length)]).join(''));
const wf = (s) => (typeof s === 'string' ? s.toWellFormed() : s);
const corpus = [...new Set([...literals, ...EDGE].map(wf))];

const OPTS = [
  { mentionName: 'bob', inline: false, everyone: true },
  { mentionName: '', inline: false, everyone: false },
  { mentionName: 'Bob', inline: true, everyone: true },
];
const render = [];
for (const t of corpus) for (let o = 0; o < OPTS.length; o++) render.push({ t, o, html: wf(MD.render(t, OPTS[o])) });
RANDOM.forEach((t0, i) => { const t = wf(t0); const o = i % OPTS.length; render.push({ t, o, html: wf(MD.render(t, OPTS[o])) }); });

const DOCS = ['# Terms\n\nWelcome **friend**.\nSecond line\n\n- one\n- two\n\n- three\n## Part <#c0aaaaaa>\npara @bob', '#Not heading\n  * item  \n\n\n',
  '### h3   \n####x\n- \n-x\n*  y', 'a b\n# c d', '', ...corpus.filter((t) => t.includes('\n')).slice(0, 60)];
const docs = DOCS.map((t) => ({ t, html: wf(MD.renderDoc(t)) }));

const all = [...corpus, ...RANDOM.map(wf)];
const text = all.map((t) => ({
  t,
  jumbo: MD.isJumbo(t),
  mentions: MD.mentionsUser(t, 'bob'),
  linked: MD.linkedUrls(t).map(wf),
  linkedNoSpoilers: MD.linkedUrls(t, { skipSpoilers: true }).map(wf),
  readable: wf(MD.readableText(t)),
}));
const mentionCases = [['@Bob.', 'bob'], ['@bob.x', 'bob'], ['x @ÉVE y', 'éve'], ['@a.b', 'a.b'], ['@axb', 'a.b'], ['@here!', ''], ['\t@HERE', 'zz'], ['@everyone_', 'x']]
  .map(([t, u]) => ({ t, u, out: MD.mentionsUser(t, u) }));

// ----------------------------------------------------------------------------------------------- payloads
const ORIGIN = 'https://chat.example-host.net';
const URLS = [...new Set([...all.flatMap((t) => MD.linkedUrls(t)), 'https://example.org/', 'https://news.bbc.co.uk/x', 'https://apple.com/',
  'https://аpple.com/', 'https://xn--80ak6aa92e.com/', 'https://user:pw@site.org/', 'https://site.org:8443/', 'http://site.org/', 'https://1.2.3.4/',
  'https://[::1]/', 'https://site.local/', 'https://www.example.com/', 'https://a.b.example/', 'https://under_score.org/', 'https://UPPER.org/',
  'https://chat.example-host.net/x', 'https://%61.org/', 'https://site.org/‮x', 'https://bücher.de/', 'https://site.org/' + 'a'.repeat(2040),
  'https://site.org/' + 'a'.repeat(2030), 'not a url', '', 'https://x', 'https://-a.org/'].map(wf))];
const urls = URLS.map((url) => ({ url, previewable: LP.previewableUrl(url, { origin: ORIGIN }), hostLabel: LP.hostLabel(url) }));

const JPEG = Buffer.from([0xff, 0xd8, 0xff, 0xe0, 0, 16, 74, 70, 73, 70, 0, 1, 1, 1, 0, 72]).toString('base64');
const WEBP = Buffer.concat([Buffer.from('RIFF'), Buffer.from([1, 0, 0, 0]), Buffer.from('WEBPVP8 ')]).toString('base64');
const imgs = [undefined, null, 'x', {}, { type: 'image/jpeg', data: JPEG, w: 10, h: 10 }, { type: 'image/webp', data: WEBP, w: 400, h: 1 },
  { type: 'image/png', data: JPEG, w: 1, h: 1 }, { type: 'image/jpeg', data: WEBP, w: 1, h: 1 }, { type: 'image/jpeg', data: JPEG, w: 0, h: 1 },
  { type: 'image/jpeg', data: JPEG, w: 401, h: 1 }, { type: 'image/jpeg', data: JPEG, w: 1.5, h: 1 }, { type: 'image/jpeg', data: JPEG, w: '1', h: 1 },
  { type: 'image/jpeg', data: JPEG + '=', w: 1, h: 1 }, { type: 'image/jpeg', data: JPEG.slice(0, 15) + '!', w: 1, h: 1 },
  { type: 'image/jpeg', data: 'A'.repeat(21848), w: 1, h: 1 }, { type: 'image/jpeg', data: '/9j/' + 'A'.repeat(21848), w: 1, h: 1 },
  { type: 'image/jpeg', data: '/9j/4A==', w: 2, h: 2 }, { type: 'image/jpeg', data: '/9j/4A=', w: 2, h: 2 }, { type: 'image/jpeg', data: '/9j/4A===', w: 2, h: 2 }];
const card = (url, extra = {}) => ({ v: 1, url, title: 'Title', desc: 'Desc', site: 'Site', kind: 'web', ...extra });
const linkText = 'see https://example.org/a and ||https://example.org/s|| and `https://example.org/c` https://аpple.com/';
const linkLists = [undefined, null, 'x', [], [null], [card('https://example.org/a')], [card('https://example.org/s')], [card('https://example.org/c')],
  [card('https://example.org/b')], [card('https://аpple.com/')], [{ ...card('https://example.org/a'), v: 2 }], [{ ...card('https://example.org/a'), v: '1' }],
  [card('https://example.org/a', { title: ' ​  x\n\ty ', desc: 'd'.repeat(400), site: 7, kind: 'video' })],
  [card('https://example.org/a', { title: '🔥'.repeat(300), kind: 'nope' })], [card('https://example.org/a', { title: '', desc: '', site: '' })],
  [card('https://example.org/a', { title: '', desc: '', img: imgs[4] })], [card('x'), card('y'), card('z'), card('https://example.org/a')],
  [card('x'), card('https://example.org/a')], [[1], card('https://example.org/a')], [card('https://example.org/a', { title: 'a'.repeat(199) + '  b' })]];
const links = linkLists.map((list) => ({ list: list ?? null, undef: list === undefined, text: linkText, out: LP.cleanLinks(list, linkText, { origin: ORIGIN }) ?? null }));
const img = imgs.map((i) => ({ img: i ?? null, undef: i === undefined, out: LP.cleanImg(i) ?? null }));
const cleanTextCases = [[undefined, 5], [3, 5], ['', 5], ['  a   b  ', 5], ['abcdef', 5], ['ab   cdef', 5], ['🔥🔥🔥🔥🔥🔥', 5], ['a\u0000b‮c﻿d', 9], ['x'.repeat(2000), 10]]
  .map(([s, max]) => ({ s: s ?? null, undef: s === undefined, max, out: LP.cleanText(s, max) }));

const TIMERS = [[], [5], [5, 0, -1, 1.5, 3600], ['x'], [2419201]];
const xs = [undefined, null, 0, 1, 5, 60, 3600, 86400, 604800, 2419200, 2419201, 3600.5, '3600', -3600, 1e9];
const timers = [];
for (const offered of TIMERS) {
  // Each case from the app's start: the built-in timers, then the server's list (an unusable list keeps them).
  DS.setChoices([3600, 86400, 604800, 2419200]);
  DS.setChoices(offered);
  for (const x of xs) timers.push({ offered, x: x ?? null, undef: x === undefined, out: DS.cleanX(x) ?? null });
}
DS.setChoices([3600, 86400, 604800, 2419200]);
const deadlines = [[undefined, 1000, 3600], [5000, 1000, 1], [null, 1000, undefined], [0, 1000, 3600], [1e15, NaN, 3600], ['7000', 1000, 5]]
  .map(([expiresAt, createdAt, x]) => ({ expiresAt: expiresAt ?? null, createdAt: Number.isNaN(createdAt) ? null : createdAt, x: x ?? null,
    out: (() => { const d = DS.deadline({ expiresAt, createdAt, dec: x === undefined ? undefined : { x } }); return Number.isFinite(d) ? d : null; })() }));

const polls = [undefined, null, {}, { o: 'x' }, { o: ['a'] }, { q: 'Q', o: ['a', 'b'] }, { q: 5, o: ['a', '', null, 0, 'b', 3, ['c']], m: 1 },
  { q: 'q'.repeat(400), o: Array.from({ length: 12 }, (_, i) => 'o'.repeat(i * 20)), m: 'yes' }, { o: [{ a: 1 }, true] }]
  .map((p) => ({ p: p ?? null, undef: p === undefined, out: cleanPoll(p) ?? null }));

// secure.js's whole expression for an opened payload (decryptChannel / decryptDm), with the pieces above.
const U = 'AAAAAAAAAAAAAAAAAAAAAA';
const payloads = [null, 7, 'x', [], {}, { t: 'hi' }, { t: 0 }, { t: 12.5 }, { t: ['a', ['b']] }, { t: { x: 1 } }, { t: true },
  { t: 'files', f: [{ url: '/uploads/abc.png', name: 'a.png', type: 'image/png', size: '12', k: 'key', th: { url: 'https://x/t.png' }, alt: ' a\nb ', sp: true }] },
  { t: 'poll', p: { q: 'Q?', o: ['y', 'n'] } }, { t: 'timer', x: 3600 }, { t: 'bad timer', x: 5 },
  { t: 'link https://example.org/a', l: [card('https://example.org/a')] }, { t: 'link to self https://chat.example-host.net/x', l: [card('https://chat.example-host.net/x')] },
  { t: 'bound', u: U, r: null, th: null, ts: NOW, v: 0 }, { t: 'reply', u: U, r: 'm1', th: null, ts: NOW, v: 2, sch: 1 },
  { t: 'photo', ph: { i: 2, u: '/uploads/p.jpg' }, u: U, ts: NOW }, { t: 'x', ph: { i: 200, u: '/uploads/p' } },
  { t: 'everything', f: [], p: { o: ['a', 'b'] }, x: 86400, l: [], u: U, ts: NOW, v: 1, ph: { i: 0, u: '/uploads/z' }, extra: 1 }];
const opened = payloads.map((payload) => {
  let out;
  try {
    out = { t: String(payload.t || ''), f: AT.cleanFiles(payload.f), p: cleanPoll(payload.p), x: DS.cleanX(payload.x),
      ...(payload.l === undefined ? {} : (() => { const l = LP.cleanLinks(payload.l, String(payload.t || ''), { origin: ORIGIN }); return l ? { l } : {}; })()),
      ...(() => { const b = BD.bindingOf(payload); return b ? { b } : {}; })(), ...(() => { const ph = BD.photoOf(payload); return ph ? { ph } : {}; })() };
    out = JSON.parse(JSON.stringify(out));
  } catch { out = null; }
  return { payload, out };
});

const vectors = { now: NOW, origin: ORIGIN, resolvers: RESOLVERS, speaker: icons.speaker, opts: OPTS, render, docs, text, mentionCases,
  urls, links, img, cleanText: cleanTextCases, timers, deadlines, polls, opened };

// ---------------------------------------------------------------------------------------- Chromium's tree
async function domOf(htmls) {
  let chromium;
  try { ({ chromium } = createRequire(import.meta.url)('playwright')); } catch { return null; }
  const browser = await chromium.launch();
  try {
    const page = await browser.newPage();
    return await page.evaluate((list) => list.map((h) => { const d = document.createElement('div'); d.innerHTML = h; return d.innerHTML; }), htmls);
  } finally { await browser.close(); }
}
const doms = await domOf([...render.map((r) => r.html), icons.speaker]);
if (doms) {
  render.forEach((r, i) => { r.dom = doms[i]; });
  vectors.speakerDom = doms[render.length];
} else if (CHECK) {
  const saved = JSON.parse(fs.readFileSync(path.join(OUT, 'render.json'), 'utf8')).vectors;
  render.forEach((r, i) => { r.dom = saved.render[i]?.dom; });
  vectors.speakerDom = saved.speakerDom;
  console.log('(Playwright is not installed: the committed Chromium trees are kept)');
} else {
  throw new Error('Playwright (Chromium) is needed to write out/render.json');
}

await emit('render', vectors, import.meta.url, {
  sources: ['public/js/markdown.js', 'public/js/linkpreview.js', 'public/js/attachments.js', 'public/js/disappear.js', 'public/js/binding.js',
    'public/js/secure.js', 'public/js/util.js', ...TESTS.map((t) => `test/${t}.test.js`)],
});
