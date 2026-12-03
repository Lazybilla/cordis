# Cordis

A small anonymous real-time chat application built with Elixir, Phoenix,
LiveView, Ecto, and PostgreSQL.

Visitors can join with a display name and talk in one shared room. Messages are
persisted, presence is dynamic, and connected users see updates live.

## Screenshots

| Light | Dark |
| --- | --- |
| ![Cordis chat in light mode](docs/screenshots/chat-light.png) | ![Cordis chat in dark mode](docs/screenshots/chat-dark.png) |

## Stack

- Elixir / Erlang, installed with [mise](https://mise.jdx.dev/)
- Phoenix 1.8 with LiveView
- Ecto + PostgreSQL
- Phoenix PubSub for committed message fan-out
- Phoenix Presence for online/offline status
- Tailwind CSS / daisyUI for the minimal UI

Docker Compose runs only PostgreSQL. The Phoenix server runs on the host through
`mix`, which keeps code reloading and IEx straightforward.

## Prerequisites

- [mise](https://mise.jdx.dev/getting-started.html)
- Docker with Docker Compose
- A free port `5432` for PostgreSQL
- A free port `4000` for Phoenix

## Local setup

### 1. Install Erlang, Elixir, and Node with mise

The project pins its tool versions in `mise.toml`.

```bash
mise trust
mise install
```

That installs Erlang, Elixir, and Node. If your shell does not already have mise
shims activated, either activate mise in your shell or prefix commands with
`mise exec --`, for example:

```bash
mise exec -- mix deps.get
```

### 2. Start PostgreSQL

```bash
docker compose up -d db
```

Check that it is healthy:

```bash
docker compose ps
```

The development database is configured in `config/dev.exs`:

- host: `localhost`
- port: `5432`
- user: `postgres`
- password: `postgres`
- database: `cordis_dev`

### 3. Install dependencies and prepare the database

```bash
mix setup
```

`mix setup` installs Hex dependencies, creates/migrates the database, and builds
assets. If you prefer each step separately:

```bash
mix deps.get
mix ecto.setup
mix assets.setup
mix assets.build
```

### 4. Start the Phoenix server

```bash
mix phx.server
```

Or start it with an IEx shell:

```bash
iex -S mix phx.server
```

Open [http://localhost:4000](http://localhost:4000).

## How to use the application

1. Open `/`.
2. The left sidebar lists every user and their online/offline indicator.
3. Enter a display name in the join form and click **Join**.
4. Send messages from the composer. Messages are written to PostgreSQL first,
   then broadcast to every connected viewer.
5. Messages from other users appear live. Refreshing reloads persisted history
   from the database.
6. When more than 50 messages exist, **Load more** fetches older pages.
7. Open the same app in another browser or incognito window to see live
   presence and message updates.
8. Closing every tab for a user marks them offline. Multiple tabs for the same
   user keep them online until the last one closes.

Duplicate display names are allowed. Each user gets a UUID, shown as a short
prefix beside their name, plus a deterministic color. A signed session cookie
stores `current_user_id`, so refreshing or reconnecting resumes the same user.

## Useful commands

```bash
# Run tests
mix test

# Compile, check formatting, run Credo, Dialyzer, and tests
mix precommit

# Rebuild the database from scratch
mix ecto.reset

# Stop PostgreSQL
docker compose down

# Stop PostgreSQL and delete its data volume
docker compose down -v
```

The first `mix dialyzer` run builds its PLTs and can take a while. Later runs
reuse the cached PLTs.

## Architecture

- `Cordis.Chat` is the domain context for users, rooms, messages, PubSub topics,
  and keyset-paginated history.
- `Cordis.Chat.User`, `Cordis.Chat.Room`, and `Cordis.Chat.Message` are Ecto
  schemas with UUID primary keys.
- `CordisWeb.ChatLive` renders the single-page chat and owns the LiveView
  streams, forms, history cursor, and PubSub handlers.
- `CordisWeb.Presence` tracks each connected, joined LiveView process keyed by
  user UUID.
- `CordisWeb.JoinController` handles the CSRF-protected join form and stores the
  user UUID in the signed session.

Postgres owns durable state. PubSub distributes committed events; it is not a
replay log. Presence owns ephemeral online/offline state and is never persisted.
A reconnect reloads history from Postgres.

## Assumptions

These summarize the choices made while building the app. Each one is logged with
its context gap and accepted risk in
[design docs/DECISIONS.md](design%20docs/DECISIONS.md).

- There is one shared `general` room. It is created idempotently on first need.
  ([decision 2](design%20docs/DECISIONS.md))
- Names are display-only and are not unique. A fresh join always creates a
  UUID-backed user, even when the name already exists.
  ([decision 1](design%20docs/DECISIONS.md))
- A valid signed session resumes the existing user by UUID. The session stores
  only `current_user_id` in the signed `_cordis_key` cookie, never message
  history. ([decision 1](design%20docs/DECISIONS.md))
- The accepted rejoin risk: clearing the session and entering the same name
  cannot recover the previous user. Future authentication should enforce unique
  normalized names or identity-provider-backed identity.
  ([decision 1](design%20docs/DECISIONS.md))
- Postgres owns durable state, PubSub only fans out committed events, and
  Presence owns ephemeral online/offline state.
  ([decision 3](design%20docs/DECISIONS.md))
- There is no authentication, private messaging, room administration, message
  editing/deleting, or account switching.
- Display names are limited to 50 characters; messages are limited to 2,000. The
  message limit is a defensive input bound, not a requirement of the exercise.
- History starts with the latest 50 messages and loads older pages with a keyset
  cursor based on `(inserted_at, id)`.
  ([decision 4](design%20docs/DECISIONS.md))
- Duplicate names are disambiguated by a short UUID prefix and a deterministic
  color. ([decision 7](design%20docs/DECISIONS.md))

## Troubleshooting

- **Port 5432 already in use:** stop the local PostgreSQL instance or change the
  Docker port mapping and `config/dev.exs`.
- **Database connection error:** run `docker compose ps` and confirm the `db`
  service is healthy.
- **Runtime error after code changes:** stop and restart `mix phx.server` so the
  current compiled code is loaded.
- **Assets missing:** run `mix assets.setup && mix assets.build`.

## Documentation

The `design docs/` folder records how the app was arrived at, including where the
final implementation deliberately drifted from the original concept.

Suggested reading order:

1. [Design.md](design%20docs/Design.md) — the original concept doc and open
   questions.
2. [DECISIONS.md](design%20docs/DECISIONS.md) — each context gap, the decision
   made, and the accepted risk. This is the authoritative record of assumptions.
3. [Implementation.md](design%20docs/Implementation.md) — tooling and process
   notes for the build. Light reading.
4. [cordis-chat-implementation.md](design%20docs/cordis-chat-implementation.md) —
   the reviewed implementation plan, including the phase gates.
