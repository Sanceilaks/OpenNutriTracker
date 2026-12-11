# LAN sync API

Optional, opt-in push from the phone to a small HTTP sink you run on your
Wi‑Fi (homelab, Grafana feeder, etc.). Nothing is sent until **Settings →
LAN sync** is enabled. The sink never talks back into the app — this is a
one-way POST.

Default port: **1482**. Path prefix: `/nutritracker`.

## Endpoints the sink must implement

### `GET /nutritracker/health`

Used for discovery and connectivity checks.

**Response** `200 application/json`:

```json
{
  "service": "opennutritracker-lan-sink",
  "version": 1
}
```

`service` must match exactly. Extra fields are ignored. Any other status
or body means "not a sink".

### `POST /nutritracker`

Receives one diary snapshot for the active profile.

**Request** `application/json; charset=utf-8` — see [Payload](#payload).

**Response** any `2xx` (empty body is fine). Non-2xx is treated as failure;
the phone keeps the previous last-host cache and retries later.

## Discovery

When the host field in Settings is empty, the phone:

1. Probes the last successful `host:port` (if any);
2. Otherwise scans its private IPv4 `/24` (RFC1918 only) for a host that
   answers the health endpoint on the configured port.

When the host field is set (`192.168.1.10` or `192.168.1.10:1482`), that
address is tried first and the subnet scan is still used as a fallback if
it does not answer.

Automatic pushes run when the app is opened / resumed and about every 15
minutes while it stays in the foreground, with a minimum gap of 5 minutes
between successes. **Sync now** ignores the gap.

## Payload

```jsonc
{
  "schemaVersion": 1,
  "service": "opennutritracker-lan-sink",
  "sentAt": "2026-04-11T12:34:56.000Z",
  "deviceId": "uuid-stable-per-install",
  "profile": { "id": "profile-uuid", "name": "Me" },
  "lookbackDays": 30,
  "snapshot": {
    "intakes": [ /* same shape as export user_intake.json */ ],
    "activities": [ /* same shape as export user_activity.json */ ],
    "trackedDays": [ /* same shape as export user_tracked_day.json */ ],
    "weightLog": [ /* same shape as export weight_log.json */ ],
    "water": [
      { "id": "uuid", "dateTime": "2026-04-11T09:00:00.000", "amountMl": 250 }
    ],
    "goalSettings": { /* same shape as export goal_settings.json */ }
  }
}
```

Row schemas for intakes / activities / tracked days / weight / goals match
[`export-format.md`](export-format.md). Meal image URLs and local photo
paths are always nullled out — they are useless for Grafana and dominate
size on LAN.

`lookbackDays` (default 30, configurable in Settings) filters every list
in `snapshot` to rows on or after `sentAt − lookbackDays`. Older history
stays on the phone; send a larger window if you need it.

Each POST is a **full window snapshot**, not a delta. Upsert by `id`
(intakes, activities, water) or by day (tracked days, weight log) so
repeating the same push is idempotent.

`schemaVersion` is bumped only when an older receiver would misread the
body. Ignore unknown top-level or row fields.

## What this is for / what it is not

- **For**: Grafana dashboards, Influx/Prometheus feeders, a PC that
  mirrors the diary over Wi‑Fi.
- **Not for**: multi-device sync, cloud backup, or replacing Settings →
  Export. Photos, recipes and favourites are not included.

## Minimal sink (Python)

```python
from http.server import BaseHTTPRequestHandler, HTTPServer
import json

class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path.rstrip("/") == "/nutritracker/health":
            body = b'{"service":"opennutritracker-lan-sink","version":1}'
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        self.send_error(404)

    def do_POST(self):
        if self.path.rstrip("/") != "/nutritracker":
            self.send_error(404)
            return
        length = int(self.headers.get("Content-Length", "0"))
        payload = json.loads(self.rfile.read(length))
        print("got snapshot", payload.get("sentAt"),
              "intakes", len(payload["snapshot"]["intakes"]))
        # upsert into SQLite / Influx / write JSONL, then:
        self.send_response(204)
        self.end_headers()

HTTPServer(("0.0.0.0", 1482), Handler).serve_forever()
```

Run that on the PC, enable LAN sync on the phone (same Wi‑Fi), tap
**Sync now**. From there, scrape the stored rows into Grafana however you
like.
