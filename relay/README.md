# Bug-report relay (an n8n workflow, about 10 minutes, free)

**Help ▸ Report a Problem…** sends the person's text to a public web address on *your* n8n. The workflow checks it and emails it to you, in plain text,
through *your* SMTP server. The person needs no account. **No password or key is ever in the app or in this repo**: the app only knows the web address,
which can only be used to *send* a report, never to read one.

What the workflow does with each report (`relay/n8n-report-workflow.json`):
1. Accepts only a JSON post. A report must have at least 5 characters; text is cut to 8000 characters; control characters are removed.
2. Throws away bot posts (the hidden field is filled in) with a normal "thanks" and sends nothing.
3. Limits: 100 reports a day in all, and 10 a day from one sender (if your reverse proxy passes `X-Forwarded-For` on; otherwise only the daily limit applies).
4. Sends a **plain-text** email (nothing is ever interpreted as HTML), the subject on one line, to the address **you set in the node**. The recipient can never come from the request.
5. Every execution is kept in n8n's **Executions** list, so a report is not lost even if your SMTP server is down at that moment.

## Set it up
1. In n8n: **Workflows ▸ Import from file** ▸ `relay/n8n-report-workflow.json`.
2. Open **Report arrives**: change the **Path** to a long random text (for example 30 random letters and digits). Keep the method POST.
3. Open **Email the author**: choose (or create) your **SMTP account** credential (your SMTP server, port and login: they live only inside n8n), and set **From Email** and **To Email**.
4. Make sure your n8n is reachable from the internet over **HTTPS** (its `WEBHOOK_URL` must be your public address). Ask your reverse proxy for a small body limit (for example 32 KB) and a rate limit if you can.
5. Press **Active** (top right). Copy the **Production URL** from the Report arrives node (it contains `/webhook/`, not `/webhook-test/`).
6. Put that URL in `scripts/release.local` (a private file that is not in git), as one line: `REPORT_URL=https://…`. Then release as usual: the app is built with the address inside.
7. Try it: `MV_REPORT_URL='https://…' MV_REPORT_TEST=1 "Music Video Maker.app/Contents/MacOS/MusicVideoApp"` sends one test report and prints what happened.

## If a stranger finds the address
All they can do is send reports: at most 100 a day, to the address you set. To stop it, change the Path (step 2), update `scripts/release.local`, and release again; the old address then stops working.
