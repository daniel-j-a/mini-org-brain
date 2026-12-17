# Mini Org Brain

A prototype "org brain" built with **Supabase (Postgres)**, **Claude** and **Modal** (an earlier version ran on **n8n**; both are included). It turns meeting notes into structured decisions and actions, answers questions about them in Claude with links to the sources, and posts a weekly Slack digest of what has drifted.

It ships with a made-up 40-person hardware company, **Brightfold Robotics**. The data includes planted problems: a reversed decision, overdue actions, an owner who has left, stuck hiring candidates and unowned purchase orders. All people, companies and URLs in it are fictional. The domains use the reserved `.example` suffix.

## How it works

| Part | Flow |
|---|---|
| **Ingest** | A new Google Doc lands in a Drive folder → Claude Haiku extracts decisions, actions and open questions → `brain.ingest_meeting()` saves them and matches owners to people → a Slack message with **Looks right** / **Needs edit** buttons. Needs edit opens a private form to fix owners and dates or remove actions; every change is audit-logged and the Google Doc is never edited |
| **Ask** | Claude custom connector → MCP server on Modal (or the n8n **MCP Server Trigger**) → 7 read-only Postgres tools (`search_decisions`, `search_meetings`, `get_actions`, `who_owns`, `candidate_status`, `po_lookup`, `get_meeting`) |
| **Drift** | Every Monday at 08:00 → `brain.drift_report()` → Claude writes a per-person digest → Slack |

**Governance by design:** Claude never writes SQL. Each tool calls one named, read-only SQL function. All data lives in a `brain` schema that isn't exposed through Supabase's Data API, and the app connects directly over Postgres; the MCP server also uses a read-only connection.

## Repository layout

```
SPEC.md                     design choices, data model, build steps, gotchas
DEMO-SCRIPT.md              3-minute demo walkthrough
supabase/01_schema.sql      tables, indexes, RLS (drops and recreates the brain schema)
supabase/02_functions.sql   tool functions, ingest, drift views and report, demo clock
supabase/04_freeze_demo_date.sql  pins "today" to 19 Nov 2026 so the demo data stays consistent
supabase/03_seed.sql        people, suppliers, POs, candidates (resets all data)
meeting-notes/              7 sample meeting notes to paste into Google Docs
modal/                      the Modal app (ingest cron, drift cron, Slack buttons, MCP server); see modal/DEPLOY.md
n8n/*.workflow.json         the three n8n workflows (import with ⋯ → Import from File)
n8n/extraction-prompt.md    extraction prompt and JSON schema
```

## Setup

**Supabase (both versions):** create a project with the Data API turned off. In the SQL editor, run the files in this order: `01_schema.sql`, `02_functions.sql`, `04_freeze_demo_date.sql`, `03_seed.sql`.

**Modal (current):** follow `modal/DEPLOY.md`. Set `DRIVE_FOLDER_ID` and `SLACK_CHANNEL` in `modal/modal_app.py`, create the five Modal secrets, then run `modal deploy modal_app.py`.

**n8n (original):**

1. **n8n:** create a **Postgres** credential using Supabase's **Session pooler** details. Use port 5432, user `postgres.<project-ref>`, and set SSL to *Require*.
2. **Import the three workflows** from `n8n/`. The exports contain no credentials, so you need to attach your own:
   - Postgres (Supabase)
   - Google Drive OAuth2 and Google Docs OAuth2
   - Anthropic API key
   - Slack (a bot token is recommended, so you get notifications)
3. **Brain – MCP:** open the MCP Server Trigger and **replace the `CHANGE-ME…` path with your own long random string**, then publish. Add its production URL to Claude under **Settings → Connectors → Add custom connector**.
4. **Brain – Ingest:** pick the Drive folder to watch, then publish. To ingest a note, use **File → Make a copy** into that folder. The trigger only fires for newly created files.
5. **Brain – Drift check:** run it once to test, then publish.

See `SPEC.md` for more detail and known gotchas.

## Security notes

- **Treat the MCP endpoint path as a secret.** With "no auth" in Claude's connector, anyone who has the URL can call the read-only tools. That's acceptable for dummy data only. Real data needs OAuth (or another auth layer) in front of the endpoint.
- **Keep keys out of git.** Never commit n8n credential exports, Modal secrets, `.env` files or Supabase keys or passwords.
- **Check exports before committing.** n8n workflow exports can include credential IDs, folder IDs and webhook paths, so strip them first. The files here are already cleaned.
