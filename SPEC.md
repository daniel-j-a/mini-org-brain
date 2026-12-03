# Mini Org Brain: prototype spec (v2)

**v2 date:** 19 Nov 2026
**What changed from v1:** the hosting moved to n8n Cloud, so there is no Docker or Cloudflare Tunnel. Supabase gets its own `brain` schema, and its tools are SQL functions. Owner matching moved into SQL. Slack approval now uses n8n's built-in "send and wait" node. The connector auth gap is now noted.

## What it is

The prototype is an "org brain" for a made-up 40-person hardware scale-up called **Brightfold Robotics**. It has three parts:

1. **Ingest.** Meeting notes are put in a Drive folder. They turn into structured decisions and actions, and a human confirms them in Slack.
2. **Ask.** Claude answers questions like "what did we decide about X?" and "who owns Y?" through one custom connector, with a link to the source for every answer.
3. **Drift.** Every Monday a Slack digest lists what is overdue, unowned or stuck.

## Key design choices

- **Supabase (Postgres) holds the structured data, not Notion.** The drift checks are date logic, which takes one line of SQL in Postgres.
- **Everything lives in a `brain` schema, not `public`.** Supabase's auto-generated REST API only exposes `public`. So the anon key can't reach this data at all, and n8n connects directly over Postgres.
- **Claude can only call named functions, never raw SQL.** Each tool is a SQL function: `search_decisions`, `get_actions` and so on. n8n's tools call these functions and nothing else. This is the governance point to make to a client: the model can only ask approved questions.
- **All of Claude's tools sit behind one n8n MCP Server Trigger.** A free Claude account gets one custom connector, so every tool hangs off that one endpoint.
- **Teamtailor, the ERP and the rest are faked.** They are seeded as `candidates`, `candidate_stage_history`, `suppliers` and `purchase_orders` tables. Workspace runs on a personal Gmail and Drive, and Slack on a free workspace.
- **v1 has no vector search.** Postgres full-text search plus a `source_url` on every record is enough to give answers with citations. Add pgvector only if keyword search visibly fails on this data.
- **Owner matching happens in SQL, not in an n8n Code node.** `brain.ingest_meeting(jsonb)` matches each owner name on full name, first name or email handle. It returns the names it couldn't match so they can go into the Slack review. The logic is easier to test and lives in one place.

## Hosting: n8n Cloud

- **Subdomain:** use a personal name like `yourname-labs`, not a project name, because it can't be changed. Put the brain workflows in a `mini-org-brain` folder or tag. Give credentials clear names, for example "Supabase – brain prototype".
- **Trial:** 14 days of Pro, which is plenty for about 4 days of build. **Export each workflow as JSON into `n8n/` as soon as it works.** After the trial you have 90 days to download your workflows.
- **Public HTTPS comes built in,** so the Cloudflare Tunnel step from v1 is gone. The nginx proxy-buffering issue with MCP only affects self-hosting.

## Gotchas

- **Connect Supabase through the pooler.** Supabase's direct connection is IPv6-only, and n8n Cloud may not reach it. Use the **Session pooler** connection string instead, from Project → Connect. It uses host `aws-0-<region>.pooler.supabase.com`, port 5432, and user `postgres.<project-ref>`.
- **Supabase pauses idle free projects** after about a week. The weekly drift job counts as activity, so turn it on early.
- **n8n MCP has known bugs.** One reported bug is the trigger stopping after the first call. Allow time for debugging. If it plays up, deactivate the workflow and reactivate it.
- **Claude connector auth.** Claude custom connectors expect OAuth or no auth. n8n's MCP trigger offers Bearer or header auth, which Claude's connector dialog may not accept. For a prototype with only dummy data, use no auth and keep the endpoint's long random path secret. Every tool is read-only, so a leaked URL exposes dummy data and nothing else. Say this out loud in a client conversation, because production needs a real OAuth layer.
- **The LLM inside n8n needs an API key.** Use the Anthropic Chat Model node with `claude-haiku-5-5` for extraction and the digest. Billing is pay-as-you-go, and a prototype costs very little. Gemini's free tier is the £0 fallback.
- **Free Claude plans allow only one custom connector** (as of v1 research). Check this when you add it.

