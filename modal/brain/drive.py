"""Read-only access to the watched Google Drive folder, via the service account."""

import json
import os

GOOGLE_DOC = "application/vnd.google-apps.document"


def _api():
    from google.oauth2 import service_account
    from googleapiclient.discovery import build

    info = json.loads(os.environ["GOOGLE_SERVICE_ACCOUNT_JSON"])
    creds = service_account.Credentials.from_service_account_info(
        info, scopes=["https://www.googleapis.com/auth/drive.readonly"])
    return build("drive", "v3", credentials=creds, cache_discovery=False)


def list_docs(folder_id: str) -> list[dict]:
    """Google Docs directly inside the folder, oldest first."""
    api = _api()
    docs, page = [], None
    while True:
        resp = api.files().list(
            q=f"'{folder_id}' in parents and mimeType='{GOOGLE_DOC}' and trashed=false",
            fields="nextPageToken, files(id, name, createdTime, webViewLink)",
            orderBy="createdTime", pageSize=100, pageToken=page,
            supportsAllDrives=True, includeItemsFromAllDrives=True,
        ).execute()
        docs += resp.get("files", [])
        page = resp.get("nextPageToken")
        if not page:
            return docs


def doc_text(file_id: str) -> str:
    data = _api().files().export_media(fileId=file_id, mimeType="text/plain").execute()
    return data.decode("utf-8-sig") if isinstance(data, bytes) else data
