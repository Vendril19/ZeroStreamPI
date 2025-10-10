#!/usr/bin/env python3
from flask import Flask, request, redirect
import os
AP_IP = os.getenv("ZS_AP_IP","10.10.0.1")
app = Flask(__name__)

@app.route("/", defaults={"path": ""})
@app.route("/<path:path>")
def to_https(path):
    host = request.headers.get("Host", f"{AP_IP}")
    host = host.split(":")[0]
    return redirect(f"https://{host}/{path}", code=301)

if __name__ == "__main__":
    app.run(host="0.0.0.0", port=80)
