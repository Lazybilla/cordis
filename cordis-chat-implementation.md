# Cordis chat: design corrections and implementation plan

## Implementation phases

1. **Migrations + Schema**
2. **Context + Controller + Routes**
3. **UI**
4. **Integration Tests**

### Execution gates

Implement **one phase at a time** and stop after each phase for code review. Do not begin the next phase until the current phase is explicitly approved. The sequence is:

1. Migrations + Schema → stop for review
2. Context + Controller + Routes → stop for review
3. UI → stop for review
4. Integration Tests → run `mix precommit` → final review

## Design review

The proposed design covers the exercise, but these corrections keep it correct and small:

- **Use one page, not separate tabs.** The requirement says users/status and chat are visible on load and inside chat. A responsive users sidebar beside the shared room demonstrates both without extra navigation.
- **Keep rooms relational but minimal.** `Room has many Messages`, `User has many Messages`, and `Message belongs_to Room/User` is appropriate. Do not put messages in the `rooms` table or add memberships/private rooms now. Ensure one idempotent `general` room.
- **Do not add a room GenServer.** It would duplicate database state, create a bottleneck, and complicate restart recovery. The existing OTP architecture already demonstrates supervision and process isolation: application supervisor, Repo pool, PubSub, Presence tracker, and one LiveView process per client.
- **Persist before broadcasting.** PubSub is transient fan-out, not history or a replay log. A sender must not also append optimistically, or its own broadcast can duplicate the message. Reconnects recover from Postgres.
- **Use cursor pagination, not offset pagination.** Show the latest 50 messages initially and make every older message reachable through “Load more.” New inserts otherwise shift offsets and cause duplicates/omissions.
- **Defer cosmetic scope.** No private chat, authentication, room management, membership, edit/delete, or collapsible navigation. A deterministic light per-user color plus the short UUID prefix disambiguates same-named users without extra navigation.

## Assumptions

- **One shared room first, created on first join.** The app creates one shared `general` room automatically the first time it is needed — typically when the first visitor joins — through idempotent `Chat.ensure_default_room/0`. It is not seeded-only and is not created through a UI button.
- **Designed to be extensible later.** Even though only one room exists now, `Room` is a first-class entity, messages carry `room_id`, and PubSub/Presence topics are room-scoped. Adding private rooms or room administration later should only require new creation/permission UI and topic selection, not a new message schema.
- **A name is not identity; duplicate names are allowed, with a known rejoin risk.** A fresh join always creates a UUID-backed user, even if the name already exists. A valid signed session resumes its existing user. An eight-character UUID prefix and a deterministic light color disambiguate same-named users. The accepted risk: if a user clears their session and enters the same name again, there is no way to recover the previous user, and other visitors cannot tell same-named users apart except by UUID prefix.
- **Future authentication should prevent duplicate names.** The current no-auth design deliberately allows duplicates. When authentication is introduced, enforce unique normalized display names (or identity-provider-backed identity) so two users cannot share a name and impersonate each other. Do not build that uniqueness now.
- **No find-or-create by name.** Lookup by name is intentionally avoided because names are not unique. A fresh session inserts a new user; an existing valid session resolves by UUID.
- **Refresh preserves history through the session UUID.** The browser session stores only the signed `current_user_id`. On refresh, the LiveView resolves that UUID, reloads the latest history page from Postgres, and shows all persisted messages again; it does not depend on having received the live broadcast.

## 1. Persistence and domain context

### New files

- `lib/cordis/chat.ex`
- `lib/cordis/chat/user.ex`
- `lib/cordis/chat/room.ex`
- `lib/cordis/chat/message.ex`
- Migrations generated with `mix ecto.gen.migration` for `create_users`, `create_rooms`, and `create_messages`

### Schema details

Use explicit UUID keys in every schema and migration:

```elixir
@primary_key {:id, :binary_id, autogenerate: true}
@foreign_key_type :binary_id
```

Use microsecond UTC timestamps (`:utc_datetime_usec`) in schemas/migrations.

- `users`: UUID, non-null `name`, timestamps. **No unique name index.** Trim and validate 1–50 characters.
- `rooms`: UUID, non-null `name`, non-null unique `slug` (`"general"`), timestamps.
- `messages`: UUID, non-null `body`, non-null `room_id`, non-null `user_id`, timestamps. Trim and validate 1–2,000 characters. Foreign keys restrict deletion. Index `[:room_id, :inserted_at, :id]` for canonical history scans.

Set `room_id` and `user_id` programmatically with associations/struct fields; never cast them from form params.

`User.changeset/2` and `Message.changeset/2` are schema-level validation changesets used by the join form and message form. There are no update/edit functions for users or messages because those features are out of scope.

### `Cordis.Chat` API

Provide a small context API:

