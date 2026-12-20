# TODO — Sync visits with a real server

## Current mock

- [x] Build a JSON request for `PUT https://offlinefirst.invalid/v1/visits/{uuid}`. The mock handles it locally and writes one receipt per UUID. No DNS lookup or network request occurs.
- [x] Send the ID, ISO 8601 date, shop, outcome, note and optional base64 JPEG. Keep local sync state on the device.
- [x] Test request encoding, repeated delivery, offline recovery and HTTP status handling. Only 200, 201 and 204 mark a visit synced under the proposed contract.

## Before connecting staging

- [ ] Agree on payload limits, photo retention, validation errors and response codes. Require the server to commit before acknowledging and enforce uniqueness per account and visit UUID. Replaying the same request after a lost response must produce one record.
- [ ] Configure separate HTTPS base URLs for staging and production. Inject a URLSession transport into VisitAPI. Keep the mock available for previews and offline tests.
- [ ] Authenticate each request, keep tokens in Keychain and scope pending visits to their owner. Pause on logout or expired credentials. Exclude notes, images and tokens from logs.
- [ ] Store acknowledgment by account and destination. Keep sample records separate. Never silently upload demo data or treat a mock receipt as proof of a server upload.

## Before production

- [ ] Persist retry times. Apply capped exponential backoff with jitter to timeouts and 5xx responses. Respect Retry-After on 429. Isolate validation failures and offer correction so other visits can sync.
- [ ] Test against staging with synthetic visits. Drop the response after a successful write, restart offline, reconnect and confirm one server record with the original photo. Verify account switching, expired sessions and oversized uploads.
- [ ] Roll out to a small group first. Track pending age and failed uploads without visit content. Verify rollback preserves pending records and never routes production data to the mock.
