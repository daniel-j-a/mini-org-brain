"""Ingest and drift jobs. Kept free of Modal imports so they can be tested locally."""

import logging

from . import db, drive, llm, slack

log = logging.getLogger("brain")

MAX_ATTEMPTS = 3  # stop retrying a doc that keeps failing, so a broken doc doesn't burn API calls forever


def build_payload(doc: dict, text: str, extracted: dict) -> dict:
    return {
        **extracted,
        "title": extracted.get("title") or doc["name"],
        "source_doc_id": doc["id"],
        "source_url": f"https://docs.google.com/document/d/{doc['id']}/edit",
        "raw_text": text,
    }


def ingest_doc(doc: dict, channel: str, text: str | None = None, extracted: dict | None = None) -> dict:
    """Extract one doc, save it, and post the review message. text/extracted can be passed in for tests."""
    text = drive.doc_text(doc["id"]) if text is None else text
    extracted = llm.extract_meeting(doc["name"], text) if extracted is None else extracted
    result = db.ingest_meeting(build_payload(doc, text, extracted))
    slack.post(channel, f"New meeting ingested: {result['title']}", slack.review_blocks(result))
    return result


def ingest_new(folder_id: str, channel: str, failures) -> dict:
    """Ingest every Google Doc in the folder that isn't in the database yet.

    `failures` is a dict-like (a modal.Dict on Modal) mapping doc id -> failed attempts."""
    done = db.ingested_doc_ids()
    new = [d for d in drive.list_docs(folder_id) if d["id"] not in done]
    summary = {"new": len(new), "ingested": [], "failed": [], "skipped": []}
    for doc in new:
        attempts = failures.get(doc["id"], 0)
        if attempts >= MAX_ATTEMPTS:
            summary["skipped"].append(doc["name"])
            continue
        try:
            result = ingest_doc(doc, channel)
            summary["ingested"].append(result["title"])
            failures.pop(doc["id"], None)
        except Exception as exc:  # one bad doc must not stop the others
            log.exception("Ingest failed for %s", doc["name"])
            failures[doc["id"]] = attempts + 1
            summary["failed"].append(doc["name"])
            if attempts + 1 >= MAX_ATTEMPTS:
                try:
                    slack.post(channel, f"⚠️ Couldn't ingest *{doc['name']}* after {MAX_ATTEMPTS} tries "
                                        f"({type(exc).__name__}). Check the Modal logs.")
                except Exception:
                    log.exception("Could not post the failure notice")
    return summary


def record_review(meeting_id: int, approved: bool) -> str:
    return db.set_meeting_review(meeting_id, "confirmed" if approved else "needs_edit")


def drift(channel: str) -> str:
    digest = llm.write_digest(db.drift_report())
    slack.post(channel, digest)
    return digest