- `ensure_default_room/0`: fetch `general` or insert it using the unique slug plus conflict handling, then return the persisted room. Called before the first join; safe under concurrent first requests.
- `list_users/0`: all users ordered deterministically by insertion time and UUID.
- `get_user/1`: return a user or `nil` for missing, stale, or malformed UUIDs; do not raise for session input.
- `create_user/1`: always insert a new user on a fresh join; do not look up or reuse by name.
- `create_message(room, user, attrs)`: persist a message for the given room and user.
- `list_messages_before(room, cursor, limit)`: return an ascending display page, `has_more`, and the oldest cursor.
- `subscribe_users/0`, `subscribe(room)`, and topic helpers.

After successful inserts only, broadcast:

- `{:user_created, user}` on a users topic.
- `{:message_created, message_with_user}` on the room topic.

No online status is written to Postgres.

## 2. Presence and OTP supervision

### New/edit files

- Add `lib/cordis_web/presence.ex`.
- Edit `lib/cordis/application.ex`.

Define `CordisWeb.Presence` using `Phoenix.Presence` with the existing `Cordis.PubSub`. Supervise it **after PubSub and before Endpoint**:

```elixir
{Phoenix.PubSub, name: Cordis.PubSub},
CordisWeb.Presence,
CordisWeb.Endpoint
```

For each connected, joined LiveView, call `Presence.track(self(), room_topic, current_user.id, %{joined_at: ...})`. Keying by UUID means multiple tabs produce multiple metas for one user; the user remains online until the final process exits. Derive online IDs from `Presence.list/1` and recompute after every presence diff rather than maintaining manual counters.

## 3. Session-backed joining

### New/edit files

- Add `lib/cordis_web/controllers/join_controller.ex`.
- Edit `lib/cordis_web/router.ex`.

Routes:

```elixir
live "/", ChatLive
post "/join", JoinController, :create
```

The join form is a normal CSRF-protected POST because this LiveView version cannot write the browser session directly.

`JoinController.create/2`:

1. Ensure the default room exists.
2. Resolve the signed session’s `current_user_id` through `Chat.get_user/1`.
3. If it exists, resume it and redirect to `/` without inserting another user.
4. Otherwise validate the submitted name and create a new user, regardless of duplicate names.
5. Store only the UUID with `put_session`, renew the session, and redirect to `/`.
6. For invalid input, create nothing and redirect back with a flash error. A stale UUID is treated as anonymous and replaced on successful join.

On every later mount (including refresh and reconnect), the LiveView resolves `current_user_id` to the persisted user and reloads history from Postgres. The session stores identity, not message history; the database is the history source of truth.

Message events must derive identity from the LiveView’s assigned current user, never event params.

## 4. LiveView, rendering, and realtime events

### New/edit files

- Add `lib/cordis_web/live/chat_live.ex` with inline HEEx.
- Simplify `lib/cordis_web/components/layouts.ex` to a minimal Cordis shell.
- Remove/replace the generated `PageController`, home template, and controller test.
- Leave `assets/js/app.js` unchanged; generated LiveSocket support is sufficient.

`ChatLive` renders inside `<Layouts.app flash={@flash}>`:

- Users sidebar with every persisted user, short UUID prefix, and a green/gray status element.
- A deterministic light per-user color derived from the UUID, applied only to the avatar/status chip. It complements the short UUID prefix; it is not the sole identity signal.
- Shared room history and “Load more.”
- Validated join form for anonymous visitors.
- Message composer only for joined visitors, while the send event also rejects anonymous callers server-side.
- Unique IDs such as `join-form`, `message-form`, `users`, `user-UUID`, `messages`, `message-UUID`, and `load-more` for tests.
- Existing `<.form>`, `<.input>`, button, and icon components; minimal custom Tailwind, no extra hooks or visual features.

Implement the color helper in the LiveView module (for example `user_color/1` deriving a stable HSL hue from `:erlang.phash2(user.id, 360)`), not with user-supplied input or dynamic Tailwind class generation.

Use LiveView streams for users and messages. Keep separate `MapSet`s of known user/message UUIDs because streams are not enumerable.

### Mount lifecycle

Both disconnected and connected mounts must:

- Ensure/load the default room.
- Resolve the session UUID without creating a user.
- Load all users and the latest message page.
- Initialize streams, forms, `oldest_cursor`, `has_more`, and online IDs.

Only when `connected?(socket)`:

1. Subscribe to the users and room topics **before** taking the connected snapshots, avoiding missed-event windows.
2. Track the current user if joined; anonymous readers are never tracked.
3. Read `Presence.list/1` and assign online UUIDs.

Rebind the socket from `if connected?(socket)` expressions. Side effects must not run in both mounts.

### Events

