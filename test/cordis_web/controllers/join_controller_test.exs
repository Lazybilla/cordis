defmodule CordisWeb.JoinControllerTest do
  use CordisWeb.ConnCase, async: false

  alias Cordis.Chat
  alias Cordis.Chat.User
  alias Cordis.Repo

  describe "create/2" do
    test "creates a user and stores its UUID for a fresh anonymous join", %{conn: conn} do
      conn = post(conn, ~p"/join", %{"user" => %{"name" => "Ada"}})

      assert redirected_to(conn) == "/"
      assert %User{name: "Ada"} = Repo.one(User)
      assert conn.resp_cookies["_cordis_key"]
    end

    test "the same name in a fresh session creates another user", %{conn: conn} do
      first = post(conn, ~p"/join", %{"user" => %{"name" => "Ada"}})
      second = post(build_conn(), ~p"/join", %{"user" => %{"name" => "Ada"}})

      assert redirected_to(first) == "/"
      assert redirected_to(second) == "/"
      assert Repo.aggregate(User, :count) == 2
    end

    test "a valid existing session resumes without inserting another user", %{conn: conn} do
      {:ok, user} = Chat.create_user(%{"name" => "Ada"})

      conn =
        conn
        |> Plug.Test.init_test_session(%{current_user_id: user.id})
        |> post(~p"/join", %{"user" => %{"name" => "Ada"}})

      assert redirected_to(conn) == "/"
      assert Repo.aggregate(User, :count) == 1
    end

    test "invalid names create nothing", %{conn: conn} do
      conn = post(conn, ~p"/join", %{"user" => %{"name" => "   "}})

      assert redirected_to(conn) == "/"
      assert Repo.aggregate(User, :count) == 0
    end

    test "a stale session UUID is replaced by a new user", %{conn: conn} do
      stale_id = Ecto.UUID.generate()

      conn =
        conn
        |> Plug.Test.init_test_session(%{current_user_id: stale_id})
        |> post(~p"/join", %{"user" => %{"name" => "Ada"}})

      assert redirected_to(conn) == "/"
      assert Repo.aggregate(User, :count) == 1
      refute Repo.get(User, stale_id)
    end

    test "repeated GET requests do not create users", %{conn: conn} do
      assert html_response(get(conn, ~p"/"), 200)
      assert html_response(get(conn, ~p"/"), 200)
      assert Repo.aggregate(User, :count) == 0
    end
  end
end
