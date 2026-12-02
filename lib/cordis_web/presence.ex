defmodule CordisWeb.Presence do
  @moduledoc """
  Tracks online users for the shared chat room.

  The LiveView tracks each connected, joined process by UUID. Presence is the
  source of truth for online/offline status; it is never persisted.
  """

  use Phoenix.Presence,
    otp_app: :cordis,
    pubsub_server: Cordis.PubSub
end
