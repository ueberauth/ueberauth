defmodule Ueberauth.Strategy.TwitterTest do
  # Not async: these tests point the shared OAuth config at a local server.
  use ExUnit.Case, async: false
  import Plug.Test

  alias Ueberauth.Strategy.Twitter

  setup do
    Application.put_env(:ueberauth, Twitter.OAuth,
      consumer_key: "consumer_key",
      consumer_secret: "consumer_secret"
    )

    on_exit(fn -> Application.delete_env(:ueberauth, Twitter.OAuth) end)
  end

  defp callback(session) do
    conn(:get, "/auth/twitter/callback", %{"oauth_verifier" => "verifier"})
    |> init_test_session(session)
    |> Twitter.handle_callback!()
  end

  defp failure_error(conn) do
    assert %Ueberauth.Failure{errors: [error]} = conn.assigns.ueberauth_failure
    error
  end

  # Serves one canned HTTP response on a local port and points the OAuth
  # client at it.
  defp serve_once(status_line, content_type, body) do
    {:ok, listen} = :gen_tcp.listen(0, [:binary, active: false, reuseaddr: true])
    {:ok, port} = :inet.port(listen)

    spawn_link(fn ->
      {:ok, socket} = :gen_tcp.accept(listen)
      {:ok, _request} = :gen_tcp.recv(socket, 0)

      :gen_tcp.send(socket, [
        "HTTP/1.1 #{status_line}\r\n",
        "content-type: #{content_type}\r\n",
        "content-length: #{byte_size(body)}\r\n",
        "connection: close\r\n\r\n",
        body
      ])

      :gen_tcp.close(socket)
    end)

    config = Application.get_env(:ueberauth, Twitter.OAuth)
    Application.put_env(:ueberauth, Twitter.OAuth, [{:site, "http://127.0.0.1:#{port}"} | config])
  end

  test "sets an error when the session has no request token" do
    error = callback(%{}) |> failure_error()

    assert error.message_key == "access_token"
    assert error.message == "missing request token"
  end

  test "sets an error when Twitter returns an API error" do
    serve_once(
      "403 Forbidden",
      "application/json",
      ~s({"errors":[{"code":89,"message":"Invalid or expired token."}]})
    )

    error = callback(%{twitter_token: {"token", "secret"}}) |> failure_error()

    assert error.message_key == "access_token"
    assert error.message == "Invalid or expired token. (Code 89)"
  end

  test "sets an error when Twitter returns an unexpected response" do
    serve_once("403 Forbidden", "text/html", "Forbidden")

    error = callback(%{twitter_token: {"token", "secret"}}) |> failure_error()

    assert error.message_key == "access_token"
    assert error.message == ~s(403: "Forbidden")
  end
end
