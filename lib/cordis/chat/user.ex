defmodule Cordis.Chat.User do
  @moduledoc """
  A visitor that can send messages.

  The UUID is the real identity; `name` is display-only and may be duplicated.
  """

  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  @type t :: %__MODULE__{}

  schema "users" do
    field :name, :string

    has_many :messages, Cordis.Chat.Message

    timestamps(type: :utc_datetime_usec)
  end

  @max_name_length 50

  @doc """
  Validates user attributes.

  ## Examples

      iex> Cordis.Chat.User.changeset(%Cordis.Chat.User{}, %{"name" => "Ada"}).valid?
      true

      iex> Cordis.Chat.User.changeset(%Cordis.Chat.User{}, %{"name" => "  "}).valid?
      false
  """
  @spec changeset(%__MODULE__{}, map()) :: Ecto.Changeset.t()
  def changeset(user, attrs) do
    user
    |> cast(attrs, [:name])
    |> validate_required([:name])
    |> update_change(:name, &String.trim/1)
    |> validate_length(:name, min: 1, max: @max_name_length)
  end
end
