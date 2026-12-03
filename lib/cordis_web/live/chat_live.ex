defmodule CordisWeb.ChatLive do
  @moduledoc """
  Single-page chat room.

  Anonymous visitors see users and history, join by name, and joined visitors
  send messages. Online/offline status comes from Phoenix Presence; history
  comes from Postgres and is paginated with a load-more cursor.
  """

  use CordisWeb, :live_view

  alias Cordis.Chat
  alias Cordis.Chat.{Message, Room, User}
  alias CordisWeb.Presence

  @impl true
  def mount(_params, session, socket) do
    room = Chat.ensure_default_room()
    current_user = Chat.get_user(session["current_user_id"])

    socket =
      socket
      |> assign(:room, room)
      |> assign(:current_user, current_user)
      |> assign(:join_form, Phoenix.Component.to_form(User.changeset(%User{}, %{})))
      |> assign(:message_form, Phoenix.Component.to_form(Message.changeset(%Message{}, %{})))
      |> assign(:page_size, 50)
      |> assign(:online_ids, MapSet.new())
      |> assign(:oldest_cursor, nil)
      |> assign(:has_more, false)
      |> assign(:known_message_ids, MapSet.new())
      |> assign(:known_user_ids, MapSet.new())

    socket =
      if connected?(socket) do
        :ok = Chat.subscribe_users()
        :ok = Chat.subscribe(room)

        socket =
          if current_user do
            _ =
              Presence.track(self(), Chat.room_topic(room.id), current_user.id, %{
                joined_at: DateTime.utc_now()
              })

            socket
          else
            socket
          end

        assign(socket, :online_ids, online_ids(room))
      else
        socket
      end

    socket =
      socket
      |> load_users()
      |> load_latest_messages()

    {:ok, socket}
  end

  @impl true
  def handle_event("validate_join", %{"user" => params}, socket) do
    form =
      params
      |> then(&User.changeset(%User{}, &1))
      |> Map.put(:action, :validate)
      |> Phoenix.Component.to_form()

    {:noreply, assign(socket, :join_form, form)}
  end

  def handle_event("validate_join", _params, socket), do: {:noreply, socket}

  @impl true
  def handle_event("validate_message", %{"message" => params}, socket) do
    form =
      params
      |> then(&Message.changeset(%Message{}, &1))
      |> Map.put(:action, :validate)
      |> Phoenix.Component.to_form()

    {:noreply, assign(socket, :message_form, form)}
  end

  def handle_event("validate_message", _params, socket), do: {:noreply, socket}

  @impl true
  def handle_event("send_message", %{"message" => %{"body" => body}}, socket) do
    case socket.assigns.current_user do
      nil ->
        {:noreply, socket}

      user ->
        case Chat.create_message(socket.assigns.room, user, %{"body" => body}) do
          {:ok, _message} ->
            form = Phoenix.Component.to_form(Message.changeset(%Message{}, %{}))
            {:noreply, assign(socket, :message_form, form)}

          {:error, changeset} ->
            form =
              changeset
              |> Map.put(:action, :validate)
              |> Phoenix.Component.to_form()

            {:noreply, assign(socket, :message_form, form)}
        end
    end
  end

  def handle_event("send_message", _params, socket), do: {:noreply, socket}

  @impl true
  def handle_event("load_more", _params, socket) do
    {older, has_more, new_cursor} =
      Chat.list_messages_before(
        socket.assigns.room,
        socket.assigns.oldest_cursor,
        socket.assigns.page_size
      )

    socket =
      socket
      |> assign(:has_more, has_more)
      |> assign(:oldest_cursor, new_cursor)
      |> update(:known_message_ids, fn known ->
        Enum.reduce(older, known, fn message, acc -> MapSet.put(acc, message.id) end)
      end)

    socket =
      if older == [], do: socket, else: stream(socket, :messages, Enum.reverse(older), at: 0)

    {:noreply, socket}
  end

  @impl true
  def handle_info({:user_created, user}, socket) do
    if MapSet.member?(socket.assigns.known_user_ids, user.id) do
      {:noreply, socket}
    else
      {:noreply,
       socket
       |> stream_insert(:users, user)
       |> update(:known_user_ids, &MapSet.put(&1, user.id))}
    end
  end

  @impl true
  def handle_info({:message_created, message}, socket) do
    if MapSet.member?(socket.assigns.known_message_ids, message.id) do
      {:noreply, socket}
    else
      {:noreply,
       socket
       |> stream_insert(:messages, message)
       |> update(:known_message_ids, &MapSet.put(&1, message.id))}
    end
  end

  @impl true
  def handle_info(%Phoenix.Socket.Broadcast{topic: topic, event: "presence_diff"}, socket) do
    if topic == Chat.room_topic(socket.assigns.room.id) do
      {:noreply, refresh_users(socket)}
    else
      {:noreply, socket}
    end
  end

  defp load_users(socket) do
    users = Chat.list_users()

    socket
    |> assign(:known_user_ids, MapSet.new(Enum.map(users, & &1.id)))
    |> stream(:users, users, reset: true)
  end

  defp load_latest_messages(socket) do
    {messages, has_more, oldest_cursor} =
      Chat.list_messages_before(socket.assigns.room, nil, socket.assigns.page_size)

    socket
    |> assign(:has_more, has_more)
    |> assign(:oldest_cursor, oldest_cursor)
    |> assign(:known_message_ids, MapSet.new(Enum.map(messages, & &1.id)))
    |> stream(:messages, messages, reset: true)
  end

  defp refresh_users(socket) do
    users = Chat.list_users()

    socket
    |> assign(:online_ids, online_ids(socket.assigns.room))
    |> assign(:known_user_ids, MapSet.new(Enum.map(users, & &1.id)))
    |> stream(:users, users, reset: true)
  end

  defp online_ids(%Room{} = room) do
    Chat.room_topic(room.id)
    |> Presence.list()
    |> Map.keys()
    |> MapSet.new()
  end

  defp short_id(id) when is_binary(id), do: String.slice(id, 0, 8)

  defp user_color(id) do
    hue = rem(:erlang.phash2(id, 360), 360)
    "hsl(#{hue}, 70%, 70%)"
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div class="grid h-full grid-cols-1 md:grid-cols-[16rem_1fr]">
        <aside class="border-b border-base-300 bg-base-100 p-4 md:border-b-0 md:border-r md:overflow-y-auto">
          <h2 class="mb-3 text-sm font-semibold uppercase tracking-wide text-base-content/60">
            Users
          </h2>

          <div id="users" phx-update="stream" class="space-y-2">
            <div id="users-empty" class="hidden only:block text-sm text-base-content/50">
              No users yet
            </div>

            <div
              :for={{id, user} <- @streams.users}
              id={id}
              class="flex items-center gap-2"
            >
              <span
                class="h-3 w-3 shrink-0 rounded-full"
                style={"background-color: #{user_color(user.id)}"}
              ></span>
              <span class="truncate font-medium">{user.name}</span>
              <span class="truncate text-xs text-base-content/50">{short_id(user.id)}</span>
              <span class={[
                "ml-auto h-2 w-2 shrink-0 rounded-full",
                if(MapSet.member?(@online_ids, user.id), do: "bg-green-500", else: "bg-base-300")
              ]}></span>
            </div>
          </div>
        </aside>

        <section class="flex min-h-0 flex-col">
          <header class="border-b border-base-300 px-4 py-3">
            <h1 class="font-semibold">General</h1>
          </header>

          <div class="flex-1 overflow-y-auto px-4 py-4">
            <div id="messages" phx-update="stream" class="space-y-4">
              <div id="messages-empty" class="hidden only:block text-sm text-base-content/50">
                No messages yet
              </div>

              <div :for={{id, message} <- @streams.messages} id={id} class="flex gap-3">
                <span
                  class="flex h-8 w-8 shrink-0 items-center justify-center rounded-full text-xs font-semibold"
                  style={"background-color: #{user_color(message.user.id)}"}
                >
                  {String.first(message.user.name)}
                </span>

                <div class="min-w-0">
                  <div class="flex flex-wrap items-baseline gap-x-2">
                    <span class="font-medium">{message.user.name}</span>
                    <span class="text-xs text-base-content/50">{short_id(message.user.id)}</span>
                  </div>
                  <p class="whitespace-pre-wrap break-words">{message.body}</p>
                </div>
              </div>
            </div>
          </div>

          <footer class="border-t border-base-300 p-3">
            <button
              :if={@has_more}
              id="load-more"
              type="button"
              phx-click="load_more"
              class="btn btn-ghost btn-sm mb-2 w-full"
            >
              Load more
            </button>

            <div :if={@current_user} class="space-y-2">
              <div class="text-sm text-base-content/60">
                Joined as <span class="font-medium">{@current_user.name}</span>
              </div>

              <.form
                for={@message_form}
                id="message-form"
                phx-change="validate_message"
                phx-submit="send_message"
                class="flex gap-2"
              >
                <.input
                  field={@message_form[:body]}
                  type="text"
                  placeholder="Message..."
                  autocomplete="off"
                />
                <button type="submit" class="btn btn-primary">Send</button>
              </.form>
            </div>

            <div :if={!@current_user}>
              <.form
                for={@join_form}
                id="join-form"
                phx-change="validate_join"
                action={~p"/join"}
                method="post"
                class="flex gap-2"
              >
                <.input
                  field={@join_form[:name]}
                  type="text"
                  placeholder="Enter a name to join"
                  autocomplete="off"
                />
                <button type="submit" class="btn btn-primary">Join</button>
              </.form>
            </div>
          </footer>
        </section>
      </div>
    </Layouts.app>
    """
  end
end
