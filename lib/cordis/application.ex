defmodule Cordis.Application do
  # See https://elixir.hexdocs.pm/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      CordisWeb.Telemetry,
      Cordis.Repo,
      {DNSCluster, query: Application.get_env(:cordis, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: Cordis.PubSub},
      CordisWeb.Presence,
      # Start a worker by calling: Cordis.Worker.start_link(arg)
      # {Cordis.Worker, arg},
      # Start to serve requests, typically the last entry
      CordisWeb.Endpoint
    ]

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Cordis.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    CordisWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
