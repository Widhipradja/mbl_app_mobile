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
are category texts (the same `value`s `GET /events/member-categories` returns). `pic_member_id` is
a raw member id: there is no endpoint yet to turn it into a name (see "Still needed").

## Member categories (to choose `attendee_categories`)

`GET /events/member-categories` → `{"categories": [{"value": "DEWASA", "order": 1}, {"value": "REMAJA", "order": 2}]}`

- Send the `value` text in `attendee_categories`.
- A tenant with no categories set gets `DEWASA, REMAJA, ANAK, CR, LANSIA`.
- `403 tenant required`. An upstream failure is `502` or `504`, never the default list.

## How the settings filter the roster (event-reminder's rules)

- The roster is the active members matching **both** the categories and the sex filter.
- An empty category list means every category.
- `sex_filter` `""` or `null` means everyone; `M` or `F` narrows it.
- Limits: up to 20 categories, each up to 50 characters.
- Saving the event does not rebuild the roster; call `POST /events/:id/attendance/sync`.

## What the app does with it

- The Kehadiran section has the "Catat kehadiran" switch, the "Peserta" choice (sex) and a
  "Kategori anggota" multi-select built from `GET /events/member-categories`.
- Categories are sent as the **whole list** (the server replaces it), only when the chosen set
  changed, and only while tracking is on. Choosing none sends `[]` (every category).
- A category already on the event that the list does not offer stays selectable, so editing never
  drops one. If the list cannot be loaded, the chips for the stored categories remain, the
  section says so with "Coba lagi", and the event can still be saved.
- At 20 chosen, the others are disabled.

## Still needed

| # | What | For | Status |
|---|---|---|---|
| 1 | member search by name in the tenant (member-hub) | PIC picker | path, response shape (id, name), query parameter, and whether event writers may call it are unknown |
| 2 | gateway `GET /events/members?q=` | passes #1 to the app | blocked on #1 |

Until these exist the app cannot edit the PIC: it shows "PIC sudah ditentukan." when one is set,
never sends it, and says the PIC is set on the web.
