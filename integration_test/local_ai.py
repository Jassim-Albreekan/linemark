"""Our cloud function on this computer, with a stand-in for OpenAI and OpenRouter. It costs nothing.

firebase emulators:start --project demo-aia --only auth,firestore
functions/venv/Scripts/python integration_test/local_ai.py
"""

import os
import sys
import threading
from pathlib import Path

import google.auth
from google.auth.credentials import AnonymousCredentials

ROOT = Path(__file__).parent.parent
sys.path[:0] = [str(ROOT / "functions" / "tests"), str(ROOT / "functions")]
from fake_openai import FakeOpenAI  # noqa: E402

fake = FakeOpenAI()
fake.pause = 0.05  # so that a person, or a test, can see the answer being written
threading.Thread(target=fake.serve_forever, daemon=True).start()
os.environ |= {"GCLOUD_PROJECT": "demo-aia", "GOOGLE_CLOUD_PROJECT": "demo-aia", "OPENAI_API_KEY": "test",
               "OPENROUTER_API_KEY": "test", "OPENAI_BASE_URL": fake.url, "OPENROUTER_BASE_URL": fake.url}
os.environ.setdefault("FIRESTORE_EMULATOR_HOST", "127.0.0.1:8080")
os.environ.setdefault("FIREBASE_AUTH_EMULATOR_HOST", "127.0.0.1:9099")
google.auth.default = lambda **_: (AnonymousCredentials(), "demo-aia")

from werkzeug.serving import run_simple  # noqa: E402
import flask  # noqa: E402
import main  # noqa: E402

app = flask.Flask("local")


@app.route("/<project>/<region>/ai/<path:call>", methods=["GET", "POST"])
def ai(project: str, region: str, call: str):
    environ = {**flask.request.environ, "PATH_INFO": f"/{call}"}  # as Firebase gives it to the function
    with app.request_context(environ):
        return main.ai(flask.request._get_current_object())


if __name__ == "__main__":
    run_simple("127.0.0.1", 5001, app, threaded=True)
