defmodule Ueberauth.Strategy.GoogleTest do
  use ExUnit.Case, async: true
  import Plug.Test

  import Mock
  import Plug.Conn
  import Ueberauth.Strategy.Helpers

  @secret_key_base String.duplicate("test-secret", 8)

  setup_with_mocks([
    {OAuth2.Client, [:passthrough],
     [
       get_token: &oauth2_get_token/2,
       get: &oauth2_get/4
     ]}
  ]) do
    # Create a connection with Ueberauth's CSRF cookies so they can be recycled during tests
    routes = Ueberauth.init([])
    csrf_conn = test_conn(:get, "/auth/google", %{}) |> Ueberauth.call(routes)
    csrf_state = with_state_param([], csrf_conn) |> Keyword.get(:state)

    {:ok, csrf_conn: csrf_conn, csrf_state: csrf_state}
  end

  # Ueberauth signs the state cookie, which requires a secret_key_base.
  defp test_conn(method, path, params) do
    method
    |> conn(path, params)
    |> Map.put(:secret_key_base, @secret_key_base)
  end

  def set_options(routes, conn, opt) do
    case Enum.find_index(routes, &(elem(&1, 0) == {conn.request_path, conn.method})) do
      nil ->
        routes

      idx ->
        update_in(routes, [Access.at(idx), Access.elem(1), Access.elem(2)], &%{&1 | options: opt})
    end
  end

  defp token(client, opts), do: {:ok, %{client | token: OAuth2.AccessToken.new(opts)}}
  defp response(body, code \\ 200), do: {:ok, %OAuth2.Response{status_code: code, body: body}}

  def oauth2_get_token(client, code: "success_code"), do: token(client, "success_token")
  def oauth2_get_token(client, code: "uid_code"), do: token(client, "uid_token")
  def oauth2_get_token(client, code: "userinfo_code"), do: token(client, "userinfo_token")
  def oauth2_get_token(client, code: "hd_code"), do: token(client, "hd_token")
  def oauth2_get_token(client, code: "no_hd_code"), do: token(client, "no_hd_token")
  def oauth2_get_token(client, code: "email_" <> verified), do: token(client, "email_" <> verified)
  def oauth2_get_token(_client, code: "oauth2_error"), do: {:error, %OAuth2.Error{reason: :timeout}}

  def oauth2_get_token(_client, code: "error_response"),
    do: {:error, %OAuth2.Response{body: %{"error" => "some error", "error_description" => "something went wrong"}}}

  def oauth2_get_token(_client, code: "transport_error"),
    do: {:error, %OAuth2.Error{reason: {:tls_alert, ~c"handshake failure"}}}

  def oauth2_get_token(_client, code: "non_map_error_body"),
    do: {:error, %OAuth2.Response{status_code: 502, body: "Bad Gateway"}}

  def oauth2_get_token(client, code: "no_access_token"),
    do: {:ok, %{client | token: OAuth2.AccessToken.new(%{"token_type" => "Bearer"})}}

  def oauth2_get_token(client, code: "userinfo_" <> _ = code), do: token(client, code)

  def oauth2_get_token(_client, code: "error_response_no_description"),
    do: {:error, %OAuth2.Response{body: %{"error" => "internal_failure"}}}

  def oauth2_get(%{token: %{access_token: "success_token"}}, _url, _, _),
    do:
      response(%{
        "sub" => "1234_fred",
        "name" => "Fred Jones",
        "email" => "fred_jones@example.com",
        "email_verified" => true
      })

  def oauth2_get(%{token: %{access_token: "uid_token"}}, _url, _, _),
    do: response(%{"uid_field" => "1234_daphne", "name" => "Daphne Blake"})

  def oauth2_get(%{token: %{access_token: "userinfo_token"}}, "https://www.googleapis.com/oauth2/v3/userinfo", _, _),
    do: response(%{"sub" => "1234_velma", "name" => "Velma Dinkley"})

  def oauth2_get(%{token: %{access_token: "userinfo_token"}}, "example.com/shaggy", _, _),
    do: response(%{"sub" => "1234_shaggy", "name" => "Norville Rogers"})

  def oauth2_get(%{token: %{access_token: "userinfo_token"}}, "example.com/scooby", _, _),
    do: response(%{"sub" => "1234_scooby", "name" => "Scooby Doo"})

  def oauth2_get(%{token: %{access_token: "hd_token"}}, _url, _, _),
    do: response(%{"sub" => "1234_fred", "name" => "Fred Jones", "hd" => "example.com"})

  def oauth2_get(%{token: %{access_token: "no_hd_token"}}, _url, _, _),
    do: response(%{"sub" => "1234_fred", "name" => "Fred Jones"})

  def oauth2_get(%{token: %{access_token: "userinfo_401"}}, _url, _, _),
    do: response(%{"error" => %{"code" => 401, "message" => "Invalid Credentials"}}, 401)

  def oauth2_get(%{token: %{access_token: "userinfo_non_map"}}, _url, _, _), do: response("<html></html>")

  def oauth2_get(%{token: %{access_token: "email_" <> verified}}, _url, _, _) do
    user = %{"sub" => "1234_fred", "email" => "fred_jones@example.com"}

    case verified do
      "missing" -> response(user)
      "absent" -> response(%{"sub" => "1234_fred", "email_verified" => true})
      "string_true" -> response(Map.put(user, "email_verified", "true"))
      "false" -> response(Map.put(user, "email_verified", false))
    end
  end

  defp redirect_query(conn) do
    [location] = get_resp_header(conn, "location")
    location |> URI.parse() |> Map.fetch!(:query) |> URI.decode_query()
  end

  defp set_csrf_cookies(conn, csrf_conn) do
    conn
    |> init_test_session(%{})
    |> recycle_cookies(csrf_conn)
    |> fetch_cookies()
  end

  test "handle_request! redirects to appropriate auth uri" do
    conn = test_conn(:get, "/auth/google", %{hl: "es"})
    # Make sure the hd and scope params are included for good measure
    routes = Ueberauth.routes() |> set_options(conn, hd: "example.com", default_scope: "email openid")

    resp = Ueberauth.call(conn, routes)

    assert resp.status == 302
    assert [location] = get_resp_header(resp, "location")

    redirect_uri = URI.parse(location)
    assert redirect_uri.host == "accounts.google.com"
    assert redirect_uri.path == "/o/oauth2/v2/auth"

    assert %{
             "client_id" => "client_id",
             "redirect_uri" => "http://www.example.com/auth/google/callback",
             "response_type" => "code",
             "scope" => "email openid",
             "hd" => "example.com",
             "hl" => "es"
           } = Plug.Conn.Query.decode(redirect_uri.query)
  end

  describe "scope request param" do
    test "is ignored by default" do
      conn = test_conn(:get, "/auth/google", %{scope: "email https://mail.google.com/"})

      assert %{"scope" => "email"} =
               conn |> Ueberauth.call(Ueberauth.init([])) |> redirect_query()
    end

    test "is used when allowed" do
      conn = test_conn(:get, "/auth/google", %{scope: "email profile"})
      routes = set_options(Ueberauth.routes(), conn, allowed_scopes: ["email", "profile"])

      assert %{"scope" => "email profile"} = conn |> Ueberauth.call(routes) |> redirect_query()
    end

    test "falls back to the default scope when a scope is not allowed" do
      conn = test_conn(:get, "/auth/google", %{scope: "email https://mail.google.com/"})
      routes = set_options(Ueberauth.routes(), conn, allowed_scopes: ["email", "profile"])

      assert %{"scope" => "email"} = conn |> Ueberauth.call(routes) |> redirect_query()
    end
  end

  test "handle_callback! assigns required fields on successful auth", %{csrf_state: csrf_state, csrf_conn: csrf_conn} do
    conn =
      test_conn(:get, "/auth/google/callback", %{code: "success_code", state: csrf_state})
      |> set_csrf_cookies(csrf_conn)

    routes = Ueberauth.init([])
    assert %Plug.Conn{assigns: %{ueberauth_auth: auth}} = Ueberauth.call(conn, routes)
    assert auth.credentials.token == "success_token"
    assert auth.info.name == "Fred Jones"
    assert auth.info.email == "fred_jones@example.com"
    assert auth.uid == "1234_fred"
  end

  test "uid_field is picked according to the specified option", %{csrf_state: csrf_state, csrf_conn: csrf_conn} do
    conn =
      test_conn(:get, "/auth/google/callback", %{code: "uid_code", state: csrf_state}) |> set_csrf_cookies(csrf_conn)

    routes = Ueberauth.routes() |> set_options(conn, uid_field: "uid_field")
    assert %Plug.Conn{assigns: %{ueberauth_auth: auth}} = Ueberauth.call(conn, routes)
    assert auth.info.name == "Daphne Blake"
    assert auth.uid == "1234_daphne"
  end

  test "userinfo is fetched according to userinfo_endpoint", %{csrf_state: csrf_state, csrf_conn: csrf_conn} do
    conn =
      test_conn(:get, "/auth/google/callback", %{code: "userinfo_code", state: csrf_state})
      |> set_csrf_cookies(csrf_conn)

    routes = Ueberauth.routes() |> set_options(conn, userinfo_endpoint: "example.com/shaggy")
    assert %Plug.Conn{assigns: %{ueberauth_auth: auth}} = Ueberauth.call(conn, routes)
    assert auth.info.name == "Norville Rogers"
  end

  test "userinfo can be set via runtime config with default", %{csrf_state: csrf_state, csrf_conn: csrf_conn} do
    conn =
      test_conn(:get, "/auth/google/callback", %{code: "userinfo_code", state: csrf_state})
      |> set_csrf_cookies(csrf_conn)

    routes = Ueberauth.routes() |> set_options(conn, userinfo_endpoint: {:system, "NOT_SET", "example.com/shaggy"})
    assert %Plug.Conn{assigns: %{ueberauth_auth: auth}} = Ueberauth.call(conn, routes)
    assert auth.info.name == "Norville Rogers"
  end

  test "userinfo uses default library value if runtime env not found", %{csrf_state: csrf_state, csrf_conn: csrf_conn} do
    conn =
      test_conn(:get, "/auth/google/callback", %{code: "userinfo_code", state: csrf_state})
      |> set_csrf_cookies(csrf_conn)

    routes = Ueberauth.routes() |> set_options(conn, userinfo_endpoint: {:system, "NOT_SET"})
    assert %Plug.Conn{assigns: %{ueberauth_auth: auth}} = Ueberauth.call(conn, routes)
    assert auth.info.name == "Velma Dinkley"
  end

  test "userinfo can be set via runtime config", %{csrf_state: csrf_state, csrf_conn: csrf_conn} do
    conn =
      test_conn(:get, "/auth/google/callback", %{code: "userinfo_code", state: csrf_state})
      |> set_csrf_cookies(csrf_conn)

    routes = Ueberauth.routes() |> set_options(conn, userinfo_endpoint: {:system, "UEBERAUTH_SCOOBY_DOO"})
    System.put_env("UEBERAUTH_SCOOBY_DOO", "example.com/scooby")
    assert %Plug.Conn{assigns: %{ueberauth_auth: auth}} = Ueberauth.call(conn, routes)
    assert auth.info.name == "Scooby Doo"
    System.delete_env("UEBERAUTH_SCOOBY_DOO")
  end

  test "state param is present in the redirect uri" do
    conn = test_conn(:get, "/auth/google", %{})

    routes = Ueberauth.init()
    resp = Ueberauth.call(conn, routes)

    assert [location] = get_resp_header(resp, "location")

    redirect_uri = URI.parse(location)

    assert redirect_uri.query =~ "state="
  end

  describe "hosted domain" do
    setup %{csrf_state: csrf_state, csrf_conn: csrf_conn} do
      callback = fn code, hd ->
        conn =
          :get
          |> test_conn("/auth/google/callback", %{code: code, state: csrf_state})
          |> set_csrf_cookies(csrf_conn)

        routes = set_options(Ueberauth.routes(), conn, hd: hd)
        Ueberauth.call(conn, routes)
      end

      {:ok, callback: callback}
    end

    test "allows an account whose hd claim matches", %{callback: callback} do
      assert %Plug.Conn{assigns: %{ueberauth_auth: auth}} = callback.("hd_code", "example.com")
      assert auth.uid == "1234_fred"
      assert auth.info.urls.website == "example.com"
    end

    test "rejects an account whose hd claim differs", %{callback: callback} do
      assert %Plug.Conn{assigns: %{ueberauth_failure: failure}} = callback.("hd_code", "other.example")
      assert [%Ueberauth.Failure.Error{message_key: "invalid_hd"}] = failure.errors
    end

    test "rejects an account without an hd claim", %{callback: callback} do
      assert %Plug.Conn{assigns: %{ueberauth_failure: failure}} = callback.("no_hd_code", "example.com")
      assert [%Ueberauth.Failure.Error{message_key: "invalid_hd"}] = failure.errors
    end

    test "\"*\" allows any account with an hd claim", %{callback: callback} do
      assert %Plug.Conn{assigns: %{ueberauth_auth: auth}} = callback.("hd_code", "*")
      assert auth.uid == "1234_fred"
    end

    test "\"*\" rejects an account without an hd claim", %{callback: callback} do
      assert %Plug.Conn{assigns: %{ueberauth_failure: failure}} = callback.("no_hd_code", "*")
      assert [%Ueberauth.Failure.Error{message_key: "invalid_hd"}] = failure.errors
    end

    test "allows any account when hd is not set", %{callback: callback} do
      assert %Plug.Conn{assigns: %{ueberauth_auth: auth}} = callback.("no_hd_code", nil)
      assert auth.uid == "1234_fred"
    end
  end

  describe "email verification" do
    setup %{csrf_state: csrf_state, csrf_conn: csrf_conn} do
      callback = fn code, options ->
        conn =
          :get
          |> test_conn("/auth/google/callback", %{code: code, state: csrf_state})
          |> set_csrf_cookies(csrf_conn)

        routes = set_options(Ueberauth.routes(), conn, options)
        Ueberauth.call(conn, routes)
      end

      auth = fn code, options ->
        %Plug.Conn{assigns: %{ueberauth_auth: auth}} = callback.(code, options)
        auth
      end

      errors = fn code, options ->
        %Plug.Conn{assigns: %{ueberauth_failure: failure}} = callback.(code, options)
        failure.errors
      end

      {:ok, callback: auth, errors: errors}
    end

    test "reports an email that is not verified as nil", %{callback: callback} do
      auth = callback.("email_false", [])
      assert auth.info.email == nil
      assert auth.extra.raw_info.user["email"] == "fred_jones@example.com"
    end

    test "reports an email without email_verified as nil", %{callback: callback} do
      assert callback.("email_missing", []).info.email == nil
    end

    test "accepts email_verified as the string \"true\"", %{callback: callback} do
      assert callback.("email_string_true", []).info.email == "fred_jones@example.com"
    end

    test "uid_field :email uses a verified email as the uid", %{callback: callback} do
      assert callback.("email_string_true", uid_field: :email).uid == "fred_jones@example.com"
    end

    test "uid_field :email fails the callback for an unverified email", %{errors: errors} do
      assert [%Ueberauth.Failure.Error{message_key: "missing_email"}] = errors.("email_false", uid_field: :email)
    end

    test "uid_field :email fails the callback when there is no email", %{errors: errors} do
      assert [%Ueberauth.Failure.Error{message_key: "missing_email"}] =
               errors.("email_absent", uid_field: :email, allow_unverified_email: true)
    end

    test "uid_field :email honours allow_unverified_email: true", %{callback: callback} do
      auth = callback.("email_false", uid_field: :email, allow_unverified_email: true)
      assert auth.uid == "fred_jones@example.com"
    end

    test "allow_unverified_email values other than true do not opt out", %{callback: callback} do
      assert callback.("email_false", allow_unverified_email: nil).info.email == nil
      assert callback.("email_false", allow_unverified_email: "true").info.email == nil
    end

    test "allow_unverified_email: true reports an unverified email", %{callback: callback} do
      assert callback.("email_false", allow_unverified_email: true).info.email == "fred_jones@example.com"
    end
  end

  describe "error handling" do
    setup %{csrf_state: csrf_state, csrf_conn: csrf_conn} do
      callback = fn params ->
        conn =
          :get
          |> test_conn("/auth/google/callback", Map.put(params, :state, csrf_state))
          |> set_csrf_cookies(csrf_conn)

        %Plug.Conn{assigns: %{ueberauth_failure: failure}} = Ueberauth.call(conn, Ueberauth.init([]))
        failure.errors
      end

      {:ok, callback: callback}
    end

    test "handle_request! uses the default scope for a scope param that is not a string" do
      conn = test_conn(:get, "/auth/google", %{"scope" => ["email"]})
      routes = set_options(Ueberauth.routes(), conn, allowed_scopes: :any)

      assert %{"scope" => "email"} = conn |> Ueberauth.call(routes) |> redirect_query()
    end

    test "handle_request! ignores optional params that are not strings" do
      conn = test_conn(:get, "/auth/google", %{"hl" => ["es"]})
      resp = Ueberauth.call(conn, Ueberauth.init([]))

      assert resp.status == 302
      assert [location] = get_resp_header(resp, "location")
      refute location =~ "hl="
    end

    test "handle_callback! fails when the code is missing", %{callback: callback} do
      assert [%Ueberauth.Failure.Error{message_key: "missing_code", message: "No code received"}] = callback.(%{})
    end

    test "handle_callback! reports a missing code when access is denied", %{callback: callback} do
      assert [%Ueberauth.Failure.Error{message_key: "missing_code", message: "No code received"}] =
               callback.(%{"error" => "access_denied"})
    end

    test "handle_callback! fails on a code param that is not a string", %{callback: callback} do
      assert [%Ueberauth.Failure.Error{message_key: "invalid_code"}] = callback.(%{"code" => ["x"]})
    end

    test "handle_callback! handles a transport error that is not an atom", %{callback: callback} do
      assert [%Ueberauth.Failure.Error{message_key: "error", message: message}] =
               callback.(%{code: "transport_error"})

      assert message =~ "tls_alert"
    end

    test "handle_callback! handles a token error with a body that is not a map", %{callback: callback} do
      assert [%Ueberauth.Failure.Error{message_key: "error", message: "No access token received"}] =
               callback.(%{code: "non_map_error_body"})
    end

    test "handle_callback! handles a token response without access_token or error", %{callback: callback} do
      assert [%Ueberauth.Failure.Error{message_key: "error", message: "No access token received"}] =
               callback.(%{code: "no_access_token"})
    end

    test "handle_callback! handles a 401 userinfo response with a map body", %{callback: callback} do
      assert [%Ueberauth.Failure.Error{message_key: "token", message: "unauthorized"}] =
               callback.(%{code: "userinfo_401"})
    end

    test "handle_callback! handles a userinfo response that is not a map", %{callback: callback} do
      assert [%Ueberauth.Failure.Error{message_key: "OAuth2", message: "Unexpected userinfo response"}] =
               callback.(%{code: "userinfo_non_map"})
    end

    test "handle_callback! handles Oauth2.Error", %{csrf_state: csrf_state, csrf_conn: csrf_conn} do
      conn =
        test_conn(:get, "/auth/google/callback", %{code: "oauth2_error", state: csrf_state})
        |> set_csrf_cookies(csrf_conn)

      routes = Ueberauth.init([])
      assert %Plug.Conn{assigns: %{ueberauth_failure: failure}} = Ueberauth.call(conn, routes)
      assert %Ueberauth.Failure{errors: [%Ueberauth.Failure.Error{message: "timeout", message_key: "error"}]} = failure
    end

    test "handle_callback! handles error response", %{csrf_state: csrf_state, csrf_conn: csrf_conn} do
      conn =
        test_conn(:get, "/auth/google/callback", %{code: "error_response", state: csrf_state})
        |> set_csrf_cookies(csrf_conn)

      routes = Ueberauth.init([])
      assert %Plug.Conn{assigns: %{ueberauth_failure: failure}} = Ueberauth.call(conn, routes)

      assert %Ueberauth.Failure{
               errors: [%Ueberauth.Failure.Error{message: "something went wrong", message_key: "some error"}]
             } = failure
    end

    test "handle_callback! handles error response without error_description", %{
      csrf_state: csrf_state,
      csrf_conn: csrf_conn
    } do
      conn =
        test_conn(:get, "/auth/google/callback", %{code: "error_response_no_description", state: csrf_state})
        |> set_csrf_cookies(csrf_conn)

      routes = Ueberauth.init([])
      assert %Plug.Conn{assigns: %{ueberauth_failure: failure}} = Ueberauth.call(conn, routes)

      assert %Ueberauth.Failure{
               errors: [%Ueberauth.Failure.Error{message: "", message_key: "internal_failure"}]
             } = failure
    end
  end
end
