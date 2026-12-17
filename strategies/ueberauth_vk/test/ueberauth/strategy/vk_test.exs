defmodule Ueberauth.Strategy.VKTest do
  # Test resources:
  use ExUnit.Case, async: false

  import Mock
  import Plug.Conn
  import Plug.Test
  import Ueberauth.Strategy.Helpers, only: [with_state_param: 2]

  # Custom data:
  import Ueberauth.Strategy.VK, only: [info: 1]
  alias Ueberauth.Auth.Info

  # Initializing utils:
  doctest Ueberauth.Strategy.VK

  @test_email "test@mail.ru"
  @secret_key_base String.duplicate("test-secret", 8)

  # Setups:
  setup_all do
    # Creating token:
    token = %{other_params: %{"email" => @test_email}}

    # Read the fixture with the user information:
    {:ok, json} =
      "test/fixtures/vk.json"
      |> Path.expand()
      |> File.read()

    user_info = Jason.decode!(json)

    {:ok, %{user_info: user_info, token: token}}
  end

  # Tests:

  test "request phase redirects to VK with the CSRF state param" do
    conn = request("/auth/vk")

    assert conn.status == 302
    [location] = get_resp_header(conn, "location")
    assert %URI{host: "oauth.vk.com", path: "/authorize", query: query} = URI.parse(location)

    params = URI.decode_query(query)
    assert params["client_id"] == "appid"
    assert params["display"] == "page"
    assert params["redirect_uri"] == "http://www.example.com/auth/vk/callback"
    assert params["state"] != ""
    assert params["state"] == state_param(conn)
  end

  test "request phase ignores a state passed in the query string" do
    conn = request("/auth/vk?state=attacker")

    [location] = get_resp_header(conn, "location")
    %URI{query: query} = URI.parse(location)

    assert URI.decode_query(query)["state"] == state_param(conn)
  end

  test "request phase ignores the scope request param by default" do
    assert redirect_query(request("/auth/vk?scope=offline,messages"))["scope"] == ""
  end

  test "request phase sends default_scope instead of the scope request param" do
    conn = request("/auth/vk?scope=offline,messages", default_scope: "friends")

    assert redirect_query(conn)["scope"] == "friends"
  end

  test "request phase ignores the scope request param when allowed_request_params lists :scope" do
    conn = request("/auth/vk?scope=offline", allowed_request_params: [:display, :scope, :state])

    assert redirect_query(conn)["scope"] == ""
  end

  test "request phase uses a scope request param that allowed_scopes allows" do
    conn = request("/auth/vk?scope=email,friends", allowed_scopes: ["email", "friends"])

    assert redirect_query(conn)["scope"] == "email,friends"
  end

  test "request phase ignores a scope request param with a scope allowed_scopes lacks" do
    conn = request("/auth/vk?scope=email,offline", allowed_scopes: ["email", "friends"])

    assert redirect_query(conn)["scope"] == ""
  end

  test "request phase uses any scope request param with allowed_scopes: :any" do
    conn = request("/auth/vk?scope=offline,messages", allowed_scopes: :any)

    assert redirect_query(conn)["scope"] == "offline,messages"
  end

  test "callback phase with the state VK echoes back from the redirect", fixtures do
    request_conn = request("/auth/vk")

    with_vk(fixtures, fn ->
      conn = callback(request_conn, %{code: "code_abc", state: redirect_state(request_conn)})

      auth = conn.assigns.ueberauth_auth

      assert auth.provider == :vk
      assert auth.strategy == Ueberauth.Strategy.VK
      assert auth.uid == 210_700_286
      assert auth.credentials.token == "vk_token"
    end)
  end

  test "callback phase does not report the unverified email by default", fixtures do
    request_conn = request("/auth/vk")

    with_vk(fixtures, fn ->
      conn = callback(request_conn, %{code: "code_abc", state: redirect_state(request_conn)})

      auth = conn.assigns.ueberauth_auth

      assert auth.info.email == nil
      assert auth.extra.raw_info.token.other_params["email"] == @test_email
    end)
  end

  test "allow_unverified_email: true reports the email", fixtures do
    request_conn = request("/auth/vk")
    opts = [allow_unverified_email: true]

    with_vk(fixtures, fn ->
      conn =
        callback(request_conn, %{code: "code_abc", state: redirect_state(request_conn)}, opts)

      assert conn.assigns.ueberauth_auth.info.email == @test_email
    end)
  end

  test "allow_unverified_email values other than true do not report the email", fixtures do
    for value <- [nil, false, "true", 1] do
      request_conn = request("/auth/vk")
      opts = [allow_unverified_email: value]

      with_vk(fixtures, fn ->
        conn =
          callback(request_conn, %{code: "code_abc", state: redirect_state(request_conn)}, opts)

        assert conn.assigns.ueberauth_auth.info.email == nil
      end)
    end
  end

  test "uid_field :email fails without allow_unverified_email", fixtures do
    request_conn = request("/auth/vk")
    opts = [uid_field: :email]

    with_vk(fixtures, fn ->
      conn =
        callback(request_conn, %{code: "code_abc", state: redirect_state(request_conn)}, opts)

      refute conn.assigns[:ueberauth_auth]
      assert [%{message_key: "missing_email"}] = conn.assigns.ueberauth_failure.errors
    end)
  end

  test "uid_field :email fails when VK returns no email", fixtures do
    request_conn = request("/auth/vk")
    opts = [allow_unverified_email: true, uid_field: :email]

    with_vk(fixtures, fn ->
      conn =
        callback(request_conn, %{code: "no_email", state: redirect_state(request_conn)}, opts)

      refute conn.assigns[:ueberauth_auth]
      assert [%{message_key: "missing_email"}] = conn.assigns.ueberauth_failure.errors
    end)
  end

  test "uid_field :email uses the email with allow_unverified_email: true", fixtures do
    request_conn = request("/auth/vk")
    opts = [allow_unverified_email: true, uid_field: :email]

    with_vk(fixtures, fn ->
      conn =
        callback(request_conn, %{code: "code_abc", state: redirect_state(request_conn)}, opts)

      assert conn.assigns.ueberauth_auth.uid == @test_email
    end)
  end

  test "callback phase reports an error VK returns for the code", fixtures do
    request_conn = request("/auth/vk")

    with_vk(fixtures, fn ->
      conn = callback(request_conn, %{code: "bad_code", state: redirect_state(request_conn)})

      assert [%{message_key: "invalid_grant", message: "Code is invalid or expired."}] =
               conn.assigns.ueberauth_failure.errors
    end)
  end

  test "callback phase reports a VK API error when fetching the user", fixtures do
    request_conn = request("/auth/vk")

    with_vk(fixtures, fn ->
      conn = callback(request_conn, %{code: "api_error", state: redirect_state(request_conn)})

      assert [%{message_key: "vk", message: "User authorization failed"}] =
               conn.assigns.ueberauth_failure.errors
    end)
  end

  test "callback phase reports an unreachable VK", fixtures do
    request_conn = request("/auth/vk")

    with_vk(fixtures, fn ->
      conn = callback(request_conn, %{code: "timeout", state: redirect_state(request_conn)})

      assert [%{message_key: "OAuth2", message: "timeout"}] =
               conn.assigns.ueberauth_failure.errors
    end)
  end

  test "callback phase reads the uid from the users.get id field", fixtures do
    request_conn = request("/auth/vk")

    with_vk(fixtures, fn ->
      conn = callback(request_conn, %{code: "code_abc", state: redirect_state(request_conn)})

      assert fixtures.user_info["id"] == 210_700_286
      refute Map.has_key?(fixtures.user_info, "uid")
      assert conn.assigns.ueberauth_auth.uid == 210_700_286
      assert conn.assigns.ueberauth_auth.info.urls.vk == "https://vk.com/id210700286"
    end)
  end

  test "callback phase falls back to the legacy uid field", fixtures do
    request_conn = request("/auth/vk")

    with_vk(fixtures, fn ->
      conn = callback(request_conn, %{code: "legacy_uid", state: redirect_state(request_conn)})

      assert conn.assigns.ueberauth_auth.uid == 210_700_286
    end)
  end

  test "callback phase fails when users.get returns no user id", fixtures do
    request_conn = request("/auth/vk")

    with_vk(fixtures, fn ->
      conn = callback(request_conn, %{code: "no_id", state: redirect_state(request_conn)})

      refute conn.assigns[:ueberauth_auth]
      assert [%{message_key: "missing_uid"}] = conn.assigns.ueberauth_failure.errors
    end)
  end

  test "callback phase sends the access token in the users.get POST body, not the URL",
       fixtures do
    request_conn = request("/auth/vk")

    with_vk(fixtures, fn ->
      conn = callback(request_conn, %{code: "code_abc", state: redirect_state(request_conn)})

      assert conn.assigns.ueberauth_auth
      assert_received {:users_get, url, body, headers}

      assert url == "https://api.vk.com/method/users.get"
      refute url =~ "vk_token"
      assert body["access_token"] == "vk_token"
      assert body["v"] == "5.124"
      assert {"content-type", "application/x-www-form-urlencoded"} in headers
    end)
  end

  describe "callback phase fails instead of raising" do
    test "on a token response without an access token or error", fixtures do
      assert [%{message_key: "invalid_token_response"}] = callback_errors(fixtures, "token_empty")
    end

    test "on a token response that is not JSON", fixtures do
      assert [%{message_key: "invalid_token_response"}] = callback_errors(fixtures, "token_html")
    end

    test "on a 200 token response with an error", fixtures do
      assert [%{message_key: "invalid_grant", message: "Code is invalid or expired."}] =
               callback_errors(fixtures, "token_200_error")
    end

    test "on a token error response whose error is not a string", fixtures do
      assert [%{message_key: "OAuth2", message: "unexpected status 400"}] =
               callback_errors(fixtures, "token_error_map")
    end

    test "on a token error response whose description is not a string", fixtures do
      assert [%{message_key: "invalid_grant", message: ""}] =
               callback_errors(fixtures, "token_description_map")
    end

    test "on a token request error whose reason is not a string or atom", fixtures do
      assert [%{message_key: "OAuth2", message: message}] =
               callback_errors(fixtures, "token_tuple_reason")

      assert is_binary(message)
    end

    test "on a users.get request error with an atom reason", fixtures do
      assert [%{message_key: "OAuth2", message: "timeout"}] =
               callback_errors(fixtures, "users_timeout")
    end

    # oauth2 2.x returns 4xx and 5xx responses as {:error, response}.
    test "on a users.get 401 response", fixtures do
      assert [%{message_key: "token", message: "unauthorized"}] =
               callback_errors(fixtures, "users_401")
    end

    test "on a users.get 5xx response", fixtures do
      assert [%{message_key: "OAuth2", message: "unexpected status 502"}] =
               callback_errors(fixtures, "users_502")
    end

    test "on a users.get response with no users", fixtures do
      assert [%{message_key: "vk", message: "Unexpected users.get response"}] =
               callback_errors(fixtures, "users_empty")
    end

    test "on a users.get response that is not JSON", fixtures do
      assert [%{message_key: "vk", message: "Unexpected users.get response"}] =
               callback_errors(fixtures, "users_html")
    end

    test "on a users.get response whose user is not a map", fixtures do
      assert [%{message_key: "vk", message: "Unexpected users.get response"}] =
               callback_errors(fixtures, "users_non_map")
    end

    test "on a users.get error without an error_msg", fixtures do
      assert [%{message_key: "vk", message: "VK returned an error"}] =
               callback_errors(fixtures, "users_error_no_msg")
    end

    test "on a code param that is not a string", fixtures do
      assert [%{message_key: "invalid_code"}] = callback_errors(fixtures, %{"a" => "b"})
    end
  end

  test "callback phase builds the name from the names VK returns", fixtures do
    request_conn = request("/auth/vk")

    with_vk(fixtures, fn ->
      conn = callback(request_conn, %{code: "no_last_name", state: redirect_state(request_conn)})
      assert conn.assigns.ueberauth_auth.info.name == "Lindsey"

      conn = callback(request_conn, %{code: "no_names", state: redirect_state(request_conn)})
      assert conn.assigns.ueberauth_auth.info.name == nil
    end)
  end

  test "callback phase reports an expiring token as expiring", fixtures do
    request_conn = request("/auth/vk")

    with_vk(fixtures, fn ->
      conn = callback(request_conn, %{code: "expiring", state: redirect_state(request_conn)})

      credentials = conn.assigns.ueberauth_auth.credentials
      assert credentials.expires == true
      assert is_integer(credentials.expires_at)
      assert credentials.scopes == ["email", "friends"]
    end)
  end

  test "callback phase reports a token with expires_in 0 as not expiring", fixtures do
    request_conn = request("/auth/vk")

    with_vk(fixtures, fn ->
      conn = callback(request_conn, %{code: "permanent", state: redirect_state(request_conn)})

      credentials = conn.assigns.ueberauth_auth.credentials
      assert credentials.expires == false
      assert credentials.expires_at == nil
    end)
  end

  test "callback phase reports a token without expiry or scope", fixtures do
    request_conn = request("/auth/vk")

    with_vk(fixtures, fn ->
      conn = callback(request_conn, %{code: "code_abc", state: redirect_state(request_conn)})

      credentials = conn.assigns.ueberauth_auth.credentials
      assert credentials.expires == false
      assert credentials.expires_at == nil
      assert credentials.scopes == []
    end)
  end

  test "callback phase calls users.get with the configured api_version", fixtures do
    request_conn = request("/auth/vk")
    opts = [api_version: "5.199"]

    with_vk(fixtures, fn ->
      callback(request_conn, %{code: "code_abc", state: redirect_state(request_conn)}, opts)

      assert_received {:users_get, _url, %{"v" => "5.199"}, _headers}
    end)
  end

  test "callback phase rejects a state that does not match the cookie" do
    request_conn = request("/auth/vk")
    conn = callback(request_conn, %{code: "code_abc", state: "forged"})

    assert [%{message_key: "csrf_attack"}] = conn.assigns.ueberauth_failure.errors
  end

  test "user information parsing", fixtures do
    user_info = fixtures.user_info
    token = fixtures.token

    conn = %Plug.Conn{
      private: %{
        ueberauth_request_options: %{options: [allow_unverified_email: true]},
        vk_user: user_info,
        vk_token: token
      }
    }

    assert info(conn) == %Info{
             email: @test_email,
             name: "Lindsey Stirling",
             first_name: "Lindsey",
             last_name: "Stirling",
             nickname: nil,
             location: "Moscow",
             description: "some info",
             image: "100.jpg",
             urls: %{
               vk: "https://vk.com/id210700286"
             }
           }
  end

  # Stubs the token exchange and users.get calls the strategy makes to VK.
  defp with_vk(fixtures, fun) do
    with_mock OAuth2.Client, [:passthrough],
      get_token: &get_token/2,
      post: fn client, url, body, headers ->
        send(self(), {:users_get, url, body, headers})
        get_user(client, fixtures.user_info)
      end do
      fun.()
    end
  end

  defp get_token(_client, code: "timeout"), do: {:error, %OAuth2.Error{reason: :timeout}}

  defp get_token(_client, code: "bad_code") do
    body = %{"error" => "invalid_grant", "error_description" => "Code is invalid or expired."}
    {:error, %OAuth2.Response{status_code: 401, body: body}}
  end

  defp get_token(client, code: "token_empty"), do: token(client, %{"user_id" => 210_700_286})
  defp get_token(client, code: "token_html"), do: token(client, "<html>Bad Gateway</html>")

  defp get_token(client, code: "token_200_error") do
    token(client, %{
      "error" => "invalid_grant",
      "error_description" => "Code is invalid or expired."
    })
  end

  defp get_token(_client, code: "token_error_map") do
    {:error, %OAuth2.Response{status_code: 400, body: %{"error" => %{"code" => 1}}}}
  end

  defp get_token(_client, code: "token_description_map") do
    body = %{"error" => "invalid_grant", "error_description" => %{"text" => "x"}}
    {:error, %OAuth2.Response{status_code: 400, body: body}}
  end

  defp get_token(_client, code: "token_tuple_reason") do
    {:error, %OAuth2.Error{reason: {:failed_connect, [{:to_address, {~c"oauth.vk.com", 443}}]}}}
  end

  defp get_token(client, code: "permanent") do
    token(client, %{"access_token" => "vk_token", "expires_in" => 0, "user_id" => 210_700_286})
  end

  defp get_token(client, code: "expiring") do
    token(client, %{
      "access_token" => "vk_token",
      "expires_in" => 86_400,
      "scope" => "email,friends",
      "user_id" => 210_700_286
    })
  end

  defp get_token(client, code: "no_email") do
    token = OAuth2.AccessToken.new(%{"access_token" => "vk_token", "user_id" => 210_700_286})
    {:ok, %{client | token: token}}
  end

  defp get_token(client, code: code) do
    token =
      OAuth2.AccessToken.new(%{
        "access_token" => access_token(code),
        "email" => @test_email,
        "user_id" => 210_700_286
      })

    {:ok, %{client | token: token}}
  end

  defp get_user(%{token: %{access_token: "revoked"}}, _user_info) do
    body = %{"error" => %{"error_code" => 5, "error_msg" => "User authorization failed"}}
    {:ok, %OAuth2.Response{status_code: 200, body: body}}
  end

  defp get_user(%{token: %{access_token: "users_timeout"}}, _user_info) do
    {:error, %OAuth2.Error{reason: :timeout}}
  end

  defp get_user(%{token: %{access_token: "users_401"}}, _user_info) do
    {:error, %OAuth2.Response{status_code: 401, body: %{"error" => "invalid_token"}}}
  end

  defp get_user(%{token: %{access_token: "users_502"}}, _user_info) do
    {:error, %OAuth2.Response{status_code: 502, body: "<html>Bad Gateway</html>"}}
  end

  defp get_user(%{token: %{access_token: "users_empty"}}, _user_info),
    do: users_get(%{"response" => []})

  defp get_user(%{token: %{access_token: "users_html"}}, _user_info),
    do: users_get("<html></html>")

  defp get_user(%{token: %{access_token: "users_non_map"}}, _user_info),
    do: users_get(%{"response" => ["x"]})

  defp get_user(%{token: %{access_token: "users_error_no_msg"}}, _user_info) do
    users_get(%{"error" => %{"error_code" => 5}})
  end

  defp get_user(%{token: %{access_token: "no_last_name"}}, user_info) do
    get_user(nil, Map.delete(user_info, "last_name"))
  end

  defp get_user(%{token: %{access_token: "no_names"}}, user_info) do
    get_user(nil, Map.drop(user_info, ["first_name", "last_name"]))
  end

  defp get_user(%{token: %{access_token: "no_id"}}, user_info) do
    get_user(nil, Map.delete(user_info, "id"))
  end

  defp get_user(%{token: %{access_token: "legacy_uid"}}, user_info) do
    {id, user_info} = Map.pop(user_info, "id")
    get_user(nil, Map.put(user_info, "uid", id))
  end

  defp get_user(_client, user_info), do: users_get(%{"response" => [user_info]})

  defp users_get(body), do: {:ok, %OAuth2.Response{status_code: 200, body: body}}

  defp token(client, response), do: {:ok, %{client | token: OAuth2.AccessToken.new(response)}}

  # The users.get stub picks its response by the access token, which is the code.
  defp access_token("api_error"), do: "revoked"
  defp access_token("code_abc"), do: "vk_token"
  defp access_token(code), do: code

  defp callback_errors(fixtures, code) do
    request_conn = request("/auth/vk")

    with_vk(fixtures, fn ->
      conn = callback(request_conn, %{code: code, state: redirect_state(request_conn)})

      refute conn.assigns[:ueberauth_auth]
      conn.assigns.ueberauth_failure.errors
    end)
  end

  # Ueberauth signs the state cookie, which requires a secret_key_base.
  defp request(path, opts \\ []) do
    :get
    |> conn(path)
    |> Map.put(:secret_key_base, @secret_key_base)
    |> call_ueberauth(opts)
  end

  defp callback(request_conn, params, opts \\ []) do
    :get
    |> conn("/auth/vk/callback?#{Plug.Conn.Query.encode(params)}")
    |> Map.put(:secret_key_base, @secret_key_base)
    |> recycle_cookies(request_conn)
    |> call_ueberauth(opts)
  end

  # Runs Ueberauth with `opts` as the VK provider options.
  defp call_ueberauth(conn, opts) do
    conn = fetch_query_params(conn)
    routes = set_options(Ueberauth.routes(base_path: "/auth"), conn, opts)
    Ueberauth.call(conn, routes)
  end

  defp set_options(routes, conn, opts) do
    case Enum.find_index(routes, &(elem(&1, 0) == {conn.request_path, conn.method})) do
      nil ->
        routes

      idx ->
        update_in(
          routes,
          [Access.at(idx), Access.elem(1), Access.elem(2)],
          &%{&1 | options: opts}
        )
    end
  end

  defp redirect_state(conn), do: redirect_query(conn)["state"]

  defp redirect_query(conn) do
    [location] = get_resp_header(conn, "location")
    %URI{query: query} = URI.parse(location)
    URI.decode_query(query)
  end

  defp state_param(conn) do
    [] |> with_state_param(conn) |> Keyword.fetch!(:state)
  end
end
