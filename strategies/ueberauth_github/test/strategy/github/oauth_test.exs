defmodule Ueberauth.Strategy.Github.OAuthTest do
  # Not async: several tests change the application env that client/1 reads.
  use ExUnit.Case, async: false

  import Mock

  alias Ueberauth.Strategy.Github.OAuth

  @env_key Ueberauth.Strategy.Github.OAuth

  setup do
    original = Application.fetch_env!(:ueberauth, @env_key)
    on_exit(fn -> Application.put_env(:ueberauth, @env_key, original) end)
    :ok
  end

  defp put_config(config), do: Application.put_env(:ueberauth, @env_key, config)

  describe "client/1" do
    test "builds a client with the GitHub defaults and configured credentials" do
      client = OAuth.client()

      assert %OAuth2.Client{
               client_id: "client_id",
               client_secret: "client_secret",
               site: "https://api.github.com",
               authorize_url: "https://github.com/login/oauth/authorize",
               token_url: "https://github.com/login/oauth/access_token",
               strategy: OAuth
             } = client

      assert {"user-agent", "ueberauth-github"} in client.headers
    end

    test "registers the JSON serializer" do
      assert %OAuth2.Client{serializers: %{"application/json" => json}} = OAuth.client()
      assert json == Ueberauth.json_library()
    end

    test "options override the defaults and the config" do
      client = OAuth.client(site: "https://github.example.com/api/v3", client_id: "other")

      assert client.site == "https://github.example.com/api/v3"
      assert client.client_id == "other"
    end

    test "config can override the default urls (e.g. GitHub Enterprise)" do
      put_config(
        client_id: "id",
        client_secret: "secret",
        token_url: "https://ghe.example.com/token"
      )

      assert OAuth.client().token_url == "https://ghe.example.com/token"
    end

    test "reads credentials from the environment with {:system, var}" do
      System.put_env("UEBERAUTH_GITHUB_TEST_ID", "env_id")
      System.put_env("UEBERAUTH_GITHUB_TEST_SECRET", "env_secret")

      on_exit(fn ->
        System.delete_env("UEBERAUTH_GITHUB_TEST_ID")
        System.delete_env("UEBERAUTH_GITHUB_TEST_SECRET")
      end)

      put_config(
        client_id: {:system, "UEBERAUTH_GITHUB_TEST_ID"},
        client_secret: {:system, "UEBERAUTH_GITHUB_TEST_SECRET"}
      )

      assert %OAuth2.Client{client_id: "env_id", client_secret: "env_secret"} = OAuth.client()
    end

    test "raises when a {:system, var} variable is not set" do
      System.delete_env("UEBERAUTH_GITHUB_TEST_MISSING")
      put_config(client_id: {:system, "UEBERAUTH_GITHUB_TEST_MISSING"}, client_secret: "secret")

      assert_raise RuntimeError,
                   ~r/"UEBERAUTH_GITHUB_TEST_MISSING" missing from environment/,
                   fn ->
                     OAuth.client()
                   end
    end

    test "raises when client_id is missing from the config" do
      put_config(client_secret: "secret")

      assert_raise RuntimeError, ~r/:client_id missing from config/, fn -> OAuth.client() end
    end

    test "raises when client_secret is missing from the config" do
      put_config(client_id: "id")

      assert_raise RuntimeError, ~r/:client_secret missing from config/, fn -> OAuth.client() end
    end

    test "raises when the config is not a keyword list" do
      put_config(%{client_id: "id", client_secret: "secret"})

      assert_raise RuntimeError, ~r/is not a keyword list/, fn -> OAuth.client() end
    end

    test "raises when the whole config is missing" do
      Application.delete_env(:ueberauth, @env_key)

      assert_raise ArgumentError, fn -> OAuth.client() end
    end
  end

  describe "authorize_url!/2" do
    test "builds the GitHub authorize url from the params" do
      uri = [scope: "user,repo", state: "abc"] |> OAuth.authorize_url!() |> URI.parse()

      assert uri.host == "github.com"
      assert uri.path == "/login/oauth/authorize"

      assert %{
               "client_id" => "client_id",
               "response_type" => "code",
               "scope" => "user,repo",
               "state" => "abc"
             } = Plug.Conn.Query.decode(uri.query)
    end

    test "client options can be passed as the second argument" do
      url = OAuth.authorize_url!([], client_id: "other")

      assert url
             |> URI.parse()
             |> Map.fetch!(:query)
             |> Plug.Conn.Query.decode()
             |> Map.fetch!("client_id") == "other"
    end
  end

  describe "authorize_url/2 (strategy callback)" do
    test "delegates to the auth code strategy" do
      params = OAuth.client() |> OAuth.authorize_url(scope: "user") |> Map.fetch!(:params)

      assert params["scope"] == "user"
      assert params["response_type"] == "code"
      assert params["client_id"] == "client_id"
    end
  end

  describe "get_token/3 (strategy callback)" do
    test "sends the client secret and asks for a JSON response" do
      client = OAuth.client()
      result = OAuth.get_token(client, [code: "the_code"], [])

      assert result.params["client_secret"] == "client_secret"
      assert result.params["code"] == "the_code"
      assert result.params["grant_type"] == "authorization_code"
      # OAuth2 2.x lowercases header names, 1.x does not.
      assert Enum.any?(result.headers, fn {k, v} ->
               String.downcase(k) == "accept" and v == "application/json"
             end)
    end
  end

  describe "get/4" do
    test "sends the client secret as a param with the token's request" do
      token = OAuth2.AccessToken.new("tok")

      with_mock OAuth2.Client, [:passthrough],
        get: fn client, url, headers, opts -> {:ok, {client, url, headers, opts}} end do
        assert {:ok, {client, "/user", [{"x", "y"}], [timeout: 1]}} =
                 OAuth.get(token, "/user", [{"x", "y"}], timeout: 1)

        assert client.token == token
        assert client.params["client_secret"] == "client_secret"
      end
    end
  end

  describe "get_token!/2" do
    test "returns the token from the client" do
      token = OAuth2.AccessToken.new("tok")

      with_mock OAuth2.Client, [:passthrough],
        get_token!: fn client, _params, _headers, _opts -> %{client | token: token} end do
        assert OAuth.get_token!(code: "abc") == token
        assert_called(OAuth2.Client.get_token!(:_, [code: "abc"], [], []))
      end
    end

    test "passes headers and options through" do
      token = OAuth2.AccessToken.new("tok")

      with_mock OAuth2.Client, [:passthrough],
        get_token!: fn client, _params, _headers, _opts -> %{client | token: token} end do
        OAuth.get_token!([code: "abc"], headers: [{"x", "y"}], options: [timeout: 5])
        assert_called(OAuth2.Client.get_token!(:_, [code: "abc"], [{"x", "y"}], timeout: 5))
      end
    end
  end
end
