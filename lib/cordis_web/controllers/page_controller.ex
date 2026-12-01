defmodule CordisWeb.PageController do
  use CordisWeb, :controller

  def home(conn, _params) do
    render(conn, :home)
  end
end
