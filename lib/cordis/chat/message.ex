defmodule Cordis.Chat.Message do
  @moduledoc """
  A persisted chat message belonging to a room and a user.
  """

  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  @type t :: %__MODULE__{}

  schema "messages" do
    field :body, :string

    belongs_to :room, Cordis.Chat.Room
    belongs_to :user, Cordis.Chat.User

    timestamps(type: :utc_datetime_usec)
  end

  @max_body_length 2000

  @doc """
  Validates message attributes.

  ## Examples

      iex> Cordis.Chat.Message.changeset(%Cordis.Chat.Message{}, %{"body" => "hello"}).valid?
      true

      iex> Cordis.Chat.Message.changeset(%Cordis.Chat.Message{}, %{"body" => "  "}).valid?
      false
  """
  @spec changeset(%__MODULE__{}, map()) :: Ecto.Changeset.t()
  def changeset(message, attrs) do
    message
    |> cast(attrs, [:body])
    |> validate_required([:body])
    |> update_change(:body, &String.trim/1)
    |> validate_length(:body, min: 1, max: @max_body_length)
  end
end
