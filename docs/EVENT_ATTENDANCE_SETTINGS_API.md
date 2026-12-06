# Event attendance settings — what the gateway has and what is still needed

The event add/edit form has a **Kehadiran** section. This file says how the app reads and
writes those settings against the gateway as it is today (branch
`feat/mobile-event-attendance-settings`). Everything is under `/api/m/v1`, bearer token, behind
the `events` module gate.

Base URL: `https://baraka-api.sangkarahub.app`

## The four settings

| Key | JSON type | Meaning |
|---|---|---|
| `track_attendance` | bool | the event tracks attendance (roster, marking) |
| `attendee_categories` | array of text | member categories on the roster |
| `sex_filter` | text or `null` | `"M"`, `"F"`, or empty/`null` for everyone (see "Still needed" #5) |
| `pic_member_id` | text or `null` | member id of the person in charge |

## Writing: the settings travel in the event body

There is **no separate settings endpoint**. Send the keys in the same body as the event:

| Call | Notes |
|---|---|
| `POST /events` | all four keys are optional; left out means event-reminder's defaults (tracking off) |
| `PUT /events/:id` | a key you send is used as sent, **including** `false`, `[]` and `null` (that clears it). A key you leave out keeps the stored value |

So an edit form that does not show `attendee_categories` or `pic_member_id` can simply not send
them, and they stay as they were. Sending `track_attendance: false` turns tracking off.

The gateway checks only the JSON type, with a `400` and `{"error": "event body <key>: …"}`:
`track_attendance` must be `true`/`false` (not `null`), `attendee_categories` an array of text,
`sex_filter` and `pic_member_id` text or `null`. Whether a value is allowed (known category,
existing member, who may turn tracking on) is event-reminder's call; its message is relayed, so
a `403 not_event_writer` or a `400` with its text can come back.

Saving the settings does **not** rebuild the roster. After a change, call
`POST /events/:id/attendance/sync` (`200 {added, removed}`; `409 attendance_locked` or
`not_tracked` possible). It is idempotent and keeps rows that already have a record.

## Marking attendance (once tracking is on)

| Call | Purpose |
|---|---|
| `GET /events/:id/attendance` | `{event, rows, tally}`; `tally` and `rows` are empty/`null` when not tracked |
| `PUT /events/:id/attendance/:member_id` | one member: `is_attending`, `presence_mode` (`offline`/`online`), `remark` (≤1000) |
| `PUT /events/:id/attendance` | bulk: `member_ids` (1..1000) plus the same fields |
| `POST /events/:id/attendance/sync` | rebuild the roster from the event's settings |
| `GET /attendance/monthly` | monthly summary |

Full contract: `docs/MOBILE_ATTENDANCE_API.md` in baraka-api. Errors the app can tell
apart by `code`: `attendance_locked`, `not_tracked` (409), `not_rostered`, `event_not_found` (404).

## Reading the settings (to prefill the edit form)

`GET /events/:id` returns `{event}` with the four settings next to the usual fields:

```json
{"event": {"id": "…", "title": "…", "…": "…",
  "track_attendance": true, "attendee_categories": ["DEWASA"],
  "sex_filter": "M", "pic_member_id": "p-1"}}
```

An event with no settings reads as `track_attendance: false`, `attendee_categories: []`,
`sex_filter: null`, `pic_member_id: null` (an empty `sex_filter` is also `null`). Only this
single-event read has them; the event list and the `POST`/`PUT` answers do not. `attendee_categories`
and `pic_member_id` are raw values (category text, member id): there is no endpoint yet to turn
them into names (see #1–#4 below), so show them as they are or leave them read-only.

## Still needed

| # | What | For | Status |
|---|---|---|---|
| 1 | list of member categories (member-hub or event-reminder) | category picker | upstream path and response shape unknown; `GET /events/lookups` returns only `categories` and `locations` of the event lookups, which are event categories, not member categories |
| 2 | gateway `GET /events/member-categories` | passes #1 to the app | blocked on #1 |
| 3 | member search by name in the tenant (member-hub) | PIC picker | path, response shape (id, name), query parameter, and whether event writers may call it are unknown |
| 4 | gateway `GET /events/members?q=` | passes #3 to the app | blocked on #3 |
| 5 | event-reminder's allowed `sex_filter` values | the "Peserta" choice | unconfirmed; the app assumes `""`, `M`, `F`. The gateway forwards any text |

Until #1–#4 exist the app cannot edit categories or the PIC; they stay a web-only setting and
the form says so.

## Changes from the earlier draft of this file

- Removed `GET`/`PUT /events/:id/attendance-settings` and the `{settings}` envelope: neither
  route exists. Settings go through `POST`/`PUT /events` instead.
- Removed the reference to `docs/superpowers/specs/2026-12-06-event-attendance-settings-design.md`:
  that file is not in the repo.
- `GET /events/:id` now returns the four settings, so the edit form can prefill them.
- The app may now send `attendee_categories` and `pic_member_id` (it could not before); it only
  lacks a way to choose them or show them by name.
