defmodule Ueberauth.Strategy.Apple.OAuthTest do
  use ExUnit.Case, async: false
  use Mimic

  alias Ueberauth.Strategy.Apple.OAuth

  defmodule Helpers do
    def client_id, do: "com.example.from-mfa"
    def client_id(suffix), do: "com.example.#{suffix}"

    def secret(opts), do: "generated-for-#{opts[:client_id]}"
  end

  setup do
    original = Application.get_env(:ueberauth, OAuth, [])
    on_exit(fn -> Application.put_env(:ueberauth, OAuth, original) end)
    %{original: original}
  end

  describe "client/1" do
    test "builds a client with Apple defaults and configured credentials" do
      client = OAuth.client()

      assert client.client_id == "com.example.my-app"
      assert client.client_secret == "client-secret-abc123"
      assert client.site == "https://appleid.apple.com"
      assert client.authorize_url == "/auth/authorize"
      assert client.token_url == "/auth/token"
      assert client.strategy == OAuth
    end

    test "registers the JSON serializer from Ueberauth" do
      client = OAuth.client()
      assert client.serializers["application/json"] == Ueberauth.json_library()
    end

    test "passes options through to the client" do
      client = OAuth.client(redirect_uri: "https://my-app.example.com/cb")
      assert client.redirect_uri == "https://my-app.example.com/cb"
    end

    test "falls back to call options when config does not set a value", %{original: original} do
      Application.put_env(:ueberauth, OAuth, Keyword.delete(original, :client_id))

      assert OAuth.client(client_id: "com.example.opt").client_id == "com.example.opt"
    end

    test "resolves {module, function, args} config values", %{original: original} do
      Application.put_env(
        :ueberauth,
        OAuth,
        Keyword.put(original, :client_id, {Helpers, :client_id, ["mfa-arg"]})
      )

      assert OAuth.client().client_id == "com.example.mfa-arg"

      Application.put_env(
        :ueberauth,
        OAuth,
        Keyword.put(original, :client_id, {Helpers, :client_id, []})
      )

      assert OAuth.client().client_id == "com.example.from-mfa"
    end

    test "generates the secret from a {module, function} tuple", %{original: original} do
      Application.put_env(
        :ueberauth,
        OAuth,
        Keyword.put(original, :client_secret, {Helpers, :secret})
      )

      assert OAuth.client().client_secret == "generated-for-com.example.my-app"
    end

    test "generated secret receives the resolved options", %{original: original} do
      config =
        original
        |> Keyword.put(:client_id, {Helpers, :client_id, ["resolved"]})
        |> Keyword.put(:client_secret, {Helpers, :secret})

      Application.put_env(:ueberauth, OAuth, config)

      assert OAuth.client().client_secret == "generated-for-com.example.resolved"
    end
  end

  describe "authorize_url!/2" do
    test "builds the Apple authorize URL with params" do
      url =
        OAuth.authorize_url!(
          [scope: "name email", state: "state-abc123"],
          redirect_uri: "https://my-app.example.com/cb"
        )

      uri = URI.parse(url)
      query = URI.decode_query(uri.query)

      assert uri.host == "appleid.apple.com"
      assert uri.path == "/auth/authorize"
      assert query["client_id"] == "com.example.my-app"
      assert query["response_type"] == "code"
      assert query["scope"] == "name email"
      assert query["state"] == "state-abc123"
      assert query["redirect_uri"] == "https://my-app.example.com/cb"
    end
  end

  describe "get_access_token/2" do
    test "returns the token on success" do
      token = %OAuth2.AccessToken{access_token: "access-abc123"}

      expect(OAuth2.Client, :get_token, fn client, params ->
        assert client.client_id == "com.example.my-app"
        assert params == [code: "code-abc123"]
        {:ok, %OAuth2.Client{token: token}}
      end)

      assert {:ok, ^token} = OAuth.get_access_token(code: "code-abc123")
    end

    test "passes client options through" do
      expect(OAuth2.Client, :get_token, fn client, _params ->
        assert client.redirect_uri == "https://my-app.example.com/cb"
        {:ok, %OAuth2.Client{token: %OAuth2.AccessToken{access_token: "a"}}}
      end)

      assert {:ok, _} =
               OAuth.get_access_token([code: "c"], redirect_uri: "https://my-app.example.com/cb")
    end

    test "returns the error code from an error response" do
      expect(OAuth2.Client, :get_token, fn _client, _params ->
        {:error, %OAuth2.Response{status_code: 400, body: %{"error" => "invalid_grant"}}}
      end)

      assert {:error, {"invalid_grant", "error requesting token"}} =
               OAuth.get_access_token(code: "bad")
    end

    test "returns an error for a transport failure" do
      expect(OAuth2.Client, :get_token, fn _client, _params ->
        {:error, %OAuth2.Error{reason: :econnrefused}}
      end)

      assert {:error, {"token_request_failed", "error requesting token"}} =
               OAuth.get_access_token(code: "code-abc123")
    end

    test "returns an error for an error response without a JSON error body" do
      expect(OAuth2.Client, :get_token, fn _client, _params ->
        {:error, %OAuth2.Response{status_code: 502, body: "<html>Bad Gateway</html>"}}
      end)

      assert {:error, {"token_request_failed", "error requesting token"}} =
               OAuth.get_access_token(code: "code-abc123")
    end
  end

  describe "get/4" do
    test "sends the client secret as a param with the token" do
      token = %OAuth2.AccessToken{access_token: "access-abc123"}

      expect(OAuth2.Client, :get, fn client, url, headers, opts ->
        assert client.token == token
        assert client.params["client_secret"] == "client-secret-abc123"
        assert url == "/userinfo"
        assert headers == [{"x-test", "1"}]
        assert opts == [timeout: 1]
        {:ok, %OAuth2.Response{status_code: 200, body: %{}}}
      end)

      assert {:ok, %OAuth2.Response{status_code: 200}} =
               OAuth.get(token, "/userinfo", [{"x-test", "1"}], timeout: 1)
    end
  end

  describe "strategy callbacks" do
    test "authorize_url/2 delegates to the auth code strategy" do
      client = OAuth.client(redirect_uri: "https://my-app.example.com/cb")
      client = OAuth.authorize_url(client, state: "state-abc123")

      assert client.params["response_type"] == "code"
      assert client.params["client_id"] == "com.example.my-app"
      assert client.params["state"] == "state-abc123"
    end

    test "get_token/3 adds the client secret and Accept header" do
      client = OAuth.client()
      client = OAuth.get_token(client, [code: "code-abc123"], [])

      assert client.params["client_secret"] == "client-secret-abc123"
      assert client.params["code"] == "code-abc123"
      assert client.params["grant_type"] == "authorization_code"
      assert {"accept", "application/json"} in client.headers
    end
  end
end
