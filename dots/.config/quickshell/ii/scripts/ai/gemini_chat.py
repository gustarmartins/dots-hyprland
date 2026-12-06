"""Send one sidebar request over HTTPS. Read the request and credentials from stdin."""
import json
import mimetypes
import os
from pathlib import Path
import re
import sys
import time
from urllib.parse import urlsplit

import requests

ORIGIN = "https://generativelanguage.googleapis.com"
MODELS = {"gemini-4-hydrogen", "gemini-4-neon"}


def checked(response):
    if response.status_code // 100 != 2:
        try:
            detail = response.json()["error"]["message"]
        except (ValueError, KeyError, TypeError):
            detail = response.reason
        raise ValueError(f"Google API {response.status_code}: {detail}")
    return response


def upload(session, path):
    path = Path(path)
    if not path.is_file():
        raise ValueError("Attachment is no longer a regular file.")
    mime = mimetypes.guess_type(path)[0] or "application/octet-stream"
    with path.open("rb") as source:
        headers = {"X-Goog-Upload-Protocol": "resumable", "X-Goog-Upload-Command": "start",
                   "X-Goog-Upload-Header-Content-Length": str(os.fstat(source.fileno()).st_size),
                   "X-Goog-Upload-Header-Content-Type": mime}
        start = checked(session.post(ORIGIN + "/upload/v1beta/files", headers=headers,
                                     json={"file": {"display_name": path.name}}, timeout=30, allow_redirects=False))
        url = start.headers.get("X-Goog-Upload-URL", "")
        if urlsplit(url)[:2] != ("https", "generativelanguage.googleapis.com"):
            raise ValueError("Unexpected upload destination.")
        headers = {"X-Goog-Upload-Offset": "0", "X-Goog-Upload-Command": "upload, finalize"}
        info = checked(session.post(url, headers=headers, data=source, timeout=(15, 900),
                                    allow_redirects=False)).json()["file"]
    deadline = time.monotonic() + 900
    while info.get("state") == "PROCESSING" and time.monotonic() < deadline:
        name = info["name"]
        if not re.fullmatch(r"files/[A-Za-z0-9_-]+", name):
            raise ValueError("Invalid file identifier from Google.")
        time.sleep(2)
        info = checked(session.get(ORIGIN + "/v1beta/" + name, timeout=30, allow_redirects=False)).json()
    if info.get("state") != "ACTIVE":
        raise ValueError("Google could not finish processing the attachment.")
    return {"uri": info["uri"], "mimeType": info.get("mimeType", mime)}


def run(job, session, emit):
    model = job["model"]
    if model not in MODELS:
        raise ValueError("Unknown Gemini 4 model.")
    session.headers.update({"x-goog-api-key": job["key"]})
    body = job["body"]
    if job.get("file"):
        item = upload(session, job["file"])
        body["contents"][-1]["parts"].insert(0, {"fileData": {"fileUri": item["uri"], "mimeType": item["mimeType"]}})
        emit({"uploadedFile": item})
    url = f"{ORIGIN}/v1beta/models/{model}:streamGenerateContent?alt=sse"
    with session.post(url, json=body, stream=True, timeout=(15, 900), allow_redirects=False) as response:
        checked(response)
        data = []
        finished = False
        for line in response.iter_lines(chunk_size=2048):
            if line.startswith(b"data:"):
                data.append(line[5:].lstrip())
            elif not line and data:
                event = json.loads(b"\n".join(data))
                emit(event)
                finished |= bool(event.get("error") or event.get("promptFeedback", {}).get("blockReason")
                                 or any(c.get("finishReason") for c in event.get("candidates", [])))
                data.clear()
        if not finished:
            raise ValueError("The Gemini stream ended before a finish event.")


if __name__ == "__main__":
    try:
        with requests.Session() as client:
            run(json.loads(sys.stdin.readline()), client,
                lambda event: print("data: " + json.dumps(event), flush=True))
    except (KeyError, OSError, ValueError, requests.RequestException) as error:
        # Network exceptions can include the opaque resumable upload URL.
        detail = type(error).__name__ if isinstance(error, requests.RequestException) else str(error)
        print("data: " + json.dumps({"error": {"message": detail}}), flush=True)
        sys.exit(1)
