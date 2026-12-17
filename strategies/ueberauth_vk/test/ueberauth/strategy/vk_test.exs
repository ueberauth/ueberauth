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

  @router SpecRouter.init([])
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

  test "callback phase with the state VK echoes back from the redirect", fixtures do
    request_conn = request("/auth/vk")

    with_vk(fixtures, fn ->
      conn = callback(request_conn, %{code: "code_abc", state: redirect_state(request_conn)})

      assert conn.resp_body == "vk callback"

      auth = conn.assigns.ueberauth_auth

      assert auth.provider == :vk
      assert auth.strategy == Ueberauth.Strategy.VK
      assert auth.uid == 210_700_286
      assert auth.credentials.token == "vk_token"
      assert auth.info.email == @test_email
    end)
  end

  test "uid_field :email uses the email VK returns with the token", fixtures do
    request_conn = request("/auth/vk_email")

    with_vk(fixtures, fn ->
      conn =
        callback(
          request_conn,
          %{code: "code_abc", state: redirect_state(request_conn)},
          "vk_email"
        )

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
             location: 5331,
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
      get: fn client, _url -> get_user(client, fixtures.user_info) end do
      fun.()
    end
  end

  defp get_token(_client, code: "timeout"), do: {:error, %OAuth2.Error{reason: :timeout}}

  defp get_token(_client, code: "bad_code") do
    body = %{"error" => "invalid_grant", "error_description" => "Code is invalid or expired."}
    {:error, %OAuth2.Response{status_code: 401, body: body}}
  end

  defp get_token(client, code: code) do
    token =
      OAuth2.AccessToken.new(%{
        "access_token" => if(code == "api_error", do: "revoked", else: "vk_token"),
        "email" => @test_email,
        "user_id" => 210_700_286
      })

    {:ok, %{client | token: token}}
  end

  defp get_user(%{token: %{access_token: "revoked"}}, _user_info) do
    body = %{"error" => %{"error_code" => 5, "error_msg" => "User authorization failed"}}
    {:ok, %OAuth2.Response{status_code: 200, body: body}}
  end

  defp get_user(_client, user_info) do
    {:ok, %OAuth2.Response{status_code: 200, body: %{"response" => [user_info]}}}
  end

  # Ueberauth signs the state cookie, which requires a secret_key_base.
  defp request(path) do
    :get
    |> conn(path)
    |> Map.put(:secret_key_base, @secret_key_base)
    |> SpecRouter.call(@router)
  end

  defp callback(request_conn, params, provider \\ "vk") do
    :get
    |> conn("/auth/#{provider}/callback?#{URI.encode_query(params)}")
    |> Map.put(:secret_key_base, @secret_key_base)
    |> recycle_cookies(request_conn)
    |> SpecRouter.call(@router)
  end

  defp redirect_state(conn) do
    [location] = get_resp_header(conn, "location")
    %URI{query: query} = URI.parse(location)
    URI.decode_query(query)["state"]
  end

  defp state_param(conn) do
    [] |> with_state_param(conn) |> Keyword.fetch!(:state)
  end
end
