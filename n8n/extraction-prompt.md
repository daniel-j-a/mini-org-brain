# Ingest: LLM extraction step

Use a **Basic LLM Chain** node with the **Anthropic Chat Model** (`claude-haiku-5-5`, temperature 0) and turn on **Require Specific Output Format**, using a **Structured Output Parser**.

## System message

```
You extract structured records from internal meeting notes for Brightfold Robotics.

Rules:
- Only extract what the notes actually say. Never invent owners, dates or decisions.
- A decision is something the group agreed or chose, not a discussion point or opinion.
  Write each decision as one self-contained sentence that makes sense out of context
  (name the supplier/product/role explicitly, never "it" or "this").
- topic: 2–6 words naming what the decision is about, e.g. "Motor controller sourcing",
  "Freight forwarder", "Firmware salary band". Use the same wording for the same subject.
- An action is a task assigned to a person. owner = the person's name exactly as written
  in the notes (first name is fine). If no one is named, owner = null.
- due_date: ISO format YYYY-MM-DD. Resolve partial dates ("by 12 Dec", "Fri") relative to the
  meeting date; a day/month earlier than the meeting date belongs to the following year.
  If no date is given, null.
- status: "done" only if the notes explicitly say the action is already complete, otherwise "open".
- open_questions: unresolved questions raised in the meeting.
- meeting_date: the date of the meeting in YYYY-MM-DD.
- attendees: names as written.
- summary: 2–3 sentences.
```

## User message (expression)

```
Meeting notes (Google Doc title: {{ $json.name ?? $('Google Drive Trigger').item.json.name }}):

{{ $json.content }}
```

Adjust the field names to match what your **Google Docs → Get** node outputs. With "Simplify" on it's usually `content`.

## Structured Output Parser: JSON schema

```json
{
  "type": "object",
  "properties": {
    "title":        { "type": "string" },
    "meeting_date": { "type": "string", "description": "YYYY-MM-DD" },
    "attendees":    { "type": "array", "items": { "type": "string" } },
    "summary":      { "type": "string" },
    "decisions": {
      "type": "array",
      "items": {
        "type": "object",
        "properties": {
          "topic":     { "type": "string" },
          "decision":  { "type": "string" },
          "rationale": { "type": ["string", "null"] }
        },
        "required": ["topic", "decision"]
      }
    },
    "actions": {
      "type": "array",
      "items": {
        "type": "object",
        "properties": {
          "description": { "type": "string" },
          "owner":       { "type": ["string", "null"] },
          "due_date":    { "type": ["string", "null"], "description": "YYYY-MM-DD" },
          "status":      { "type": "string", "enum": ["open", "done"] }
        },
        "required": ["description", "owner", "due_date", "status"]
      }
    },
    "open_questions": { "type": "array", "items": { "type": "string" } }
  },
  "required": ["title", "meeting_date", "attendees", "summary", "decisions", "actions", "open_questions"]
}
```

## Building the payload for `brain.ingest_meeting`

Add a **Code** node (Run once for each item) after the chain:

```js
const out = $json.output;                       // structured parser output
const file = $('Google Drive Trigger').item.json;
const doc = $('Get a document').item.json;      // rename to your Docs node name

return {
  json: {
    payload: {
      ...out,
      source_doc_id: file.id,
      source_url: `https://docs.google.com/document/d/${file.id}/edit`,
      raw_text: doc.content,
    },
  },
};
```

Then add a **Postgres** node (Execute Query):

```sql
select brain.ingest_meeting($1::jsonb) as result;
```

Set Query Parameters to `{{ JSON.stringify($json.payload) }}`.

## Slack summary (Send and Wait for Response, approval)

```
*New meeting ingested:* {{ $json.result.title }} ({{ $json.result.meeting_date }})
<{{ $json.result.source_url }}|Open doc>

*Decisions*
{{ $json.result.decisions.map(d => '• ' + d.decision).join('\n') }}

*Actions*
{{ $json.result.actions.map(a => '• ' + a.description + ' → ' + a.owner + (a.due_date ? ' (due ' + a.due_date + ')' : '') + (a.owner_status !== 'active' ? ' ⚠️ ' + a.owner_status : '')).join('\n') }}

{{ $json.result.unmatched_owners.length ? '⚠️ Could not match owners: ' + $json.result.unmatched_owners.join(', ') : '' }}
{{ $json.result.owners_who_have_left.length ? '⚠️ Assigned to people who have left: ' + $json.result.owners_who_have_left.join(', ') : '' }}
```

Approve → `select brain.set_meeting_review({{ meeting_id }}, 'confirmed')`, and reject → `'needs_edit'`. The function also accepts the node's `true`/`false` approval output directly.
