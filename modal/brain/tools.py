"""Claude's MCP tools. Each one calls a single named, read-only SQL function: Claude never writes SQL."""

from mcp.server.mcpserver import MCPServer
from mcp.server.transport_security import TransportSecuritySettings
from mcp.types import ToolAnnotations

from . import db

CITE = " Every result has a source_url: always cite it to the user."
AS_OF = (" Results come wrapped as {as_of, results}: as_of is today's date in the brain. Judge overdue, "
         "due soon and days in stage against as_of, never against your own clock.")
READ_ONLY = ToolAnnotations(readOnlyHint=True, destructiveHint=False, idempotentHint=True, openWorldHint=False)

server = MCPServer(
    "mini-org-brain",
    instructions=("Answers questions about Brightfold Robotics' meetings, decisions, actions, hiring "
                  "pipeline and purchase orders. All tools are read-only. Always cite source_url. "
                  "The brain runs on its own date: every result includes as_of, and that is 'today' for "
                  "every answer, even if your own clock says otherwise. Work out overdue and 'due soon' "
                  "from as_of (or use days_overdue and days_in_status as returned). Answer only from what "
                  "the tools return: don't add status from earlier chats, memory or other tasks."),
)


def _as_of(results) -> dict:
    """Wraps results with the brain's date, so Claude reasons from it instead of the real one."""
    return {"as_of": str(db.scalar("select brain.today()")), "results": results}


@server.tool(annotations=READ_ONLY, description=(
    "Search decisions made in company meetings. Use for 'what did we decide about X'. Pass 2-6 keywords "
    "(e.g. 'second supplier motor controllers'), not a full sentence. Returns all matching decisions with "
    "date and meeting. If several decisions on the same topic disagree, the most recent one stands: tell "
    "the user about the conflict and name both meetings. When a later decision reverses an earlier one, "
    "also call get_actions or who_owns with the topic's key names (e.g. the supplier) and point out any "
    "open actions that still follow the old decision." + CITE + AS_OF))
def search_decisions(query: str) -> dict:
    return _as_of(db.rows("select * from brain.search_decisions(%s)", (query,)))


@server.tool(annotations=READ_ONLY, description=(
    "Find meetings by keyword. Use for 'where is X discussed' or 'which meeting talked about Y'. Returns "
    "meeting_id, title, date and summary; call get_meeting with the meeting_id for full detail." + CITE + AS_OF))
def search_meetings(query: str) -> dict:
    return _as_of(db.rows("select * from brain.search_meetings(%s)", (query,)))


@server.tool(annotations=READ_ONLY, description=(
    "List action items from meetings. All filters are optional; leave a filter empty to not filter on it. "
    "owner = a person's name (first name works). status = open, in_progress, done or cancelled. "
    "overdue = 'true' for only overdue actions, 'false' for only not-overdue. owner_status 'left' means the "
    "owner has left the company; 'unmatched' means the name in the notes did not match a known person." + CITE + AS_OF))
def get_actions(owner: str = "", status: str = "", overdue: str = "") -> dict:
    return _as_of(db.rows("select * from brain.get_actions(%s, %s, %s)", (owner, status, overdue)))


@server.tool(annotations=READ_ONLY, description=(
    "Find who owns something: a supplier relationship, a purchase order, an open hiring role, or an open "
    "action. Pass the name of the thing (e.g. 'Ostra', 'PO-26-0109', 'firmware engineer'). owner_status "
    "'left' means that person has left the company, so the item is effectively orphaned." + CITE + AS_OF))
def who_owns(entity: str) -> dict:
    return _as_of(db.rows("select * from brain.who_owns(%s)", (entity,)))


@server.tool(annotations=READ_ONLY, description=(
    "Recruiting pipeline status from the ATS. Pass a candidate name or a role name; leave empty to list all "
    "active candidates. is_stuck = true means the candidate has been in the same stage for more than 14 "
    "days." + CITE + AS_OF))
def candidate_status(name_or_role: str = "") -> dict:
    return _as_of(db.rows("select * from brain.candidate_status(%s)", (name_or_role,)))


@server.tool(annotations=READ_ONLY, description=(
    "Look up purchase orders from the ERP by PO number (e.g. PO-26-0109), supplier name, or description "
    "keyword; leave empty for all open POs. flags lists problems: no owner, owner has left, or stale (stuck "
    "in draft/awaiting approval for over 14 days)." + CITE + AS_OF))
def po_lookup(query: str = "") -> dict:
    return _as_of(db.rows("select * from brain.po_lookup(%s)", (query,)))


@server.tool(annotations=READ_ONLY, description=(
    "Get one meeting in full: attendees, summary, decisions, actions with owners and due dates, and open "
    "questions. Needs a numeric meeting_id from search_meetings, search_decisions or get_actions." + CITE + AS_OF))
def get_meeting(meeting_id: int) -> dict:
    return _as_of(db.scalar("select brain.get_meeting(%s::bigint)", (meeting_id,)) or {
        "error": f"No meeting with id {meeting_id}"})


def asgi_app(path_token: str):
    """Streamable-HTTP MCP endpoint at /<path_token>/mcp.

    Host-header protection is off because Modal serves this on its own domain; the long random path
    token is what keeps the endpoint private (Claude's connector here uses no sign-in)."""
    return server.streamable_http_app(
        streamable_http_path=f"/{path_token}/mcp",
        stateless_http=True,
        json_response=True,
        transport_security=TransportSecuritySettings(enable_dns_rebinding_protection=False),
    )