## Data model (`supabase/01_schema.sql`)

| Table | Purpose | Key fields |
|---|---|---|
| `people` | 12 staff | `full_name`, `first_name` (generated), `email`, `role`, `status` (`active`/`left`), `left_on` |
| `meetings` | one row per ingested doc | `source_doc_id` (unique, so re-ingesting updates the row), `source_url`, `raw_text`, `open_questions[]`, `review_status`, full-text `search` |
| `decisions` | extracted decisions | `meeting_id`, `topic`, `decision`, `rationale`, `decided_at`, weighted full-text `search` |
| `actions` | extracted actions | `meeting_id`, `owner_id` (nullable), `owner_name_raw`, `due_date`, `status` |
| `candidates` | fake ATS | `role`, `stage`, `stage_entered_at`, `hiring_manager_id` |
| `candidate_stage_history` | fake ATS audit trail | `candidate_id`, `stage`, `entered_at` |
| `suppliers` | fake ERP | `category`, `owner_id`, `status` |
| `purchase_orders` | fake ERP | `po_number`, `supplier_id`, `owner_id` (nullable), `amount`, `status`, `status_changed_at` |

## Functions (`supabase/02_functions.sql`)

| Function | Used by |
|---|---|
| `ingest_meeting(payload jsonb)` | Ingest workflow. Upserts the meeting, replaces its decisions and actions, matches owners, and returns a summary plus unmatched names |
| `set_meeting_review(meeting_id, status)` | Ingest workflow, after the Slack ✅/✏️ |
| `search_decisions(query)` | MCP tool |
| `search_meetings(query)` | MCP tool (new, for "where is X") |
| `get_actions(owner?, status?, overdue?)` | MCP tool |
| `who_owns(entity)` | MCP tool. Searches suppliers, POs, open actions and open roles |
| `candidate_status(name_or_role)` | MCP tool |
| `po_lookup(supplier_or_po_number)` | MCP tool |
| `get_meeting(id)` | MCP tool. Returns the meeting with its decisions, actions and open questions |
| `drift_report()` | Drift workflow. Returns all four checks as one JSON object |

The four drift checks are also available as views (`drift_overdue_actions`, `drift_owner_issues`, `drift_stuck_candidates`, `drift_po_issues`), so you can look at them in the Supabase table editor.

## Planted problems

| Problem | Where it comes from | Shows up in |
|---|---|---|
| 3 overdue actions (Priya: Tomás handover, Aisha: Kalter forecast, Kenji: EMC booking) | meeting notes 01, 02, 03 | `get_actions(overdue=true)`, drift |
| 1 owner who has left (Tomás Reyes, left 31 Oct) owns an open action, 2 POs and the Ostra supplier relationship | seed + meeting notes 01 | `who_owns('Ostra')`, drift |
| 2 candidates stuck for more than 21 days (Leo Hartmann onsite, Maya Chen offer) | seed | `candidate_status`, drift |
| 2 POs with no owner (PO-26-0111, PO-26-0112) and 2 stale POs (PO-26-0109, PO-26-0110) | seed | `po_lookup`, drift |
| A contradiction: on 8 Oct the team decides to dual-source motor controllers with Ostra, and on 12 Nov it decides to stay single-sourced with Kalter | meeting notes 01 vs 06 | `search_decisions('second supplier motor controllers')` |

The planted problems connect, which is what makes the demo work. Tomás left before doing his handover. That handover is Priya's overdue action, and it explains why his POs and the Ostra relationship are orphaned.

**Demo clock:** every overdue, stuck and stale check uses `brain.today()`. `04_freeze_demo_date.sql` pins it to 19 Nov 2026, so the planted problems stay exactly as designed however late the demo is recorded. To use the real date, delete the `as_of_date` setting.

**Dates (without the freeze):** the meeting notes use fixed dates from Oct to Nov 2026. Apart from the 3 planted ones, every action is due on or after 2 Dec 2026. **Record the demo before 2 Dec**, or push the due dates in the notes later. Seed dates for candidates and POs are relative to `current_date`, so re-running `03_seed.sql` refreshes them.

