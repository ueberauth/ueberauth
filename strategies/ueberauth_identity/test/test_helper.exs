defmodule SpecRouter do
  require Ueberauth
  use Plug.Router

  plug(:fetch_query_params)
  plug(Plug.Parsers, parsers: [:urlencoded])

  plug(Ueberauth, base_path: "/auth")

  plug(:match)
  plug(:dispatch)

  get("/auth/identity", do: send_resp(conn, 200, "identity request"))

  get "/auth/identity_with_csrf" do
    send_resp(conn, 200, conn.private[:ueberauth_state_param] || "")
  end

  match "/auth/:provider/callback" do
    send_resp(conn, 200, "#{provider} callback")
  end
end

ExUnit.start()
