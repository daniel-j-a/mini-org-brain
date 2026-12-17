"""
Mini Org Brain on Modal (replaces the three n8n workflows).

  ingest          every 2 minutes: ingests any Google Doc in the watched Drive folder that isn't in the
                  database yet, then posts a review message with buttons to #brain.
  drift           Mondays 08:00 Europe/London: drift_report() -> Claude Haiku digest -> #brain.
  slack_actions   POST endpoint Slack calls when someone clicks ✅ / ✏️ (signature checked). ✏️ opens a
                  private correction form; saving it calls brain.correct_meeting() (audit-logged).
  mcp             Claude's custom connector: 7 read-only tools at https://<mcp url>/<MCP_PATH_TOKEN>/mcp

Secrets (Modal dashboard → Secrets):
  brain-db          DATABASE_URL          Supabase session pooler URI
  brain-llm         ANTHROPIC_API_KEY
  brain-slack       SLACK_BOT_TOKEN, SLACK_SIGNING_SECRET
  brain-mcp         MCP_PATH_TOKEN        long random string, the secret part of the connector URL
  google-drive-sa   GOOGLE_SERVICE_ACCOUNT_JSON   (the Drive folder is shared
                                                   with this service account as Viewer)

Deploy:          modal deploy modal_app.py
Ingest now:      modal run modal_app.py::ingest
Digest now:      modal run modal_app.py::drift
"""

import modal

APP_NAME = "mini-org-brain"
DRIVE_FOLDER_ID = "CHANGE-ME-drive-folder-id"  # "Brightfold – Meeting Notes"
SLACK_CHANNEL = "CHANGE-ME-slack-channel-id"                          # #brain

app = modal.App(APP_NAME)

image = (
    modal.Image.debian_slim(python_version="3.11")
    .pip_install(
        "anthropic==2.17.0",
        "mcp==2.3.0",
        "psycopg[binary]==3.3.9",
        "google-api-python-client==2.203.0",
        "google-auth==2.63.3",
        "requests==2.34.2",
        "fastapi[standard]==0.165.2",
    )
    .add_local_python_source("brain")
)

DB = modal.Secret.from_name("brain-db")
LLM = modal.Secret.from_name("brain-llm")
SLACK = modal.Secret.from_name("brain-slack")
MCP = modal.Secret.from_name("brain-mcp")
DRIVE = modal.Secret.from_name("google-drive-sa")

failures = modal.Dict.from_name(f"{APP_NAME}-ingest-failures", create_if_missing=True)


@app.function(image=image, secrets=[DB, LLM, SLACK, DRIVE], timeout=900, max_containers=1,
              schedule=modal.Cron("*/2 * * * *"))
def ingest() -> dict:
    """max_containers=1: two runs can never pick up the same doc."""
    from brain import pipeline
    summary = pipeline.ingest_new(DRIVE_FOLDER_ID, SLACK_CHANNEL, failures)
    print(summary)
    return summary


@app.function(image=image, secrets=[DB, LLM, SLACK], timeout=300,
              schedule=modal.Cron("0 8 * * 1", timezone="Europe/London"))
def drift() -> str:
    from brain import pipeline
    digest = pipeline.drift(SLACK_CHANNEL)
    print(digest)
    return digest


# Kept warm for 20 minutes after a click: Slack gives a button click only 3 seconds to open the form.
@app.function(image=image, secrets=[DB, SLACK], scaledown_window=1200)
@modal.asgi_app(label=f"{APP_NAME}-slack")
def slack_actions():
    from brain import web
    return web.slack_app()


@app.function(image=image, secrets=[DB, MCP])
@modal.concurrent(max_inputs=20)
@modal.asgi_app(label=f"{APP_NAME}-mcp")
def mcp():
    import os

    from brain import tools
    return tools.asgi_app(os.environ["MCP_PATH_TOKEN"])
