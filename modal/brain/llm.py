"""The two Claude calls: meeting extraction and the drift digest."""

import json
from typing import Literal, Optional

import anthropic
from pydantic import BaseModel

MODEL = "claude-haiku-5-5"

EXTRACT_SYSTEM = """You extract structured records from internal meeting notes for Brightfold Robotics.

Rules:
- Only extract what the notes actually say. Never invent owners, dates or decisions.
- A decision is something the group agreed or chose, not a discussion point or opinion. Write each decision as one self-contained sentence that makes sense out of context (name the supplier/product/role explicitly, never "it" or "this").
- topic: 2-6 words naming what the decision is about, e.g. "Motor controller sourcing", "Freight forwarder", "Firmware salary band". Use the same wording for the same subject.
- An action is a task assigned to a person. owner = the person's name exactly as written in the notes (first name is fine). If no one is named, owner = null.
- due_date: ISO format YYYY-MM-DD. Resolve partial dates ("by 12 Dec", "Fri") relative to the meeting date; a day/month earlier than the meeting date belongs to the following year. If no date is given, null.
- status: "done" only if the notes explicitly say the action is already complete, otherwise "open".
- open_questions: unresolved questions raised in the meeting.
- meeting_date: the date of the meeting in YYYY-MM-DD.
- attendees: names as written.
- summary: 2-3 sentences."""

DIGEST_SYSTEM = """You write the Monday "drift check" digest for Brightfold Robotics' #brain Slack channel.

You get a JSON report with four lists: overdue_actions, action_owner_issues (open actions whose owner has left or couldn't be matched), stuck_candidates (in the same hiring stage for over 14 days) and po_issues (purchase orders with no owner, an owner who has left, or stuck in draft/approval).

Write the digest:
- Slack mrkdwn only: *bold*, bullets with "•", links as <url|short label>. No markdown headings (#), no tables.
- Start with one line: "*Drift check – <generated_on date>*" and a one-sentence overview (counts).
- Then group by WHO needs to act, one section per person, in bold. For each item: what it is, why it's flagged (e.g. "12 days overdue"), the concrete next step, and a source link.
- Items owned by someone who has left, or with no owner, go in a section "*Needs a new owner*", and suggest the most sensible person from the data (e.g. the supplier owner, the hiring manager, or Priya Raman as Head of Operations).
- For stuck candidates, the hiring manager is the person to act.
- Be brief: at most ~250 words. No preamble, no sign-off.
- If every list is empty, reply only with the date line followed by: Nothing has drifted this week. ✅
- Only use facts from the JSON. Never invent items."""


class Decision(BaseModel):
    topic: str
    decision: str
    rationale: Optional[str] = None


class Action(BaseModel):
    description: str
    owner: Optional[str]
    due_date: Optional[str]
    status: Literal["open", "done"]


class Meeting(BaseModel):
    title: str
    meeting_date: str
    attendees: list[str]
    summary: str
    decisions: list[Decision]
    actions: list[Action]
    open_questions: list[str]


class Refused(RuntimeError):
    pass


def _client() -> anthropic.Anthropic:
    return anthropic.Anthropic()  # reads ANTHROPIC_API_KEY


def extract_meeting(doc_title: str, text: str) -> dict:
    response = _client().messages.parse(
        model=MODEL,
        max_tokens=16000,
        system=EXTRACT_SYSTEM,
        messages=[{"role": "user",
                   "content": f"Meeting notes (Google Doc title: {doc_title}):\n\n{text}"}],
        output_format=Meeting,
    )
    if response.stop_reason == "refusal":
        raise Refused(f"Extraction refused for {doc_title!r}")
    if response.parsed_output is None:
        raise RuntimeError(f"No structured output for {doc_title!r} (stop_reason={response.stop_reason})")
    return response.parsed_output.model_dump()


def write_digest(report: dict) -> str:
    response = _client().messages.create(
        model=MODEL,
        max_tokens=4000,
        system=DIGEST_SYSTEM,
        messages=[{"role": "user",
                   "content": "Drift report JSON:\n\n" + json.dumps(report, indent=2, default=str)}],
    )
    if response.stop_reason == "refusal":
        raise Refused("Digest refused")
    return "".join(b.text for b in response.content if b.type == "text").strip()
