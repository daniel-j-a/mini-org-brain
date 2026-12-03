# Mini Org Brain: 3-minute Loom script

**Dates:** check `select brain.today();` returns 2026-11-19 (run `supabase/04_freeze_demo_date.sql` if not). The demo then behaves as if it's 19 Nov, whenever you record it.
**Length:** about 3:00. The times below are targets. Cut any waiting in editing.

---

## Before you record (checklist)

- [ ] Docs 01–06 are ingested and approved in Slack. **Hold doc 07 (17 Nov Leadership Weekly) back** to ingest live.
- [ ] There's no duplicate meeting. In Supabase, run `select id, title, meeting_date from brain.meetings order by meeting_date;` and check for exactly 6 rows.
- [ ] The search_decisions description has been updated (the "also call get_actions" line) and Brain – MCP has been republished.
- [ ] Run the drift workflow manually after ingesting. Keep that digest in #brain to show.
- [ ] Rehearse each question once in claude.ai. Click **Always allow** on the tool prompts so they don't appear on camera. Then **start a fresh chat** for the recording.
- [ ] Browser tabs, in order: (1) Drive "Brightfold – Drafts", (2) Slack #brain, (3) claude.ai new chat, (4) n8n with the three workflows listed, (5) Supabase table editor on the `brain` schema.
- [ ] Hide bookmarks and notifications, and zoom the browser to 125% so text is readable.
- [ ] **Keep the MCP URL off screen.** Don't open the MCP Server Trigger node or Claude's connector settings.

---

## 0:00–0:20 · The hook
**Screen:** Slack #brain, scrolled to the drift digest.

> "Every scale-up has the same problem. Decisions get made in meetings, actions get assigned, and three weeks later nobody remembers who owns what, or that the plan changed. I built a small 'org brain' that fixes that with tools a company already uses: Google Drive, Slack and Claude. This is a made-up 40-person hardware company called Brightfold, with real-looking data and some real-looking problems."

---

## 0:20–0:55 · Capture: notes in, structured records out
**Screen:** Drive, then Slack.

1. In Drive, open **2026-11-17 Leadership Weekly**, go to File → Make a copy, and set the folder to **Brightfold – Meeting Notes**.
   > "Someone drops their meeting notes into a shared folder. That's the only thing they have to do."
2. *(Cut the wait.)* Switch to Slack, where the review message has arrived.
   > "n8n picks the doc up and Claude pulls out the decisions, the actions with owners and due dates, and the open questions. It matches every owner to a real person. Before anything counts as confirmed, a human checks it here."
3. Point at a ⚠️ line if there is one, then click **✅ Looks right**.
   > "Owners are where AI extraction goes wrong, so a person approves every meeting. One click."

---

## 0:55–2:05 · Ask: answers with sources
**Screen:** claude.ai, fresh chat, connector on.

**Q1: the contradiction** (about 30s)
> Type: **"What did we decide about a second supplier for motor controllers?"**

Point at three things in the answer: the **12 Nov decision stands**, it **reversed the 8 Oct decision**, and **each part links to its source doc**.
> "It doesn't just find the decision. It notices the decision changed, tells me which one stands, and cites both meetings. That's the 'we already decided that, didn't we?' conversation, settled in five seconds."

Then click one of the source links so the Google Doc opens, and close it again.

**Q2: orphaned work** (about 20s). Skip this if Q1 already listed the open Ostra actions.
> Type: **"Is anyone still working on the old Ostra plan?"**

> "And here's the expensive part. Three people still have open actions for a plan that was cancelled a week ago, and one of them has left the company."

**Q3: what's stuck** (about 20s)
> Type: **"What's stuck right now?"**

Point at the overdue actions, the candidates stuck in hiring (Leo Hartmann and Maya Chen), and the POs with no owner or an owner who has left.
> "It's one question, but it pulls from meetings, the ATS and the ERP together."

---

## 2:05–2:30 · Drift: the brain reports without being asked
**Screen:** Slack #brain, on the drift digest.

> "You shouldn't have to ask, though. Every Monday at 8 a digest goes to Slack, grouped by person. Aisha has an overdue forecast. Sam and Marcus have candidates who have been waiting more than three weeks. Tomás left last month, and here's everything he still owns, with a suggested new owner."

Scroll slowly so the "Needs a new owner" section is visible.

---

## 2:30–2:55 · How it's built, and why it's safe
**Screen:** n8n workflow list, briefly; then Supabase table editor (`brain` schema).

> "Under the hood there are three n8n workflows and a Postgres database. The important design choice is that Claude never writes SQL and never touches the database directly. It can only call seven named, read-only questions, like 'who owns this' or 'what's overdue'. That's a governance boundary you can explain to a security team. Nothing is written without a human approving it in Slack, and every answer links back to its source."

---

## 2:55–3:00 · Close
**Screen:** back to the Claude answer from Q1.

> "It's a prototype on dummy data, built in about four days. The same pattern works on your real Drive, Slack and hiring and purchasing systems. Happy to walk through what it would look like for you."

---

## If something goes wrong while recording

| Problem | What to do |
|---|---|
| The Slack review message takes over a minute | Keep recording and cut the wait in editing. If it hasn't arrived after 3 minutes, check n8n Executions, then re-record that section on its own. |
| Claude answers without calling a tool | Say "check the brain" in the question, or start a new chat. |
| Claude asks permission for a tool | Click Always allow, then cut it in editing. |
| The connector stopped responding | That's the known n8n MCP bug. Unpublish and republish Brain – MCP, then start a new chat. |
| An answer cites the wrong doc or misses something | Don't fix it live. Note it, carry on, and re-record that question. |

## Points to have ready for the follow-up call (not in the video)

- **Production auth:** the prototype connector has no sign-in. A real deployment needs OAuth in front of the MCP endpoint, per-user permissions, and an audit log of tool calls.
- **Real systems:** the fake ATS and ERP tables would become syncs from the real systems, such as Teamtailor or their ERP, via n8n. The tool functions stay the same.
- **Cost:** the moving parts are n8n (a Cloud plan, or free self-hosted), the Supabase free or Pro tier, and pay-per-use Claude API calls for extraction and the digest.
- **Next step up:** if keyword search misses things on real data, add semantic search (pgvector). Add a "mark action done" tool, with a human approval step, so the brain stays current.
