defmodule Cordis.ChatTest do
  use Cordis.DataCase, async: false

  doctest Cordis.Chat.User
  doctest Cordis.Chat.Message
  doctest Cordis.Chat

  alias Cordis.Chat
  alias Cordis.Chat.Message
  alias Cordis.Repo

  describe "users" do
    test "duplicate names create distinct UUID users" do
      {:ok, first} = Chat.create_user(%{"name" => "Ada"})
      {:ok, second} = Chat.create_user(%{"name" => "Ada"})

      assert first.id != second.id
      assert Enum.map(Chat.list_users(), & &1.name) == ["Ada", "Ada"]
    end

    test "rejects blank and oversized names" do
      assert {:error, changeset} = Chat.create_user(%{"name" => "  "})
      assert "can't be blank" in errors_on(changeset).name

      assert {:error, changeset} = Chat.create_user(%{"name" => String.duplicate("a", 51)})
      assert "should be at most 50 character(s)" in errors_on(changeset).name
    end
  end

  describe "rooms" do
    test "default room creation is idempotent" do
      assert %{id: id} = Chat.ensure_default_room()
      assert %{id: ^id} = Chat.ensure_default_room()
    end
  end

  describe "messages" do
    test "persists a message with room and user associations" do
      room = Chat.ensure_default_room()
      {:ok, user} = Chat.create_user(%{"name" => "Ada"})

      assert {:ok, message} = Chat.create_message(room, user, %{"body" => "hello"})
      assert message.body == "hello"

      loaded = Repo.get_by!(Message, body: "hello") |> Repo.preload(:user)
      assert loaded.room_id == room.id
      assert loaded.user_id == user.id
      assert loaded.user.name == "Ada"
    end

    test "rejects blank and oversized message bodies" do
      room = Chat.ensure_default_room()
      {:ok, user} = Chat.create_user(%{"name" => "Ada"})

      assert {:error, changeset} = Chat.create_message(room, user, %{"body" => "  "})
      assert "can't be blank" in errors_on(changeset).body

      assert {:error, changeset} =
               Chat.create_message(room, user, %{"body" => String.duplicate("a", 2001)})

      assert "should be at most 2000 character(s)" in errors_on(changeset).body
    end

    test "broadcasts only after a successful insert" do
      room = Chat.ensure_default_room()
      {:ok, user} = Chat.create_user(%{"name" => "Ada"})

      :ok = Phoenix.PubSub.subscribe(Cordis.PubSub, Chat.room_topic(room.id))

      assert {:ok, message} = Chat.create_message(room, user, %{"body" => "hello"})
      assert_receive {:message_created, ^message}
    end
  end

  describe "history pagination" do
    test "returns newest page first and older pages without duplication or omission" do
      room = Chat.ensure_default_room()
      {:ok, user} = Chat.create_user(%{"name" => "Pager"})

      for number <- 1..55 do
        assert {:ok, _message} = Chat.create_message(room, user, %{"body" => "msg-#{number}"})
      end

      {first_page, has_more, cursor} = Chat.list_messages_before(room, nil, 50)
      assert length(first_page) == 50
      assert has_more
      assert Enum.map(first_page, & &1.body) == Enum.map(6..55, &"msg-#{&1}")

      {second_page, has_more, _cursor} = Chat.list_messages_before(room, cursor, 50)
      assert Enum.map(second_page, & &1.body) == Enum.map(1..5, &"msg-#{&1}")
      refute has_more

      all_ids =
        (first_page ++ second_page)
        |> Enum.map(& &1.id)
        |> Enum.uniq()

      assert length(all_ids) == 55
    end
  end
end
