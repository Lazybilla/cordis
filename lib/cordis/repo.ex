defmodule Cordis.Repo do
  use Ecto.Repo,
    otp_app: :cordis,
    adapter: Ecto.Adapters.Postgres
end
