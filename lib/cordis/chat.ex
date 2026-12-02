defmodule Cordis.Chat do
  @moduledoc """
  Public context for users, rooms, and messages.

  The database owns durable users, rooms, and messages. Phoenix PubSub
  distributes committed events, and Phoenix Presence owns ephemeral
  online/offline state.
  """

  import Ecto.Query

  alias Cordis.Chat.{Message, Room, User}
  alias Cordis.Repo

  @default_room_name "General"
  @default_room_slug "general"
  @users_topic "users"

  @doc """
  Returns the single default room, creating it on first use.

  ## Examples

      iex> Cordis.Chat.ensure_default_room().slug
      "general"
  """
  @spec ensure_default_room() :: Room.t()
  def ensure_default_room do
    _ =
      Repo.insert(
        %Room{name: @default_room_name, slug: @default_room_slug},
        on_conflict: :nothing,
        conflict_target: [:slug]
      )

    Repo.get_by!(Room, slug: @default_room_slug)
  end

  @doc """
  Lists all users in deterministic insertion order.

  ## Examples

      iex> is_list(Cordis.Chat.list_users())
      true
  """
  @spec list_users() :: [User.t()]
  def list_users do
    User
    |> order_by([u], asc: u.inserted_at, asc: u.id)
    |> Repo.all()
  end

  @doc """
  Returns a user by UUID string, or `nil` for missing or malformed UUIDs.

  ## Examples

      iex> Cordis.Chat.get_user("not-a-valid-uuid")
      nil

      iex> Cordis.Chat.get_user(nil)
      nil
  """
  @spec get_user(term()) :: User.t() | nil
  def get_user(id) when is_binary(id) do
    case Ecto.UUID.cast(id) do
      {:ok, uuid} -> Repo.get(User, uuid)
      :error -> nil
    end
  end

  def get_user(_id), do: nil

  @doc """
  Creates a new user.

  Names are not unique, so this always inserts on a fresh join.

  ## Examples

      iex> {:ok, user} = Cordis.Chat.create_user(%{"name" => "Ada"})
      iex> user.name
      "Ada"
  """
  @spec create_user(map()) :: {:ok, User.t()} | {:error, Ecto.Changeset.t()}
  def create_user(attrs) do
    case Repo.insert(User.changeset(%User{}, attrs)) do
      {:ok, user} ->
        Phoenix.PubSub.broadcast(Cordis.PubSub, @users_topic, {:user_created, user})
        {:ok, user}

      {:error, changeset} ->
        {:error, changeset}
    end
  end

  @doc """
  Persists a message for the given room and user, then broadcasts it.

  ## Examples

      iex> room = Cordis.Chat.ensure_default_room()
      iex> {:ok, user} = Cordis.Chat.create_user(%{"name" => "Ada"})
      iex> {:ok, message} = Cordis.Chat.create_message(room, user, %{"body" => "hello"})
      iex> message.body
      "hello"
  """
  @spec create_message(Room.t(), User.t(), map()) ::
          {:ok, Message.t()} | {:error, Ecto.Changeset.t()}
  def create_message(%Room{} = room, %User{} = user, attrs) do
    result =
      room
      |> Ecto.build_assoc(:messages)
      |> Message.changeset(attrs)
      |> Ecto.Changeset.put_assoc(:user, user)
      |> Repo.insert()

    case result do
      {:ok, message} ->
        message = Repo.preload(message, :user)
        Phoenix.PubSub.broadcast(Cordis.PubSub, room_topic(room.id), {:message_created, message})
        {:ok, message}

      {:error, changeset} ->
        {:error, changeset}
    end
  end

  @type message_cursor :: {DateTime.t(), binary()} | nil

  @doc """
  Returns a page of messages for a room, oldest-to-newest.

  The cursor points at the oldest loaded message; pass `nil` for the latest page.

  ## Examples

      iex> room = Cordis.Chat.ensure_default_room()
      iex> {messages, has_more, _cursor} = Cordis.Chat.list_messages_before(room, nil, 50)
      iex> is_list(messages) and is_boolean(has_more)
      true
  """
  @spec list_messages_before(Room.t(), message_cursor(), pos_integer()) ::
          {[Message.t()], boolean(), message_cursor()}
  def list_messages_before(%Room{} = room, cursor, limit) do
    rows =
      Message
      |> where([m], m.room_id == ^room.id)
      |> maybe_apply_cursor(cursor)
      |> order_by([m], desc: m.inserted_at, desc: m.id)
      |> limit(^limit + 1)
      |> preload(:user)
      |> Repo.all()

    {page_desc, has_more} =
      if length(rows) > limit do
        {Enum.take(rows, limit), true}
      else
        {rows, false}
      end

    page_asc = Enum.reverse(page_desc)
    oldest_cursor = page_asc |> List.first() |> to_cursor()
    {page_asc, has_more, oldest_cursor}
  end

  @doc """
  Subscribes the current process to user-created events.

  ## Examples

      iex> Cordis.Chat.subscribe_users()
      :ok
  """
  @spec subscribe_users() :: :ok | {:error, term()}
  def subscribe_users do
    Phoenix.PubSub.subscribe(Cordis.PubSub, @users_topic)
  end

  @doc """
  Subscribes the current process to a room's message events.

  ## Examples

      iex> room = Cordis.Chat.ensure_default_room()
      iex> Cordis.Chat.subscribe(room)
      :ok
  """
  @spec subscribe(Room.t()) :: :ok | {:error, term()}
  def subscribe(%Room{} = room) do
    Phoenix.PubSub.subscribe(Cordis.PubSub, room_topic(room.id))
  end

  @doc """
  Returns the PubSub topic for a room UUID.

  ## Examples

      iex> Cordis.Chat.room_topic("general")
      "room:general"
  """
  @spec room_topic(Ecto.UUID.t()) :: String.t()
  def room_topic(room_id), do: "room:#{room_id}"

  defp maybe_apply_cursor(query, nil), do: query

  defp maybe_apply_cursor(query, {inserted_at, id}) do
    where(
      query,
      [m],
      m.inserted_at < ^inserted_at or
        (m.inserted_at == ^inserted_at and m.id < ^id)
    )
  end

  defp to_cursor(nil), do: nil
  defp to_cursor(%Message{inserted_at: inserted_at, id: id}), do: {inserted_at, id}
end
