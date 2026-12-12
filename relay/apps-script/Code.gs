/**
 * Music Video Maker: "Report a problem" receiver (Google Apps Script web app).
 *
 * Put this in a Google Sheet (Extensions > Apps Script), deploy it as a web app, and paste the
 * web app URL into the Music Video Maker release setup. Each report becomes one row in the sheet
 * (date, app version, macOS, Mac, screen, the person's words) and you get an email.
 *
 * Safety: the app sends plain JSON only. This script
 *   - never runs anything it receives and never reads or returns anything from the sheet,
 *   - limits the size, rejects bot-trap posts, and allows only a few reports per hour,
 *   - writes the text into the sheet as plain text (a leading = + - @ cannot become a formula),
 *   - emails plain text to YOUR OWN address only (the account that owns the script).
 */

var MAX_TEXT = 8000;          // characters kept of the person's words
var MAX_BODY = 20000;         // characters accepted in one post
var PER_HOUR = 20;            // reports accepted per hour, all together (stops floods and your daily email quota)
var SHEET_NAME = 'Reports';
var HEADERS = ['Date', 'Version', 'macOS', 'Mac', 'Screen', 'Report'];

/** Pure checking and tidying, so it can be tested without Google. Returns {ok, error?, report?}. */
function checkReport(raw) {
  if (typeof raw !== 'string' || raw.length === 0) return { ok: false, error: 'empty' };
  if (raw.length > MAX_BODY) return { ok: false, error: 'too-big' };
  var body;
  try { body = JSON.parse(raw); } catch (err) { return { ok: false, error: 'not-json' }; }
  if (!body || typeof body !== 'object' || Array.isArray(body)) return { ok: false, error: 'not-json' };
  if (body.hp !== undefined && body.hp !== null && String(body.hp) !== '') return { ok: false, error: 'bot' };
  var text = clean(body.text, MAX_TEXT);
  if (text.replace(/\s/g, '').length === 0) return { ok: false, error: 'empty' };
  return { ok: true, report: {
    text: text,
    version: clean(body.version, 40),
    macos: clean(body.macos, 60),
    mac: clean(body.mac, 80),
    screen: clean(body.screen, 80)
  } };
}

/** Text only: controls and odd line breaks removed, then cut to length. */
function clean(value, max) {
  if (value === undefined || value === null) return '';
  var s = String(value).replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]/g, '');
  s = s.replace(new RegExp('[' + String.fromCharCode(0x2028) + String.fromCharCode(0x2029) + ']', 'g'), '\n');
  return s.length > max ? s.substring(0, max) : s;
}

/** A cell that starts with = + - @ could run as a formula; a leading apostrophe makes it plain text. */
function safeCell(s) {
  return /^[=+\-@\t\r]/.test(s) ? "'" + s : s;
}

function reply(obj) {
  return ContentService.createTextOutput(JSON.stringify(obj)).setMimeType(ContentService.MimeType.JSON);
}

/** True when this hour's allowance is used up (all reports together). */
function tooMany(cache, now) {
  var key = 'rate-' + Math.floor(now / 3600000);
  var n = Number(cache.get(key) || 0);
  if (n >= PER_HOUR) return true;
  cache.put(key, String(n + 1), 3700);
  return false;
}

function doPost(e) {
  var lock = LockService.getScriptLock();
  try {
    var raw = e && e.postData ? e.postData.contents : '';
    var checked = checkReport(raw);
    if (!checked.ok) return reply({ ok: false, error: checked.error });
    lock.waitLock(10000);
    if (tooMany(CacheService.getScriptCache(), Date.now())) return reply({ ok: false, error: 'too-many' });
    var r = checked.report;
    var sheet = getSheet();
    sheet.appendRow([new Date(), safeCell(r.version), safeCell(r.macos), safeCell(r.mac), safeCell(r.screen), safeCell(r.text)]);
    sendAlert(r);
    return reply({ ok: true });
  } catch (err) {
    return reply({ ok: false, error: 'server' });
  } finally {
    try { lock.releaseLock(); } catch (ignored) {}
  }
}

/** Opening the web address in a browser shows only this, nothing from the sheet. */
function doGet() {
  return reply({ ok: true, note: 'Music Video Maker report receiver. Reports are sent to it with POST.' });
}

function getSheet() {
  var book = SpreadsheetApp.getActiveSpreadsheet();
  var sheet = book.getSheetByName(SHEET_NAME);
  if (!sheet) {
    sheet = book.insertSheet(SHEET_NAME);
    sheet.appendRow(HEADERS);
    sheet.setFrozenRows(1);
    sheet.getRange(1, 1, 1, HEADERS.length).setFontWeight('bold');
    sheet.setColumnWidth(6, 600);
  }
  return sheet;
}

/** The alert goes to the account that owns this script, as plain text. */
function sendAlert(r) {
  var me = Session.getEffectiveUser().getEmail();
  if (!me) return;
  var first = r.text.split('\n')[0].substring(0, 70);
  var lines = [
    'A problem report came in from Music Video Maker.',
    '',
    'Version: ' + r.version, 'macOS: ' + r.macos, 'Mac: ' + r.mac, 'Screen: ' + r.screen,
    '', r.text, '',
    'All reports: ' + SpreadsheetApp.getActiveSpreadsheet().getUrl()
  ];
  MailApp.sendEmail({ to: me, subject: 'Music Video Maker problem: ' + first, body: lines.join('\n') });
}

/**
 * Run this once from the Apps Script editor (choose "setupAndTest" and press Run). It asks you to allow
 * the script, creates the Reports tab, adds a test row and sends you a test email.
 */
function setupAndTest() {
  getSheet();
  var checked = checkReport(JSON.stringify({ text: 'Test report: if you see this row and got the email, it works.', hp: '', version: 'test', macos: 'test', mac: 'test', screen: 'test' }));
  var r = checked.report;
  getSheet().appendRow([new Date(), r.version, r.macos, r.mac, r.screen, r.text]);
  sendAlert(r);
}
