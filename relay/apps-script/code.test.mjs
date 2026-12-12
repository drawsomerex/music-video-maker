// Run with: node relay/apps-script/code.test.mjs   (checks Code.gs against a pretend Google, no account needed)
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import assert from 'node:assert/strict';

function makeWorld() {
  const rows = [], mails = [], cache = {};
  const sheet = { appendRow: r => rows.push(r), setFrozenRows() {}, getRange: () => ({ setFontWeight() {} }), setColumnWidth() {} };
  const book = { getSheetByName: () => sheet, insertSheet: () => sheet, getUrl: () => 'https://sheet.example/x' };
  const ctx = {
    console, Date, JSON, String, Number, Math, RegExp,
    ContentService: { MimeType: { JSON: 'json' }, createTextOutput: s => ({ s, setMimeType() { return this; } }) },
    SpreadsheetApp: { getActiveSpreadsheet: () => book },
    MailApp: { sendEmail: m => mails.push(m) },
    Session: { getEffectiveUser: () => ({ getEmail: () => 'owner@example.com' }) },
    LockService: { getScriptLock: () => ({ waitLock() {}, releaseLock() {} }) },
    CacheService: { getScriptCache: () => ({ get: k => cache[k] ?? null, put: (k, v) => { cache[k] = v; } }) },
  };
  vm.createContext(ctx);
  vm.runInContext(readFileSync(new URL('./Code.gs', import.meta.url), 'utf8'), ctx);
  const post = body => JSON.parse(ctx.doPost({ postData: { contents: typeof body === 'string' ? body : JSON.stringify(body) } }).s);
  return { ctx, rows, mails, post };
}

const good = { text: 'The clip is ghosty', hp: '', version: '2.0.16', macos: '26.0', mac: 'Mac14,9', screen: 'Looping video' };

{ const w = makeWorld(); const r = w.post(good);
  assert.deepEqual(r, { ok: true }); assert.equal(w.rows.length, 1); assert.equal(w.rows[0][5], 'The clip is ghosty');
  assert.equal(w.mails.length, 1); assert.equal(w.mails[0].to, 'owner@example.com'); assert.match(w.mails[0].subject, /ghosty/);
  assert.ok(w.rows[0][0] instanceof Date, 'the first column is the date'); }
{ const w = makeWorld(); assert.equal(w.post({ ...good, hp: 'x' }).error, 'bot'); assert.equal(w.rows.length, 0); assert.equal(w.mails.length, 0); }
{ const w = makeWorld(); assert.equal(w.post({ ...good, text: '   \n ' }).error, 'empty'); }
{ const w = makeWorld(); assert.equal(w.post('not json').error, 'not-json'); assert.equal(w.post('[1,2]').error, 'not-json'); assert.equal(w.post('').error, 'empty'); }
{ const w = makeWorld(); assert.equal(w.post({ ...good, text: 'x'.repeat(30000) }).error, 'too-big'); }
{ const w = makeWorld(); w.post({ ...good, text: 'y'.repeat(9000) }); assert.equal(w.rows[0][5].length, 8000, 'long text is cut, not refused'); }
{ const w = makeWorld(); w.post({ ...good, text: '=HYPERLINK("http://evil","x")' }); assert.equal(w.rows[0][5][0], "'", 'a formula is made plain text');
  w.post({ ...good, text: '+1', version: '-2', macos: '@x' }); assert.equal(w.rows[1][1][0], "'"); assert.equal(w.rows[1][2][0], "'"); }
{ const w = makeWorld(); w.post({ ...good, text: 'a\u0000b‪c d' }); assert.ok(!/\u0000/.test(w.rows[0][5])); assert.ok(w.rows[0][5].includes('\n')); }
{ const w = makeWorld(); let last; for (let i = 0; i < 25; i++) last = w.post(good);
  assert.equal(w.rows.length, 20, 'only 20 an hour'); assert.equal(last.error, 'too-many'); assert.equal(w.mails.length, 20); }
{ const w = makeWorld(); const r = w.post({ text: 'only words' }); assert.equal(r.ok, true, 'extra fields are optional'); assert.equal(w.rows[0][1], ''); }
{ const w = makeWorld(); const g = JSON.parse(w.ctx.doGet().s); assert.equal(g.ok, true); assert.ok(!('rows' in g)); }
console.log('Apps Script receiver: all checks passed');
