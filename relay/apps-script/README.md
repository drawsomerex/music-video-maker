# Report a problem → Google Sheet + email alert (Google Apps Script, free, about 5 minutes)

Each report from **Music Video Maker** becomes one row in a Google Sheet (date, app version, macOS, Mac, screen, the person's words),
and Google emails you a plain-text alert. No server of your own, no password or key in the app or in this repo.

## Set it up
1. In Google Drive make a **new Google Sheet** (name it "Music Video Maker reports").
2. **Extensions ▸ Apps Script**. Delete what is there, paste in all of `relay/apps-script/Code.gs`, and press the save icon.
3. In the toolbar's function menu choose **setupAndTest** and press **Run**. Google asks you to allow the script (it needs your sheet and email): press **Review permissions**, pick your account, **Advanced ▸ Go to … (unsafe)** (that warning appears for every script you write yourself) ▸ **Allow**.
   You should now see a **Reports** tab with a test row, and get a test email.
4. **Deploy ▸ New deployment ▸ gear icon ▸ Web app**. Set **Execute as: Me** and **Who has access: Anyone**. Press **Deploy** and copy the **Web app URL** (it ends in `/exec`).
5. Give that URL to the person maintaining the app (or put it in `scripts/release.local` as one line, `REPORT_URL=https://script.google.com/macros/s/…/exec`). The app is then built with the address inside.
6. Test it: `MV_REPORT_URL='https://script.google.com/macros/s/…/exec' MV_REPORT_TEST=1 "Music Video Maker.app/Contents/MacOS/MusicVideoApp"` sends one test report and prints what happened.

If you later change the script, use **Deploy ▸ Manage deployments ▸ pencil ▸ Version: New version ▸ Deploy**. The web address stays the same.

## What it does with each report
- Accepts only a JSON post up to 20,000 characters; the person's words are cut to 8,000. Posts with the hidden bot-trap field filled in, empty posts and non-JSON posts are refused.
- At most **20 reports an hour** in all (stops floods and keeps you inside Google's daily email limit); the reply then says `too-many` and the app tells the person to try again later.
- Writes every value as plain text, so a report that starts with `=`, `+`, `-` or `@` can never run as a spreadsheet formula.
- Emails **only you** (the account that owns the script), as plain text. The recipient can never come from the request.
- Never returns anything from the sheet. Opening the web address in a browser shows only a one-line "receiver" message.

## If a stranger finds the address
All they can do is add rows (at most 20 an hour) and trigger the same limited number of emails to you. To stop it: **Deploy ▸ Manage deployments ▸ Archive**, make a **New deployment**, and put the new address in `scripts/release.local`.

## Checking the script without Google
`node relay/apps-script/code.test.mjs` runs the script against a pretend Google (checks, limits, formula safety, email).
