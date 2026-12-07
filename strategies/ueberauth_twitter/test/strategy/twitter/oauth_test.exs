defmodule Ueberauth.Strategy.Twitter.OAuthTest do
  use ExUnit.Case, async: true

  alias Ueberauth.Strategy.Twitter.OAuth

  setup do
    Application.put_env(:ueberauth, OAuth,
      consumer_key: "consumer_key",
      consumer_secret: "consumer_secret"
    )

    :ok
  end

  test "access_token!/2: raises an appropriate error on auth failure" do
    assert_raise RuntimeError, ~r/401/i, fn ->
      OAuth.access_token!({"badtoken", "badsecret"}, "badverifier")
    end
  end

  test "access_token!/2 raises an appropriate error on network failure" do
    assert_raise RuntimeError, ~r/nxdomain/i, fn ->
      OAuth.access_token!({"token", "secret"}, "verifier", site: "https://bogusapi.twitter.com")
    end
  end

  test "request_token!/2: raises an appropriate error on auth failure" do
    assert_raise RuntimeError, ~r/401/i, fn ->
      OAuth.request_token!([], redirect_uri: "some/uri")
    end
  end

  test "request_token!/2: raises an appropriate error on network failure" do
    assert_raise RuntimeError, ~r/nxdomain/i, fn ->
      OAuth.request_token!([], site: "https://bogusapi.twitter.com", redirect_uri: "some/uri")
    end
  end

  test "access_token/2 returns an error when there is no request token" do
    assert {:error, "missing request token"} = OAuth.access_token(nil, "verifier")
  end

  describe "decode_response/1" do
    test "returns a string error for an unexpected status without an errors body" do
      response = {:ok, %{status_code: 403, body: "Forbidden", headers: []}}

      assert {:error, "403: \"Forbidden\""} = OAuth.decode_response(response)
    end

    test "returns an ApiError for a Twitter errors body" do
      body = %{"errors" => [%{"code" => 32, "message" => "Nope"}]}
      response = {:ok, %{status_code: 403, body: body}}

      assert {:error, %OAuth.ApiError{code: 32, message: "Nope"}} =
               OAuth.decode_response(response)
    end

    test "returns a string error for anything else" do
      assert {:error, "unexpected response: :boom"} = OAuth.decode_response(:boom)
    end

    test "errors from request_token!/2 can be raised" do
      {:error, error} = OAuth.decode_response({:ok, %{status_code: 403, body: "x", headers: []}})

      assert_raise RuntimeError, ~r/403/, fn -> raise error end
    end
  end
end
