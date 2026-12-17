"""Slack: post messages, the review buttons, and verifying button clicks."""

import hashlib
import hmac
import json
import os
import time

import requests

API = "https://slack.com/api/"


def _call(method: str, payload: dict) -> dict:
    resp = requests.post(API + method, json=payload, timeout=20, headers={
        "Authorization": f"Bearer {os.environ['SLACK_BOT_TOKEN']}",
        "Content-Type": "application/json; charset=utf-8"})
    data = resp.json()
    if not data.get("ok"):
        raise RuntimeError(f"Slack {method} failed: {data.get('error')}")
    return data


def post(channel: str, text: str, blocks: list | None = None) -> dict:
    payload = {"channel": channel, "text": text, "unfurl_links": False, "unfurl_media": False}
    if blocks:
        payload["blocks"] = blocks
    return _call("chat.postMessage", payload)


def update(channel: str, ts: str, text: str, blocks: list) -> dict:
    return _call("chat.update", {"channel": channel, "ts": ts, "text": text, "blocks": blocks})


def views_open(trigger_id: str, view: dict) -> dict:
    return _call("views.open", {"trigger_id": trigger_id, "view": view})


def views_update(view_id: str, view: dict) -> dict:
    return _call("views.update", {"view_id": view_id, "view": view})


def ephemeral(channel: str, user: str, text: str) -> dict:
    return _call("chat.postEphemeral", {"channel": channel, "user": user, "text": text})


def review_text(r: dict) -> str:
    """The summary of one ingested meeting, in Slack mrkdwn (same content as the n8n version)."""
    lines = [f"*New meeting ingested:* {r['title']} ({r['meeting_date']})",
             f"<{r['source_url']}|Open the doc>", "", "*Decisions*"]
    lines += [f"• {d['decision']}" for d in r["decisions"]] or ["_none_"]
    lines += ["", "*Actions*"]
    for a in r["actions"]:
        line = f"• {a['description']} → {a['owner']}"
        line += f" (due {a['due_date']})" if a.get("due_date") else " (no date)"
        if a.get("owner_status") != "active":
            line += f" ⚠️ {a.get('owner_status')}"
        lines.append(line)
    if not r["actions"]:
        lines.append("_none_")
    if r.get("open_questions"):
        lines += ["", "*Open questions*"] + [f"• {q}" for q in r["open_questions"]]
    if r.get("unmatched_owners"):
        lines += ["", "⚠️ Could not match owners: " + ", ".join(r["unmatched_owners"])]
    if r.get("owners_who_have_left"):
        lines += ["", "⚠️ Assigned to people who have left: " + ", ".join(r["owners_who_have_left"])]
    return "\n".join(lines)


def _section(text: str) -> list[dict]:
    # Slack caps a section's text at 3000 characters, so long summaries are split.
    chunks, current = [], ""
    for line in text.split("\n"):
        if len(current) + len(line) + 1 > 2900:
            chunks.append(current)
            current = ""
        current += line + "\n"
    chunks.append(current)
    return [{"type": "section", "text": {"type": "mrkdwn", "text": c.strip() or " "}} for c in chunks]


def review_blocks(r: dict) -> list[dict]:
    mid = str(r["meeting_id"])
    return _section(review_text(r)) + [
        {"type": "section", "text": {"type": "mrkdwn", "text": "*Are the owners and dates right?*"}},
        {"type": "actions", "block_id": "review", "elements": [
            {"type": "button", "action_id": "review_confirm", "value": mid, "style": "primary",
             "text": {"type": "plain_text", "text": "✅ Looks right"}},
            {"type": "button", "action_id": "review_edit", "value": mid,
             "text": {"type": "plain_text", "text": "✏️ Needs edit"}},
        ]},
    ]


def reviewed_blocks(original: list[dict], status: str, user_id: str) -> list[dict]:
    """The original message with the buttons swapped for who reviewed it and how."""
    kept = [b for b in original if b.get("block_id") != "review"
            and b.get("text", {}).get("text") != "*Are the owners and dates right?*"]
    if status == "missing":
        text = "🗑️ This meeting is no longer in the brain (it was removed or was a duplicate)."
    else:
        label = "✅ Confirmed" if status == "confirmed" else "✏️ Marked as needing an edit"
        text = f"{label} by <@{user_id}>"
    return kept + [{"type": "context", "elements": [{"type": "mrkdwn", "text": text}]}]


def failed_blocks(original: list[dict]) -> list[dict]:
    """The original message, buttons kept, with a note that saving the review failed."""
    kept = [b for b in original if b.get("block_id") != "review_error"]
    return kept + [{"type": "context", "block_id": "review_error", "elements": [
        {"type": "mrkdwn", "text": "⚠️ Couldn't save this review. Please try again in a minute."}]}]


def verify(body: bytes, timestamp: str | None, signature: str | None) -> bool:
    """Check Slack's request signature (https://api.slack.com/authentication/verifying-requests-from-slack)."""
    secret = os.environ.get("SLACK_SIGNING_SECRET", "")
    if not (secret and timestamp and signature):
        return False
    try:
        if abs(time.time() - int(timestamp)) > 300:
            return False
    except ValueError:
        return False
    base = b"v0:" + timestamp.encode() + b":" + body
    expected = "v0=" + hmac.new(secret.encode(), base, hashlib.sha256).hexdigest()
    return hmac.compare_digest(expected, signature)


