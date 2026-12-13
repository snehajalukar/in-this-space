# collective check in

A tiny, Pride-inspired, anonymous-to-other-participants, live word-cloud check-in for meetings. Ruby + WEBrick + PStore, with vanilla HTML/CSS/JS. No external fonts, analytics, database service, or frontend build.

## Deploy on Render

1. Unzip the project, and upload the **contents** (including `Gemfile`, `Gemfile.lock`, `app.rb`, `public/` and `render.yaml`) to a new GitHub repository. A private repo is fine. Never commit your password or data directory.
2. In the Render dashboard, select **New → Blueprint**, connect that repo, and select the `render.yaml` file. Render will ask for `ADMIN_PASSWORD`. Enter your chosen password. Use the password you chose in chat, or preferably a longer randomly generated private password. It is deliberately not in the application or repository files.
3. Deploy. The included Blueprint uses the free web service plan. Once the service is live, open its `onrender.com` URL and share it with participants.

Alternatively, create **New → Web Service** instead of a Blueprint. Select Ruby, choose the desired instance type, and use:

| Setting | Value |
|---|---|
| Build command | `bundle install` |
| Start command | `bundle exec ruby app.rb` |
| Environment variable | `ADMIN_PASSWORD` = your own secret password |
| Health check path | `/health` |

The application binds to `0.0.0.0` and uses the Render-provided `PORT` automatically. The start command requires the password to be configured; there is no built-in default. See https://render.com/docs/web-services and https://render.com/docs/free.

## Facilitate a meeting

- Share `/` with the room. Participants enter one word and see everyone’s aggregate responses, updating about every 2 seconds. Capitalization and surrounding whitespace are normalized. Repeated words grow larger (with a cap to keep the cloud readable).
- Open `/admin` privately and sign in. **Check-in prompt** lets you edit the question, save it live, or restore the original wording. Prompt changes preserve existing words. **Clear word cloud → Yes, clear everything** starts a new check-in. All connected participant pages reflect the reset automatically; the current prompt is preserved. Sign out when finished.
- The expand button on the participant view is convenient for projecting the cloud or sharing your screen.
- No participant accounts, names, cookies for the public view, or IP addresses are saved by the application. Hosting providers may maintain infrastructure logs. Anyone with the link can view and submit words, and can submit multiple times. This is intended for trusted meeting groups, not a moderated or access-controlled public survey. Avoid collecting sensitive identifying information; no moderation or profanity filter is included. The response count counts submissions, not distinct people.

## Data and hosting

Words, counts and the current prompt are saved to `data/words.pstore` on the running instance. Render Free instances have an ephemeral filesystem; data can disappear on restarts, redeploys, or sleep/wake cycles. Free services may also take time to wake up. If you want durable storage, choose a paid service, attach a persistent disk, and set `DATA_PATH` to an absolute file path on that disk (e.g. `/var/data/words.pstore` for a disk mounted at `/var/data`). Run only **one instance**; this design does not synchronize independent service instances. Admin sessions are held in memory and expire after 12 hours or a process restart. For higher-stakes use, consider participant access control, stronger abuse controls and a shared database.

## Run locally

Tested with Ruby 3.3.8. From the project directory:

```sh
bundle install
ADMIN_PASSWORD='choose-your-own-password' bundle exec ruby app.rb
```

Visit http://localhost:3000 and http://localhost:3000/admin. On Windows PowerShell, set `$env:ADMIN_PASSWORD = 'choose-your-own-password'` before running the start command.

## Security notes

The admin password is checked only on the server, never in the frontend. Login attempts are throttled, sessions use random HttpOnly/SameSite cookies (Secure on Render), and prompt changes and reset/logout requests require both a valid session and a CSRF token. The app validates words and renders them as text, not HTML. There is no per-participant submission rate limit or identity verification. Use a unique strong admin password if publishing the app publicly.

## Files

- `app.rb`: server, API, persistence and admin authentication.
- `public/`: participant/admin views, animated gradient, word-cloud layout and polling.
- `render.yaml`: one-click Render Blueprint configuration.
- `test/smoke_test.rb`: local API smoke test, run with `ruby test/smoke_test.rb` after installing dependencies.
