defmodule Ueberauth.Strategy.Facebook.OAuthTest do
  # Mock replaces modules globally, so this cannot run concurrently.
  use ExUnit.Case, async: false

  import Mock

  alias Ueberauth.Strategy.Facebook.OAuth

  describe "client/1" do
    test "builds a client from the application config and Facebook defaults" do
      assert %OAuth2.Client{
               client_id: "client_id",
               client_secret: "client_secret",
               site: "https://graph.facebook.com",
               authorize_url: "https://www.facebook.com/dialog/oauth",
               token_url: "/oauth/access_token",
               token_method: :post,
               strategy: OAuth
             } = OAuth.client()
    end

    test "options passed in override the application config and defaults" do
      client =
        OAuth.client(client_id: "other_id", client_secret: "other_secret", token_url: "/token")

      assert client.client_id == "other_id"
      assert client.client_secret == "other_secret"
      assert client.token_url == "/token"
    end

    test "registers a JSON serializer" do
      assert Map.has_key?(OAuth.client().serializers, "application/json")
    end
  end

  describe "authorize_url!/2" do
    test "builds the Facebook dialog url with the given params" do
      uri = URI.parse(OAuth.authorize_url!(scope: "email", redirect_uri: "http://localhost/cb"))

      assert uri.host == "www.facebook.com"
      assert uri.path == "/dialog/oauth"

      assert %{
               "client_id" => "client_id",
               "response_type" => "code",
               "scope" => "email",
               "redirect_uri" => "http://localhost/cb"
             } = Plug.Conn.Query.decode(uri.query)
    end

    test "client options override the configured credentials" do
      uri = URI.parse(OAuth.authorize_url!([], client_id: "custom_id"))

      assert %{"client_id" => "custom_id"} = Plug.Conn.Query.decode(uri.query)
    end
  end

  describe "authorize_url/2" do
    test "delegates to the auth code strategy" do
      client = OAuth.authorize_url(OAuth.client(), scope: "email")

      assert client.params["response_type"] == "code"
      assert client.params["client_id"] == "client_id"
      assert client.params["scope"] == "email"
    end
  end

  describe "get_token/3" do
    test "adds the client secret and JSON accept header to the token request" do
      result = OAuth.get_token(OAuth.client(), [code: "abc"], [])

      assert result.params["client_secret"] == "client_secret"
      assert result.params["code"] == "abc"
      assert result.params["grant_type"] == "authorization_code"

      assert Enum.any?(result.headers, fn {k, v} ->
               String.downcase(k) == "accept" and v == "application/json"
             end)
    end
  end

  describe "get_token!/2" do
    test "sends the code and client secret in a POST body, not in the URL" do
      test_pid = self()

      request = fn method, _client, url, body, _headers, _opts ->
        send(test_pid, {:token_request, method, url, body})
        {:ok, %OAuth2.Response{status_code: 200, body: %{"access_token" => "tok"}}}
      end

      with_mock OAuth2.Request, request: request do
        OAuth.get_token!(code: "abc")
      end

      assert_received {:token_request, :post, url, body}
      refute url =~ "client_secret"
      refute url =~ "abc"
      assert body["client_secret"] == "client_secret"
      assert body["code"] == "abc"
    end
  end
end