- `validate_join` / `validate_message`: assign validated `to_form` changesets using the schema changesets.
- `send_message`: reject anonymous users, persist through `Chat.create_message`, clear the composer only on success, and wait for the committed PubSub event to render.
- `load_more`: fetch strictly older messages, prepend the ascending page with `stream(..., at: 0)`, update the oldest cursor and `has_more`, and record fetched UUIDs.
- `{:user_created, user}`: insert only when UUID is unknown.
- `{:message_created, message}`: append only when UUID is unknown; no separate sender append.
- Presence diff: handle the exact shape emitted by the installed Phoenix Presence version — `%Phoenix.Socket.Broadcast{topic: ^room_topic, event: "presence_diff", payload: %{joins: joins, leaves: leaves}}`. Recompute the online UUID set from `Presence.list/1`, then re-stream `:users` with `reset: true` so each affected user’s online/offline indicator updates in place rather than leaving stale stream rows.

## 5. History query and ordering

Use a page size of 50 and canonical descending query order:

```elixir
order_by: [desc: m.inserted_at, desc: m.id]
```

For cursor `{inserted_at, id}`, query the current room with:

```elixir
where:
  m.inserted_at < ^inserted_at or
  (m.inserted_at == ^inserted_at and m.id < ^id)
```

Fetch `limit + 1` to compute `has_more`, take one page, preload each message’s user, and reverse it for oldest-to-newest display. The cursor always points to the **oldest currently loaded message**. New committed broadcasts append; older pages prepend. The UUID tiebreaker makes identical timestamps deterministic, and reconnecting reloads canonical database order.

## 6. Tests

### Support

- Import `Phoenix.LiveViewTest` in `test/support/conn_case.ex`.
- Reuse `DataCase` for context tests.
- Keep LiveView/Presence integration tests `async: false` because Presence is shared runtime state and LiveViews run in separate SQL-sandbox processes. Synchronize with process monitors and received messages/assertions; avoid `Process.sleep` so presence transitions do not make tests flaky.
- Use `start_supervised!` where applicable.

### Context tests — `test/cordis/chat_test.exs`

- Duplicate names create distinct UUID users.
- Blank/oversized names and message bodies fail; valid messages persist room/user associations.
- Default-room creation is idempotent.
- History pages have no duplicates/omissions, correct `has_more`, and correct ordering with identical timestamps.
- Successful inserts broadcast; invalid inserts do not.

### Join tests — `test/cordis_web/controllers/join_controller_test.exs`

- Fresh join creates a user and stores its UUID.
- The same name in a fresh session creates another UUID.
- A valid existing session resumes without insertion.
- Invalid submissions and repeated GETs create nothing; stale UUIDs do not resume.

### LiveView tests — `test/cordis_web/live/chat_live_test.exs`

- Anonymous disconnected/connected rendering lists users/history but cannot send.
- Joined send persists first; two viewers render the committed message once.
- New users appear for existing viewers; duplicate names have distinct short-ID elements.
- Presence changes dynamically; two tabs for one UUID stay online after one exits and go offline after the last exits.
- A message committed while disconnected appears after reconnect.
- Load-more prepends older rows without changing newer rows or duplicating timestamp-tied rows.
- A refresh/reconnect with a valid session UUID reloads persisted messages.

Use `element/2`, `has_element?/2`, `render_submit/2`, and the explicit DOM IDs rather than raw-HTML assertions.

## 7. Documentation and delivery

- Preserve `Design.md` as the thought-process record and append the resolved decisions/corrections.
- Replace the generated `README.md` with Postgres/dependency setup, `mix setup`, `mix phx.server`, test/precommit commands, architecture, and assumptions: one public room, duplicate names, signed UUID session, no authentication/security boundary, shared-cookie behavior across tabs, input/page limits, ephemeral Presence versus durable Postgres, and no private messaging or room administration.
- In `README.md`, explicitly explain why identity uses a **signed session UUID + duplicate-name support** rather than `find-or-create by name`: a name is not an identity in an unauthenticated flow, collisions make “if the user doesn’t exist” ambiguous, and the session UUID lets a returning user resume without exposing a login. Note that future authentication can add unique normalized display names to remove this ambiguity.
- Keep the provided `AGENTS.md` as the AI-instructions submission artifact.
- Useful incremental commit boundaries: persistence/context tests; join/session plus Presence; LiveView/realtime/pagination; documentation and final verification.

## Verification

1. Run focused context, join-controller, and LiveView tests; fix failures.
2. Run `mix precommit` and resolve all compile, formatting, dependency, and test issues.
3. Manually open two browsers/incognito sessions: join duplicate names, verify distinct IDs and colors, send both ways, refresh each browser, close one of two same-user tabs and then the last tab, reconnect after a missed message, and exercise multiple history pages.
