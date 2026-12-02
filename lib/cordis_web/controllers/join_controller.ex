defmodule CordisWeb.JoinController do
  @moduledoc """
  Handles the anonymous join form and stores the joined user's UUID in session.
  """

  use CordisWeb, :controller

  alias Cordis.Chat

  @doc """
  Joins a visitor as a new or existing user.

  If the session already has a valid `current_user_id`, the visitor is resumed
  without creating another user. Otherwise the submitted name creates a new
  user, and its UUID is stored in the signed session.
  """
  @spec create(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def create(conn, %{"user" => %{"name" => name}}) do
    Chat.ensure_default_room()

    case Chat.get_user(get_session(conn, :current_user_id)) do
      nil ->
        case Chat.create_user(%{"name" => name}) do
          {:ok, user} ->
            conn
            |> put_session(:current_user_id, user.id)
            |> configure_session(renew: true)
            |> put_flash(:info, "Joined as #{user.name}")
            |> redirect(to: ~p"/")

          {:error, _changeset} ->
            conn
            |> put_flash(:error, "Name must be 1-50 characters.")
            |> redirect(to: ~p"/")
        end

      _user ->
        conn
        |> put_flash(:info, "Welcome back")
        |> redirect(to: ~p"/")
    end
  end

  def create(conn, _params) do
    conn
    |> put_flash(:error, "Name must be 1-50 characters.")
    |> redirect(to: ~p"/")
  end
end
