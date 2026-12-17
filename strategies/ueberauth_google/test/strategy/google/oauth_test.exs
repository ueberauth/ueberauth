defmodule Ueberauth.Strategy.Google.OAuthTest do
  # Not async: the test for get/4 mocks OAuth2.Client globally, which the
  # async GoogleTest module also mocks.
  use ExUnit.Case, async: false

  import Mock

  alias Ueberauth.Strategy.Google.OAuth

  defmodule MyApp.Google do
    def client_secret(_opts), do: "custom_client_secret"
  end

  describe "client/1" do
    test "uses client secret in the config when it is not a tuple" do
      assert %OAuth2.Client{client_secret: "client_secret"} = OAuth.client()
    end

    test "generates client secret when it is using a tuple config" do
      options = [client_secret: {MyApp.Google, :client_secret}]
      assert %OAuth2.Client{client_secret: "custom_client_secret"} = OAuth.client(options)
    end
  end

  describe "get/4" do
    test "does not attach the client secret to API requests" do
      with_mock OAuth2.Client, [:passthrough], get: fn client, _url, _headers, _opts -> {:ok, client} end do
        token = OAuth2.AccessToken.new("access_token")
        assert {:ok, client} = OAuth.get(token, "https://example.com/userinfo")
        assert client.token == token
        refute Map.has_key?(client.params, "client_secret")
      end
    end
  end
end
