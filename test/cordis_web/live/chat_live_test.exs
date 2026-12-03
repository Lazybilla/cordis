defmodule CordisWeb.ChatLiveTest do
  use CordisWeb.ConnCase, async: false

  alias Cordis.Chat
  alias Cordis.Chat.Message
  alias Cordis.Repo
  alias CordisWeb.Presence

  defp create_user(name) do
    {:ok, user} = Chat.create_user(%{"name" => name})
    user
  end

  defp joined_conn(conn, user) do
    Plug.Test.init_test_session(conn, %{current_user_id: user.id})
  end

  defp stop_view(view) do
    pid = view.pid
    ref = Process.monitor(pid)
    GenServer.stop(pid)
    assert_receive {:DOWN, ^ref, :process, ^pid, :normal}
  end

  defp message_position(html, text) do
    {position, _length} = :binary.match(html, text)
    position
  end

  describe "anonymous visitors" do
    test "can read users and history but cannot send", %{conn: conn} do
      room = Chat.ensure_default_room()
      user = create_user("Ada")
      {:ok, _message} = Chat.create_message(room, user, %{"body" => "hello"})

      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, "#join-form")
      refute has_element?(view, "#message-form")
      assert has_element?(view, "#messages", "hello")

      render_hook(view, "send_message", %{"message" => %{"body" => "blocked"}})
      refute Repo.get_by(Message, body: "blocked")
    end
  end

  describe "sending messages" do
    test "persists first and appears for two viewers", %{conn: conn} do
      Chat.ensure_default_room()
      user = create_user("Ada")

      {:ok, sender, _html} = live(joined_conn(conn, user), ~p"/")
      {:ok, viewer, _html} = live(joined_conn(build_conn(), user), ~p"/")

      render_hook(sender, "send_message", %{"message" => %{"body" => "hello"}})

      assert Repo.get_by(Message, body: "hello")

      render(sender)
      render(viewer)

      assert has_element?(sender, "#messages", "hello")
      assert has_element?(viewer, "#messages", "hello")
    end
  end

  describe "user list" do
    test "shows duplicate names with distinct UUID elements", %{conn: conn} do
      first = create_user("Ada")
      second = create_user("Ada")

      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, "#users-#{first.id}", "Ada")
      assert has_element?(view, "#users-#{second.id}", "Ada")
    end
  end

  describe "presence" do
    test "tracks a user across multiple LiveView tabs", %{conn: conn} do
      room = Chat.ensure_default_room()
      user = create_user("Ada")
      topic = Chat.room_topic(room.id)
      :ok = Chat.subscribe(room)

      {:ok, tab_one, _html} = live(joined_conn(conn, user), ~p"/")
      assert_receive %Phoenix.Socket.Broadcast{event: "presence_diff"}, 1000
      assert Map.has_key?(Presence.list(topic), user.id)

      {:ok, tab_two, _html} = live(joined_conn(build_conn(), user), ~p"/")
      assert_receive %Phoenix.Socket.Broadcast{event: "presence_diff"}, 1000
      assert Map.has_key?(Presence.list(topic), user.id)

      stop_view(tab_two)
      assert_receive %Phoenix.Socket.Broadcast{event: "presence_diff"}, 1000
      assert Map.has_key?(Presence.list(topic), user.id)

      stop_view(tab_one)
      assert_receive %Phoenix.Socket.Broadcast{event: "presence_diff"}, 1000
      refute Map.has_key?(Presence.list(topic), user.id)
    end
  end

  describe "history" do
    test "loads a message committed while the LiveView was disconnected", %{conn: conn} do
      room = Chat.ensure_default_room()
      user = create_user("Ada")

      {:ok, view, _html} = live(joined_conn(conn, user), ~p"/")
      stop_view(view)

      {:ok, _message} = Chat.create_message(room, user, %{"body" => "while away"})

      {:ok, reconnected, _html} = live(joined_conn(build_conn(), user), ~p"/")
      assert has_element?(reconnected, "#messages", "while away")
    end

    test "load more prepends older messages in order", %{conn: conn} do
      room = Chat.ensure_default_room()
      user = create_user("Ada")

      for number <- 1..55 do
        body =
          case number do
            1 -> "oldest"
            2 -> "second-oldest"
            3 -> "third-oldest"
            4 -> "fourth-oldest"
            5 -> "fifth-oldest"
            55 -> "newest"
            _ -> "m-#{number}"
          end

        {:ok, _message} = Chat.create_message(room, user, %{"body" => body})
      end

      {:ok, view, _html} = live(joined_conn(conn, user), ~p"/")

      assert has_element?(view, "#load-more")
      assert has_element?(view, "#messages", "newest")
      refute has_element?(view, "#messages", "oldest")

      render_hook(view, "load_more")

      assert has_element?(view, "#messages", "oldest")
      assert has_element?(view, "#messages", "newest")

      html = render(view)

      assert message_position(html, "oldest") < message_position(html, "second-oldest")
      assert message_position(html, "second-oldest") < message_position(html, "third-oldest")

      assert message_position(html, "third-oldest") <
               message_position(html, "fourth-oldest")

      assert message_position(html, "fourth-oldest") < message_position(html, "fifth-oldest")
    end
  end
end
