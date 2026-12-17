# Mini Org Brain on Modal

The Modal app `mini-org-brain` replaces the three n8n workflows. It has four parts:

| Modal function | Replaces | What it does |
|---|---|---|
| `ingest` (cron, every 2 min) | n8n Ingest | Lists Google Docs in **Brightfold – Meeting Notes** and skips any already in the database. For each new doc it has Claude Haiku extract decisions and actions, stores them through `brain.ingest_meeting()`, and posts a review message with **Confirm** and **Needs edit** buttons to #brain. If a doc fails 3 times, it posts one warning and stops retrying that doc. |
| `drift` (cron, Mon 08:00 London) | n8n Drift | Calls `brain.drift_report()`, has Haiku write the digest and posts it to #brain. |
| `slack_actions` (web) | the n8n review step | Receives button clicks from Slack and checks Slack's signature. **Looks right** saves the review with `brain.set_meeting_review()`. **Needs edit** opens a private correction form, described below. |
| `mcp` (web) | n8n MCP workflow | The Claude connector: 7 read-only tools, each calling one named SQL function on a read-only connection. |

The database is unchanged: the same Supabase `brain` schema and functions.

## 1. Modal secrets (Modal dashboard → Secrets → Custom)

| Secret name | Key(s) | Value |
|---|---|---|
| `brain-db` | `DATABASE_URL` | Supabase → Connect → **Session pooler** URI, with your DB password filled in (`postgresql://postgres.<ref>:<password>@aws-…pooler.supabase.com:5432/postgres`) |
| `brain-llm` | `ANTHROPIC_API_KEY` | from console.anthropic.com |
| `brain-slack` | `SLACK_BOT_TOKEN`, `SLACK_SIGNING_SECRET` | Slack app → OAuth & Permissions (`xoxb-…`), and Basic Information → Signing Secret |
| `brain-mcp` | `MCP_PATH_TOKEN` | a long random string; generate one with `python3 -c "import secrets; print(secrets.token_urlsafe(32))"` |
| `google-drive-sa` | `GOOGLE_SERVICE_ACCOUNT_JSON` | already exists (or create it with your service account JSON) |

## 2. Share the Drive folder

In Drive, share **Brightfold – Meeting Notes** with the service account's `client_email` (it's inside the `google-drive-sa` JSON) as **Viewer**.

## 3. Deploy

```bash
cd modal
uvx --from modal==1.7.0 modal deploy modal_app.py
```

The output prints two URLs (the region, e.g. `us-east`, is part of them):

- `https://<workspace>--mini-org-brain-slack.<region>.modal.run`
- `https://<workspace>--mini-org-brain-mcp.<region>.modal.run`

## 4. Slack interactivity

Slack app → **Interactivity & Shortcuts** → On. Set the Request URL to:

```
https://<workspace>--mini-org-brain-slack.<region>.modal.run/slack/actions
```

Save. The bot also needs the `chat:write` scope (it already has it) and must be in #brain.

## 5. Claude connector

In Claude, go to Settings → Connectors and remove the old n8n connector. Then add a custom connector with this URL:

```
https://<workspace>--mini-org-brain-mcp.<region>.modal.run/<MCP_PATH_TOKEN>/mcp
```

The token in the path is the only thing protecting the endpoint, so never share or publish this URL.

## Needs edit: the correction form

Clicking **✏️ Needs edit** opens a Slack form that only the clicker sees. It lists each action with three fields: **Change owner to** (active people only), **Change due date to**, and **Remove**. It also has a free-text **What was wrong?** note.

When the form is saved:
- `brain.correct_meeting()` applies only the real changes and logs each one in `brain.corrections`: who (Slack user id), when, the old value and the new value.
- Removed actions are marked `cancelled`, so drift and Claude's tools stop counting them.
- The meeting becomes `confirmed`.
- The #brain message is redrawn from the corrected data with "✏️ Corrected by @you · N changes". The note goes only to the audit log, never to the channel.

**The Google Doc is never edited.** The brain keeps read-only Drive access, and nobody gets new document permissions. Re-ingesting a doc whose meeting was corrected by hand is refused, so corrections can't be overwritten. To re-ingest it, delete the meeting first.

To see the audit trail, open Supabase → Table Editor → schema `brain` → `corrections`.

**Optional:** to limit who can review, add `BRAIN_REVIEWERS` to the `brain-slack` secret: a comma-separated list of Slack member IDs (Profile → ⋯ → Copy member ID). If it's unset, anyone who can see #brain can review.

## 6. Check it

```bash
uvx --from modal==1.7.0 modal run modal_app.py::ingest
```

```bash
uvx --from modal==1.7.0 modal run modal_app.py::drift
```

- `ingest` should report `new: 0` when the 7 demo docs are already in the database. To test it, make a copy of a doc in the folder, then delete the copy's meeting afterwards.
- `drift` posts the digest to #brain.
- Then rerun the demo questions in Claude.

Logs: Modal dashboard → Apps → mini-org-brain.
