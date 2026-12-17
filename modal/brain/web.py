"""The Slack interactivity endpoint: review buttons and the "Needs edit" correction form.

Flow
  ✅ Looks right  -> meeting marked confirmed, buttons replaced with "Confirmed by @you".
  ✏️ Needs edit   -> meeting marked needs_edit and a private form (Slack modal) opens for the clicker.
                     Saving it calls brain.correct_meeting(), which changes only the brain's copy and
                     logs every change in brain.corrections. The Google Doc is never touched.

Optional: set BRAIN_REVIEWERS (comma-separated Slack user ids) in the brain-slack secret to limit
who may confirm or correct. If unset, anyone who can see the message in #brain can review.
"""

import json
import logging
import os
from urllib.parse import parse_qs

from fastapi import FastAPI, Request, Response
from fastapi.responses import JSONResponse

from . import db, pipeline, slack

log = logging.getLogger("brain")


def _allowed(user_id: str) -> bool:
    reviewers = {u.strip() for u in os.environ.get("BRAIN_REVIEWERS", "").split(",") if u.strip()}
    return not reviewers or user_id in reviewers


def _missing(e: Exception) -> bool:
    return "no meeting" in str(e)


def _update_message(channel: str, ts: str, text: str, blocks: list[dict]) -> None:
    try:
        slack.update(channel, ts, text, blocks)
    except Exception:  # the database change is saved even if the message can't be redrawn
        log.exception("Could not update the Slack message")


def _confirm(payload: dict, action: dict) -> None:
    message = payload.get("message", {})
    blocks = message.get("blocks", [])
    try:
        status = pipeline.record_review(int(action["value"]), True)
        new_blocks = slack.reviewed_blocks(blocks, status, payload["user"]["id"])
    except Exception as e:
        if _missing(e):
            new_blocks = slack.reviewed_blocks(blocks, "missing", payload["user"]["id"])
        else:
            log.exception("Could not save the review")
            new_blocks = slack.failed_blocks(blocks)
    _update_message(payload["container"]["channel_id"], payload["container"]["message_ts"],
                    message.get("text", "Meeting reviewed"), new_blocks)


def _open_form(payload: dict, action: dict) -> None:
    # Slack's trigger_id expires after 3 seconds, so open a placeholder first and fill it in after.
    view = slack.views_open(payload["trigger_id"], slack.info_view("Correct meeting", "Loading the meeting…"))
    view_id = view["view"]["id"]
    meeting_id = int(action["value"])
    channel, ts = payload["container"]["channel_id"], payload["container"]["message_ts"]
    try:
        pipeline.record_review(meeting_id, False)
        r = db.meeting_review(meeting_id)
    except Exception as e:
        if _missing(e):
            slack.views_update(view_id, slack.info_view(
                "Correct meeting", "🗑️ This meeting is no longer in the brain (it was removed or was a duplicate)."))
            _update_message(channel, ts, "Meeting removed",
                            slack.reviewed_blocks(payload.get("message", {}).get("blocks", []), "missing",
                                                  payload["user"]["id"]))
            return
        raise
    slack.views_update(view_id, slack.correction_view(r, channel, ts))


def _save_form(payload: dict) -> Response:
    view = payload["view"]
    meta = json.loads(view.get("private_metadata") or "{}")
    user_id = payload["user"]["id"]
    if not _allowed(user_id):
        return JSONResponse({"response_action": "errors",
                             "errors": {"note": "You're not on the reviewer list for the brain."}})
    changes, note = slack.parse_correction(view)
    try:
        result = db.correct_meeting(int(meta["meeting_id"]), changes, note, user_id)
        r = db.meeting_review(int(meta["meeting_id"]))
    except Exception as e:
        log.exception("Could not save the correction")
        msg = "This meeting is no longer in the brain." if _missing(e) else \
            "Couldn't save the changes. Please try again in a minute."
        return JSONResponse({"response_action": "errors", "errors": {"note": msg}})
    _update_message(meta["channel"], meta["ts"], f"Meeting corrected: {r['title']}",
                    slack.corrected_blocks(r, user_id, result))
    return Response(status_code=200)  # an empty 200 closes the form


def slack_app() -> FastAPI:
    web = FastAPI(docs_url=None, redoc_url=None, openapi_url=None)

    @web.post("/slack/actions")
    async def actions(request: Request):
        body = await request.body()
        if not slack.verify(body, request.headers.get("X-Slack-Request-Timestamp"),
                            request.headers.get("X-Slack-Signature")):
            return Response(status_code=401)
        payload = json.loads(parse_qs(body.decode()).get("payload", ["{}"])[0])

        if payload.get("type") == "view_submission" and payload.get("view", {}).get("callback_id") == "review_correct":
            return _save_form(payload)

        for action in payload.get("actions", []):
            action_id = action.get("action_id")
            if action_id not in ("review_confirm", "review_edit"):
                continue
            user_id = payload["user"]["id"]
            if not _allowed(user_id):
                try:
                    slack.ephemeral(payload["container"]["channel_id"], user_id,
                                    "You're not on the reviewer list for the brain.")
                except Exception:
                    log.exception("Could not send the not-allowed note")
                continue
            if action_id == "review_confirm":
                _confirm(payload, action)
            else:
                try:
                    _open_form(payload, action)
                except Exception:
                    log.exception("Could not open the correction form")
                    try:
                        slack.ephemeral(payload["container"]["channel_id"], user_id,
                                        "⚠️ Couldn't open the correction form. Please click ✏️ Needs edit again.")
                    except Exception:
                        log.exception("Could not send the error note")
        return Response(status_code=200)

    return web
