defmodule Ueberauth.Strategy.FacebookTest do
  # Mock replaces modules globally, so these tests cannot run concurrently.
  use ExUnit.Case, async: false
  import Plug.Test

  import Mock
  import Plug.Conn
  import Ueberauth.Strategy.Helpers

  alias Ueberauth.Strategy.Facebook

  @secret_key_base String.duplicate("test-secret", 8)

  setup_with_mocks([
    {OAuth2.Client, [:passthrough],
     [
       get_token!: &oauth2_get_token!/2,
       get: &oauth2_get/2
     ]}
  ]) do
    # Create a connection with Ueberauth's CSRF cookies so they can be recycled during tests
    routes = Ueberauth.init([])
    csrf_conn = test_conn(:get, "/auth/facebook", %{}) |> Ueberauth.call(routes)
    csrf_state = with_state_param([], csrf_conn) |> Keyword.get(:state)

    {:ok, csrf_conn: csrf_conn, csrf_state: csrf_state}
  end

  # Ueberauth signs the state cookie, which requires a secret_key_base.
  defp test_conn(method, path, params) do
    method
    |> conn(path, params)
    |> Map.put(:secret_key_base, @secret_key_base)
  end

  defp set_options(routes, conn, opt) do
    case Enum.find_index(routes, &(elem(&1, 0) == {conn.request_path, conn.method})) do
      nil ->
        routes

      idx ->
        update_in(routes, [Access.at(idx), Access.elem(1), Access.elem(2)], &%{&1 | options: opt})
    end
  end

  defp set_csrf_cookies(conn, csrf_conn) do
    conn
    |> init_test_session(%{})
    |> recycle_cookies(csrf_conn)
    |> fetch_cookies()
  end

  defp callback_conn(code, %{csrf_state: state, csrf_conn: csrf_conn}) do
    :get
    |> test_conn("/auth/facebook/callback", %{code: code, state: state})
    |> set_csrf_cookies(csrf_conn)
  end

  defp redirect_query(resp) do
    assert resp.status == 302
    assert [location] = get_resp_header(resp, "location")
    location |> URI.parse() |> Map.fetch!(:query) |> Plug.Conn.Query.decode()
  end

  defp token(client, opts), do: %{client | token: OAuth2.AccessToken.new(opts)}
  defp response(body, code \\ 200), do: {:ok, %OAuth2.Response{status_code: code, body: body}}

  defp oauth2_get_token!(client, code: "success_code"),
    do:
      token(client, %{
        "access_token" => "success_token",
        "expires_in" => 3600,
        "scope" => "email,public_profile"
      })

  defp oauth2_get_token!(client, code: "no_expiry_code"), do: token(client, "no_expiry_token")
  defp oauth2_get_token!(client, code: "uid_code"), do: token(client, "uid_token")

  defp oauth2_get_token!(client, code: "fetch_error_code"), do: token(client, "fetch_error_token")

  defp oauth2_get_token!(client, code: "expired_code"), do: token(client, "expired_token")
  defp oauth2_get_token!(client, code: "forbidden_code"), do: token(client, "forbidden_token")

  defp oauth2_get_token!(client, code: "token_error_code"),
    do:
      token(client, %{"error" => "invalid_grant", "error_description" => "The code has expired"})

  defp oauth2_get_token!(_client, code: "raise_code"),
    do: raise(%OAuth2.Error{reason: :econnrefused})

  defp oauth2_get(%{token: %{access_token: "success_token"}}, path) do
    send(self(), {:user_request, path})

    response(%{
      "id" => "1234_fred",
      "name" => "Fred Jones",
      "first_name" => "Fred",
      "last_name" => "Jones",
      "email" => "fred_jones@example.com",
      "bio" => "Mystery solver",
      "link" => "https://facebook.com/fred",
      "website" => "https://fred.example.com",
      "picture" => %{"data" => %{"url" => "https://cdn.example/fred.jpg"}}
    })
  end

  defp oauth2_get(%{token: %{access_token: "no_expiry_token"}}, _path),
    do: response(%{"id" => "5678", "name" => "Daphne Blake"})

  defp oauth2_get(%{token: %{access_token: "uid_token"}}, _path),
    do: response(%{"id" => "wrong", "custom_id" => "1234_daphne", "name" => "Daphne Blake"})

  defp oauth2_get(%{token: %{access_token: "fetch_error_token"}}, _path),
    do: {:error, %OAuth2.Error{reason: :timeout}}

  # OAuth2 returns 4xx and 5xx responses as {:error, %OAuth2.Response{}}.
  defp oauth2_get(%{token: %{access_token: "expired_token"}}, _path),
    do: error_response(401, %{"error" => %{"message" => "Session has expired"}})

  defp oauth2_get(%{token: %{access_token: "forbidden_token"}}, _path),
    do: error_response(403, %{"error" => %{"message" => "secret detail"}})

  defp error_response(code, body),
    do:
      {:error,
       %OAuth2.Response{status_code: code, body: body, headers: [{"x-fb-trace-id", "secret"}]}}

  defp user_query(path) do
    assert "/me?" <> query = path
    Plug.Conn.Query.decode(query)
  end

  defp proof(secret, token),
    do: :crypto.mac(:hmac, :sha256, secret, token) |> Base.encode16(case: :lower)

  describe "handle_request!" do
    test "redirects to Facebook with the default scope and callback url" do
      resp = Ueberauth.call(test_conn(:get, "/auth/facebook", %{}), Ueberauth.init([]))

      assert [location] = get_resp_header(resp, "location")
      uri = URI.parse(location)
      assert uri.host == "www.facebook.com"
      assert uri.path == "/dialog/oauth"

      query = redirect_query(resp)

      assert %{
               "client_id" => "client_id",
               "redirect_uri" => "http://www.example.com/auth/facebook/callback",
               "response_type" => "code",
               "scope" => "email,public_profile"
             } = query

      refute Map.has_key?(query, "display")
      refute Map.has_key?(query, "auth_type")
    end

    test "includes a state param in the redirect" do
      resp = Ueberauth.call(test_conn(:get, "/auth/facebook", %{}), Ueberauth.init([]))

      assert %{"state" => state} = redirect_query(resp)
      assert state != ""
    end

    test "passes allowed request params through to the redirect" do
      conn =
        test_conn(:get, "/auth/facebook", %{
          display: "popup",
          auth_type: "rerequest",
          locale: "es"
        })

      assert %{
               "display" => "popup",
               "auth_type" => "rerequest",
               "locale" => "es"
             } =
               conn |> Ueberauth.call(Ueberauth.init([])) |> redirect_query()
    end

    test "drops request params that are not allowed" do
      conn =
        test_conn(:get, "/auth/facebook", %{scope: "email", evil: "1", client_id: "attacker"})

      query = conn |> Ueberauth.call(Ueberauth.init([])) |> redirect_query()

      refute Map.has_key?(query, "evil")
      assert query["client_id"] == "client_id"
    end

    test "uses default_scope, display and auth_type from the strategy options" do
      conn = test_conn(:get, "/auth/facebook", %{})

      routes =
        set_options(Ueberauth.routes(), conn,
          default_scope: "email",
          display: "touch",
          auth_type: "reauthenticate"
        )

      assert %{"scope" => "email", "display" => "touch", "auth_type" => "reauthenticate"} =
               conn |> Ueberauth.call(routes) |> redirect_query()
    end

    test "request params take precedence over strategy options" do
      conn = test_conn(:get, "/auth/facebook", %{display: "page"})
      routes = set_options(Ueberauth.routes(), conn, display: "touch")

      assert %{"display" => "page"} = conn |> Ueberauth.call(routes) |> redirect_query()
    end

    test "ignores the scope request param by default" do
      conn = test_conn(:get, "/auth/facebook", %{scope: "user_friends"})

      assert %{"scope" => "email,public_profile"} =
               conn |> Ueberauth.call(Ueberauth.init([])) |> redirect_query()
    end

    test "uses an allowed scope request param" do
      conn = test_conn(:get, "/auth/facebook", %{scope: "email,user_friends"})
      options = [allowed_scopes: ["email", "public_profile", "user_friends"]]
      routes = set_options(Ueberauth.routes(), conn, options)

      assert %{"scope" => "email,user_friends"} =
               conn |> Ueberauth.call(routes) |> redirect_query()
    end

    test "uses default_scope when the scope request param is not allowed" do
      conn = test_conn(:get, "/auth/facebook", %{scope: "email,user_photos"})
      options = [allowed_scopes: ["email", "public_profile", "user_friends"]]
      routes = set_options(Ueberauth.routes(), conn, options)

      assert %{"scope" => "email,public_profile"} =
               conn |> Ueberauth.call(routes) |> redirect_query()
    end

    test "ignores the scope request param when allowed_request_params lists :scope" do
      conn = test_conn(:get, "/auth/facebook", %{scope: "user_friends"})
      routes = set_options(Ueberauth.routes(), conn, allowed_request_params: [:scope])

      assert %{"scope" => "email,public_profile"} =
               conn |> Ueberauth.call(routes) |> redirect_query()
    end

    test "sends no scope param without a default_scope, even when :scope is allowed" do
      conn = test_conn(:get, "/auth/facebook", %{scope: "user_friends"})
      options = [allowed_request_params: [:scope], default_scope: nil]
      routes = set_options(Ueberauth.routes(), conn, options)

      refute Map.has_key?(conn |> Ueberauth.call(routes) |> redirect_query(), "scope")
    end

    test "sends default_scope when allowed_request_params does not list :scope" do
      conn = test_conn(:get, "/auth/facebook", %{})
      routes = set_options(Ueberauth.routes(), conn, allowed_request_params: [:display])

      assert %{"scope" => "email,public_profile"} =
               conn |> Ueberauth.call(routes) |> redirect_query()
    end

    test "uses client_id and client_secret from the strategy options" do
      conn = test_conn(:get, "/auth/facebook", %{})

      routes =
        set_options(Ueberauth.routes(), conn, client_id: "opt_id", client_secret: "opt_secret")

      assert %{"client_id" => "opt_id"} = conn |> Ueberauth.call(routes) |> redirect_query()
    end

    test "ignores options that only provide one of client_id and client_secret" do
      conn = test_conn(:get, "/auth/facebook", %{})
      routes = set_options(Ueberauth.routes(), conn, client_id: "opt_id")

      assert %{"client_id" => "client_id"} = conn |> Ueberauth.call(routes) |> redirect_query()
    end
  end

  describe "handle_callback!" do
    test "populates the auth struct on success", ctx do
      assert %Plug.Conn{assigns: %{ueberauth_auth: auth}} =
               Ueberauth.call(callback_conn("success_code", ctx), Ueberauth.init([]))

      assert auth.provider == :facebook
      assert auth.strategy == Ueberauth.Strategy.Facebook
      assert auth.uid == "1234_fred"

      assert auth.info.name == "Fred Jones"
      assert auth.info.first_name == "Fred"
      assert auth.info.last_name == "Jones"
      assert auth.info.email == "fred_jones@example.com"
      assert auth.info.description == "Mystery solver"
      assert auth.info.image == "https://cdn.example/fred.jpg"

      assert auth.info.urls == %{
               facebook: "https://facebook.com/fred",
               website: "https://fred.example.com"
             }

      assert auth.credentials.token == "success_token"
      assert auth.credentials.expires == true
      assert is_integer(auth.credentials.expires_at)
      assert auth.credentials.scopes == ["email", "public_profile"]

      assert auth.extra.raw_info.token.access_token == "success_token"
      assert auth.extra.raw_info.user["id"] == "1234_fred"
    end

    test "handles a token without expiry or scopes", ctx do
      assert %Plug.Conn{assigns: %{ueberauth_auth: auth}} =
               Ueberauth.call(callback_conn("no_expiry_code", ctx), Ueberauth.init([]))

      assert auth.uid == "5678"
      assert auth.credentials.token == "no_expiry_token"
      assert auth.credentials.expires == false
      assert auth.credentials.expires_at == nil
    end

    test "uses the uid_field option to pick the uid", ctx do
      conn = callback_conn("uid_code", ctx)
      routes = set_options(Ueberauth.routes(), conn, uid_field: :custom_id)

      assert %Plug.Conn{assigns: %{ueberauth_auth: auth}} = Ueberauth.call(conn, routes)
      assert auth.uid == "1234_daphne"
      assert auth.info.name == "Daphne Blake"
    end

    test "requests the default profile fields with an appsecret_proof", ctx do
      Ueberauth.call(callback_conn("success_code", ctx), Ueberauth.init([]))

      assert_received {:user_request, path}
      query = user_query(path)

      assert query["fields"] ==
               "id,email,gender,link,locale,name,timezone,updated_time,verified,picture.type(large)"

      refute Map.has_key?(query, "locale")
      assert query["appsecret_proof"] == proof("client_secret", "success_token")
    end

    test "appsecret_proof uses the client_secret from the strategy options", ctx do
      conn = callback_conn("success_code", ctx)

      routes =
        set_options(Ueberauth.routes(), conn, client_id: "opt_id", client_secret: "opt_secret")

      Ueberauth.call(conn, routes)

      assert_received {:user_request, path}
      assert user_query(path)["appsecret_proof"] == proof("opt_secret", "success_token")
    end

    test "uses the profile_fields and locale options when fetching the user", ctx do
      conn = callback_conn("success_code", ctx)
      routes = set_options(Ueberauth.routes(), conn, profile_fields: "id,name", locale: "fr_FR")

      Ueberauth.call(conn, routes)

      assert_received {:user_request, path}
      query = user_query(path)
      assert query["fields"] == "id,name"
      assert query["locale"] == "fr_FR"
    end

    test "exchanges the code from the callback for a token", ctx do
      Ueberauth.call(callback_conn("success_code", ctx), Ueberauth.init([]))

      assert_called(OAuth2.Client.get_token!(:_, code: "success_code"))
    end
  end

  describe "error handling" do
    test "fails when there is no code in the callback", %{
      csrf_state: csrf_state,
      csrf_conn: csrf_conn
    } do
      conn =
        :get
        |> test_conn("/auth/facebook/callback", %{state: csrf_state})
        |> set_csrf_cookies(csrf_conn)

      assert %Plug.Conn{assigns: %{ueberauth_failure: failure}} =
               Ueberauth.call(conn, Ueberauth.init([]))

      assert %Ueberauth.Failure{
               provider: :facebook,
               errors: [
                 %Ueberauth.Failure.Error{
                   message_key: "missing_code",
                   message: "No code received"
                 }
               ]
             } = failure
    end

    test "fails when the token response contains an error", ctx do
      assert %Plug.Conn{assigns: %{ueberauth_failure: failure}} =
               Ueberauth.call(callback_conn("token_error_code", ctx), Ueberauth.init([]))

      assert %Ueberauth.Failure{
               errors: [
                 %Ueberauth.Failure.Error{
                   message_key: "invalid_grant",
                   message: "The code has expired"
                 }
               ]
             } = failure
    end

    test "reports the get_token_error message as text rather than an exception struct", ctx do
      assert %Plug.Conn{assigns: %{ueberauth_failure: failure}} =
               Ueberauth.call(callback_conn("raise_code", ctx), Ueberauth.init([]))

      assert %Ueberauth.Failure{
               errors: [
                 %Ueberauth.Failure.Error{
                   message_key: "get_token_error",
                   message: "Connection refused"
                 }
               ]
             } = failure
    end

    test "fails with get_token_error when requesting the token raises", ctx do
      assert %Plug.Conn{assigns: %{ueberauth_failure: failure}} =
               Ueberauth.call(callback_conn("raise_code", ctx), Ueberauth.init([]))

      assert %Ueberauth.Failure{
               errors: [%Ueberauth.Failure.Error{message_key: "get_token_error"}]
             } = failure
    end

    test "fails when the user request errors", ctx do
      assert %Plug.Conn{assigns: %{ueberauth_failure: failure}} =
               Ueberauth.call(callback_conn("fetch_error_code", ctx), Ueberauth.init([]))

      assert %Ueberauth.Failure{
               errors: [%Ueberauth.Failure.Error{message_key: "OAuth2"}]
             } =
               failure
    end

    test "reports a 401 from the user request as unauthorized", ctx do
      assert %Plug.Conn{assigns: %{ueberauth_failure: failure}} =
               Ueberauth.call(callback_conn("expired_code", ctx), Ueberauth.init([]))

      assert %Ueberauth.Failure{
               errors: [%Ueberauth.Failure.Error{message_key: "token", message: "unauthorized"}]
             } = failure
    end

    test "reports another error status from the user request without the body", ctx do
      assert %Plug.Conn{assigns: %{ueberauth_failure: failure}} =
               Ueberauth.call(callback_conn("forbidden_code", ctx), Ueberauth.init([]))

      assert %Ueberauth.Failure{
               errors: [
                 %Ueberauth.Failure.Error{
                   message_key: "OAuth2",
                   message: "Facebook responded with status 403"
                 }
               ]
             } = failure
    end
  end

  describe "csrf state handling" do
    test "fails with csrf_attack when the state param does not match the cookie", %{
      csrf_conn: csrf_conn
    } do
      conn =
        :get
        |> test_conn("/auth/facebook/callback", %{code: "success_code", state: "forged"})
        |> set_csrf_cookies(csrf_conn)

      assert %Plug.Conn{assigns: %{ueberauth_failure: failure}} =
               Ueberauth.call(conn, Ueberauth.init([]))

      assert %Ueberauth.Failure{errors: [%Ueberauth.Failure.Error{message_key: "csrf_attack"}]} =
               failure
    end

    test "fails with csrf_attack when the state param is missing", %{csrf_conn: csrf_conn} do
      conn =
        :get
        |> test_conn("/auth/facebook/callback", %{code: "success_code"})
        |> set_csrf_cookies(csrf_conn)

      assert %Plug.Conn{assigns: %{ueberauth_failure: failure}} =
               Ueberauth.call(conn, Ueberauth.init([]))

      assert %Ueberauth.Failure{errors: [%Ueberauth.Failure.Error{message_key: "csrf_attack"}]} =
               failure
    end

    test "does not exchange the code when the csrf check fails", %{csrf_conn: csrf_conn} do
      conn =
        :get
        |> test_conn("/auth/facebook/callback", %{code: "success_code", state: "forged"})
        |> set_csrf_cookies(csrf_conn)

      Ueberauth.call(conn, Ueberauth.init([]))

      refute called(OAuth2.Client.get_token!(:_, :_))
    end
  end

  describe "info/1" do
    test "falls back to the public picture URL when the profile has no picture" do
      info =
        :get
        |> test_conn("/", %{})
        |> put_private(:facebook_user, %{"id" => "123"})
        |> Facebook.info()

      assert info.image == "https://graph.facebook.com/123/picture?type=large"
    end
  end

  describe "handle_cleanup!/1" do
    test "clears the private user and token" do
      conn =
        :get
        |> test_conn("/", %{})
        |> put_private(:facebook_user, %{"id" => "1"})
        |> put_private(:facebook_token, %OAuth2.AccessToken{})
        |> Facebook.handle_cleanup!()

      assert conn.private.facebook_user == nil
      assert conn.private.facebook_token == nil
    end
  end
end