# --- The "Needs edit" correction form (a Slack modal, visible only to the person who clicked) ---

MAX_FORM_ACTIONS = 24  # Slack allows 100 blocks per modal; each action uses 4


def _plain(text: str) -> dict:
    return {"type": "plain_text", "text": text}


def info_view(title: str, text: str) -> dict:
    """A modal with just a message (loading, or an error)."""
    return {"type": "modal", "title": _plain(title), "close": _plain("Close"),
            "blocks": [{"type": "section", "text": {"type": "mrkdwn", "text": text}}]}


def correction_view(r: dict, channel: str, ts: str) -> dict:
    """The form: per action, an owner picker, a date picker and a remove box, plus a note."""
    options = [{"text": _plain(p["name"][:75]), "value": str(p["id"])} for p in r["people"]][:100]
    blocks = [{"type": "section", "text": {"type": "mrkdwn", "text":
               f"*{r['title']}* ({r['meeting_date']})\n"
               "Change only what's wrong; anything left blank stays as it is. Changes are saved in the brain "
               "with your name. The Google Doc isn't edited."}}]
    actions = r["actions"][:MAX_FORM_ACTIONS]
    for i, a in enumerate(actions, 1):
        aid = a["action_id"]
        now = a["owner"] + (f" ⚠️ {a['owner_status']}" if a.get("owner_status") != "active" else "")
        blocks += [
            {"type": "divider"},
            {"type": "section", "text": {"type": "mrkdwn", "text":
             f"*{i}. {a['description'][:2500]}*\nNow: {now} · due {a.get('due_date') or 'no date'}"}},
            {"type": "input", "block_id": f"owner_{aid}", "optional": True, "label": _plain("Change owner to"),
             "element": {"type": "static_select", "action_id": "v", "options": options,
                         "placeholder": _plain("Keep current owner")}},
            {"type": "input", "block_id": f"due_{aid}", "optional": True, "label": _plain("Change due date to"),
             "element": {"type": "datepicker", "action_id": "v", "placeholder": _plain("Keep current date")}},
            {"type": "input", "block_id": f"remove_{aid}", "optional": True, "label": _plain("Remove"),
             "element": {"type": "checkboxes", "action_id": "v", "options": [
                 {"text": _plain("This isn't a real action, remove it"), "value": "remove"}]}},
        ]
    if not actions:
        blocks.append({"type": "section", "text": {"type": "mrkdwn", "text": "_This meeting has no actions._"}})
    if len(r["actions"]) > MAX_FORM_ACTIONS:
        blocks.append({"type": "context", "elements": [{"type": "mrkdwn", "text":
                       f"Showing the first {MAX_FORM_ACTIONS} of {len(r['actions'])} actions."}]})
    blocks += [{"type": "divider"},
               {"type": "input", "block_id": "note", "optional": True,
                "label": _plain("What was wrong? (optional, kept in the audit log)"),
                "element": {"type": "plain_text_input", "action_id": "v", "multiline": True, "max_length": 1000}}]
    return {"type": "modal", "callback_id": "review_correct",
            "private_metadata": json.dumps({"meeting_id": r["meeting_id"], "channel": channel, "ts": ts}),
            "title": _plain("Correct meeting"), "submit": _plain("Save"), "close": _plain("Cancel"),
            "blocks": blocks}


def parse_correction(view: dict) -> tuple[list[dict], str]:
    """Turn the submitted form into [{action_id, owner_id?, due_date?, remove?}] and the note."""
    values = view.get("state", {}).get("values", {})
    changes: dict[int, dict] = {}
    for block_id, inputs in values.items():
        kind, _, aid = block_id.partition("_")
        if not aid.isdigit():
            continue
        el = inputs.get("v", {})
        if kind == "owner" and el.get("selected_option"):
            changes.setdefault(int(aid), {})["owner_id"] = int(el["selected_option"]["value"])
        elif kind == "due" and el.get("selected_date"):
            changes.setdefault(int(aid), {})["due_date"] = el["selected_date"]
        elif kind == "remove" and el.get("selected_options"):
            changes.setdefault(int(aid), {})["remove"] = True
    note = (values.get("note", {}).get("v", {}).get("value") or "").strip()
    return [{"action_id": aid, **c} for aid, c in changes.items()], note


def corrected_blocks(r: dict, user_id: str, result: dict) -> list[dict]:
    """The review message redrawn from the corrected data. The note itself stays out of the channel."""
    n = result.get("changes", 0)
    label = f"✏️ Corrected by <@{user_id}> · {n} change{'s' if n != 1 else ''}" if n else \
        f"✅ Checked by <@{user_id}>, no changes needed"
    if result.get("note_saved"):
        label += " · note saved"
    return _section(review_text(r)) + [{"type": "context", "elements": [{"type": "mrkdwn", "text": label}]}]
