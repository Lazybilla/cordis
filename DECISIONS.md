# Cordis decision log

This file records context gaps in the take-home exercise and the decisions made
to resolve them. Each entry lists the gap, the decision, and any accepted risk.

## 1. What identifies a returning visitor?

- **Context gap:** The exercise says create a user if it doesn't exist, but has no authentication, so a name is not a reliable identity.
- **Decision:** A signed browser session stores a UUID `current_user_id`. A fresh join always creates a new UUID-backed user, even if the name already exists; an existing valid session resumes its existing user. Duplicate names are allowed and disambiguated by a short UUID prefix plus a deterministic color.
- **Accepted risk:** Clearing the session and entering the same name cannot recover the previous user. Future authentication should enforce unique normalized display names.

## 2. How is the shared room created?

- **Context gap:** The exercise describes one shared room but does not say whether it is seeded, user-created, or lazily created.
- **Decision:** `Chat.ensure_default_room/0` creates the `general` room automatically on first need (first join), using an idempotent unique-slug insert. It is not seeded-only and not created through a button.
- **Accepted risk / extension:** Only one room exists now, but `rooms` and room-scoped `messages`/topics keep multiple rooms possible later.

## 3. Should messages/users live in memory or Postgres?

- **Context gap:** Real-time chat often tempts an in-memory GenServer room.
- **Decision:** Postgres owns durable users, rooms, and messages. Phoenix PubSub distributes committed events. Phoenix Presence owns ephemeral online/offline state. No custom room GenServer is used.
- **Accepted risk:** PubSub is not a replay log; reconnects reload history from Postgres.

## 4. How is history paginated?

- **Context gap:** "Show all past messages" conflicts with unbounded message volume.
- **Decision:** Initial latest page size is 50, with keyset cursor pagination using `(inserted_at, id)` and UUID tie-breaking. "Load more" fetches older pages; all history is reachable.
- **Accepted risk:** Offset pagination is avoided because new inserts would shift offsets.

## 5. How does Presence update the UI?

- **Context gap:** Phoenix Presence emits a diff whose exact shape must match the installed Phoenix version.
- **Decision:** Handle `%Phoenix.Socket.Broadcast{event: "presence_diff", payload: %{joins: joins, leaves: leaves}}`. Recompute online UUIDs from `Presence.list/1` and re-stream `:users` with `reset: true`.
- **Accepted risk:** Presence is eventually consistent across tabs/nodes; online status changes when the final tracked process exits.

## 6. How is implementation delivered?

- **Context gap:** The plan spans multiple layers.
- **Decision:** Implement in four phases — Migrations + Schema, Context + Controller + Routes, UI, Integration Tests — and stop for manual code review after each phase.
- **Accepted risk:** No phase begins until the previous phase is explicitly approved.

## 7. How is the user interface disambiguated?

- **Context gap:** Duplicate names make a name-only user list ambiguous.
- **Decision:** Show a short UUID prefix and a deterministic light color derived from the UUID for every user.
- **Accepted risk:** Color is a visual aid only; the short UUID remains the stable identity signal.

## 8. How do tests avoid flaky presence assertions?

- **Context gap:** Rendered online/offline state can lag the underlying Phoenix Presence diff.
- **Decision:** The LiveView presence test subscribes the test process to the room topic, waits for a `presence_diff`, and asserts against `Presence.list/1` keys rather than rendered CSS classes. Send behavior is tested with `render_hook` on the event handler directly.
- **Accepted risk:** The UI still renders the same Presence state, but automated tests focus on deterministic Presence/persistence assertions.

## 9. Which static analysis runs in precommit?

- **Context gap:** The project had only compile/format/test in `mix precommit`.
- **Decision:** Add `credo --strict` and `dialyzer` to `mix precommit`. Configure `dialyzer: [plt_add_apps: [:ex_unit]]` so test-support modules type-check under the test env.
- **Accepted risk:** First Dialyzer run builds PLTs, so precommit may be slower on a cold machine.
