defmodule Ueberauth.Strategy.TwitterTest do
  use ExUnit.Case, async: true
  import Plug.Test

  alias Ueberauth.Strategy.Twitter

  setup do
    Application.put_env(:ueberauth, Twitter.OAuth,
      consumer_key: "consumer_key",
      consumer_secret: "consumer_secret"
    )

    :ok
  end

  test "handle_callback!/1 sets an error when the session has no request token" do
    conn =
      conn(:get, "/auth/twitter/callback", %{"oauth_verifier" => "verifier"})
      |> init_test_session(%{})
      |> Twitter.handle_callback!()

    assert %Ueberauth.Failure{errors: [error]} = conn.assigns.ueberauth_failure
    assert error.message_key == "access_token"
    assert error.message == "missing request token"
  end
end
