defmodule Cordis.Chat.Room do
  @moduledoc """
  A chat room that owns messages.

  The current application uses one default room, but `room_id` on messages keeps
  the model extensible to additional rooms later.
  """

  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  @type t :: %__MODULE__{}

  schema "rooms" do
    field :name, :string
    field :slug, :string

    has_many :messages, Cordis.Chat.Message

    timestamps(type: :utc_datetime_usec)
  end
end