## Build sequence

### Step 1: Foundation (half a day)
- [ ] Create the n8n Cloud account (choose the subdomain carefully).
- [ ] Create the Supabase project (region near you, e.g. `eu-west-2`).
- [ ] Run `supabase/01_schema.sql`, `02_functions.sql`, `04_freeze_demo_date.sql`, then `03_seed.sql` in the Supabase SQL editor (in that order).
- [ ] In n8n, add a **Postgres** credential called "Supabase – brain prototype" using the Session pooler details, with SSL on.
- [ ] Smoke test: a manual n8n workflow with a Postgres node running `select brain.drift_report();`. Expect stuck candidates and PO issues, and no actions until ingest has run.

### Step 2: Dummy company (done, files in this repo)
- [ ] Create a Drive folder called `Brightfold – Meeting Notes`.
- [ ] Also create a `Brightfold – Drafts` folder. Turn each file in `meeting-notes/` into a Google Doc **in Drafts**: create a new doc and paste the text in.
- [ ] To ingest a doc: open it, go to File → **Make a copy**, and set the copy's location to `Brightfold – Meeting Notes`. **Don't create docs directly in the watched folder.** The Drive trigger fires on file *creation*, so it would ingest the empty doc before you paste anything in. Moving a file in doesn't trigger it either, because the file's creation date doesn't change.

### Step 4 before Step 3: the Ask agent (1 day). Do the risky part first.
- [ ] New workflow **"Brain – MCP"** → **MCP Server Trigger** (auth: none, see the gotcha above).
- [ ] Add one **Postgres tool** per function. Each one runs a fixed query like `select * from brain.search_decisions($1)`, with the parameter filled by `$fromAI('query', 'what to search for', 'string')`. The tool description says when to use it.
- [ ] Activate the workflow and copy the **production** URL.
- [ ] Claude → Settings → Connectors → Add custom connector → paste the URL.
- [ ] Test with `candidate_status` and `po_lookup` first, since they only need the seed data.
- [ ] Optional: a Slack slash command → n8n AI Agent node with the same tools.

### Step 3: Ingest workflow (1 day)
1. A **Google Drive Trigger** fires when a file is created in the `Brightfold – Meeting Notes` folder.
2. **Google Docs → Get** fetches the document text.
3. A **Basic LLM Chain** (Anthropic, `claude-haiku-5-5`) runs with a **Structured Output Parser**. The prompt and schema are in `n8n/extraction-prompt.md`.
4. A **Postgres** node runs `select brain.ingest_meeting($1::jsonb)`. Owner matching happens here.
5. **Slack → Send and wait for response** (approval type) posts the summary and any unmatched owners to #brain, with Approve ✅ and Needs edit ✏️ buttons.
6. **Postgres** runs `select brain.set_meeting_review(id, 'confirmed' | 'needs_edit')`.

Ingest the docs in order (01→07), one at a time.

### Step 5: Drift check (half a day)
Schedule trigger, Monday 08:00 Europe/London → Postgres `select brain.drift_report()` → LLM writes a short digest naming who needs to do what → Slack #brain.

### Step 6: Demo script (half a day)
1. "What did we decide about a second supplier for motor controllers?" This should surface the 8 Oct vs 12 Nov contradiction and the orphaned Ostra actions.
2. "What's stuck?" This should return the overdue actions, Leo and Maya, and the unowned POs.
3. "Who owns the Ostra relationship?" The answer is Tomás, who has left, and his handover is overdue.
4. "What's happening with PO-26-0109?" It belongs to someone who has left and has been awaiting approval for weeks.

Then record a 3-minute screen recording of the demo.

## Files

```
mini-org-brain/
  SPEC.md                     this file
  supabase/01_schema.sql      tables, indexes, RLS
  supabase/02_functions.sql   tool functions, ingest, drift views and report
  supabase/03_seed.sql        people, suppliers, POs, candidates (resets all data)
  meeting-notes/01–07         dummy meeting notes, ready to paste into Google Docs
  n8n/extraction-prompt.md    system prompt and JSON schema for the ingest LLM
  n8n/*.json                  exported workflows (add as you build)
```
