defmodule Support.PreassignedAuth do
  @moduledoc false

  use Ueberauth.Strategy, ignores_csrf_attack: true

  def handle_callback!(conn) do
    Plug.Conn.assign(conn, :ueberauth_auth, options(conn)[:auth])
  end
end
