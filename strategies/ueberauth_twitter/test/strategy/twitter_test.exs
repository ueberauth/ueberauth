defmodule Ueberauth.Strategy.TwitterTest do
  use ExUnit.Case, async: false
  import Plug.Test

  import Mock
  import Plug.Conn
  import Ueberauth.Strategy.Helpers

  alias Ueberauth.Strategy.Twitter

  @secret_key_base String.duplicate("test-secret", 8)

  @user %{
    "id_str" => "12345",
    "email" => "fred@example.com",
    "name" => "Fred Jones",
    "screen_name" => "fredj",
    "description" => "Mystery solver",
    "location" => "Coolsville",
    "url" => "https://fred.example.com",
    "profile_image_url_https" => "https://example.com/fred.png"
  }

  setup_with_mocks([
    {HTTPoison, [:passthrough], [get: &http_get/3]}
  ]) do
    # Create a connection with Ueberauth's CSRF cookies so they can be recycled during tests
    routes = Ueberauth.init([])
    csrf_conn = test_conn(:get, "/auth/twitter", %{}) |> Ueberauth.call(routes)
    csrf_state = with_state_param([], csrf_conn) |> Keyword.get(:state)

    {:ok, csrf_conn: csrf_conn, csrf_state: csrf_state}
  end

  # Ueberauth signs the state cookie, which requires a secret_key_base.
  defp test_conn(method, path, params) do
    method
    |> conn(path, params)
    |> Map.put(:secret_key_base, @secret_key_base)
    |> init_test_session(%{})
  end

  defp set_options(routes, conn, opt) do
    case Enum.find_index(routes, &(elem(&1, 0) == {conn.request_path, conn.method})) do
      nil ->
        routes

      idx ->
        update_in(routes, [Access.at(idx), Access.elem(1), Access.elem(2)], &%{&1 | options: opt})
    end
  end

  # Mock of the HTTP boundary. OAuth1 puts the oauth_* params (token, verifier)
  # in the Authorization header, so that is what the fake Twitter inspects.

  defp http_get(url, headers, opts) do
    {_, auth} = List.keyfind(headers, "Authorization", 0)
    send(self(), {:http_get, url, auth, opts})
    twitter(URI.parse(url).path, auth)
  end

  defp twitter("/oauth/request_token", _auth) do
    text(
      "oauth_token=request_token&oauth_token_secret=request_secret&oauth_callback_confirmed=true"
    )
  end

  defp twitter("/oauth/access_token", auth) do
    [_, verifier] = Regex.run(~r/oauth_verifier="([^"]+)"/, auth)
    access_token_response(verifier)
  end

  defp twitter("/1.1/account/verify_credentials.json", auth) do
    cond do
      auth =~ ~s(oauth_token="access_token") ->
        json(200, @user)

      auth =~ ~s(oauth_token="unauthorized_token") ->
        json(401, %{})

      auth =~ ~s(oauth_token="api_error_token") ->
        json(429, %{"errors" => [%{"message" => "Rate limit exceeded"}]})

      auth =~ ~s(oauth_token="html_error_token") ->
        text("<html>Bad gateway</html>", 502)

      auth =~ ~s(oauth_token="text_user_token") ->
        text("id_str=12345")

      auth =~ ~s(oauth_token="transport_token") ->
        {:error, %HTTPoison.Error{reason: :timeout}}
    end
  end

  defp access_token_response("good_verifier"),
    do: text("oauth_token=access_token&oauth_token_secret=access_secret")

  defp access_token_response("denied_verifier"), do: text("denied", 401)

  defp access_token_response("json_error_verifier"),
    do: json(403, %{"errors" => [%{"message" => "Forbidden", "code" => 99}]})

  defp access_token_response("unexpected_verifier"), do: text("boom", 500)

  # Any other "<name>_verifier" is exchanged for the access token "<name>_token".
  defp access_token_response(verifier) do
    name = String.replace_suffix(verifier, "_verifier", "")
    text("oauth_token=#{name}_token&oauth_token_secret=s")
  end

  defp text(body, status \\ 200),
    do:
      {:ok,
       %HTTPoison.Response{
         status_code: status,
         body: body,
         headers: [{"content-type", "text/plain"}]
       }}

  defp json(status, body) do
    {:ok,
     %HTTPoison.Response{
       status_code: status,
       body: Ueberauth.json_library().encode!(body),
       headers: [{"content-type", "application/json; charset=utf-8"}]
     }}
  end

  defp set_csrf_cookies(conn, csrf_conn) do
    conn
    |> recycle_cookies(csrf_conn)
    |> fetch_cookies()
  end

  # Runs the callback phase with a request token already stored in the session.
  defp callback(params, csrf_conn, routes \\ Ueberauth.init([])) do
    :get
    |> test_conn("/auth/twitter/callback", params)
    |> put_session(:twitter_token, {"request_token", "request_secret"})
    |> set_csrf_cookies(csrf_conn)
    |> Ueberauth.call(routes)
  end

  defp verifier_params(verifier, state),
    do: %{oauth_token: "request_token", oauth_verifier: verifier, state: state}

  describe "request phase" do
    test "stores the request token in the session and redirects to Twitter" do
      resp = Ueberauth.call(test_conn(:get, "/auth/twitter", %{}), Ueberauth.init([]))

      assert resp.status == 302
      assert get_session(resp, :twitter_token) == {"request_token", "request_secret"}
      assert [location] = get_resp_header(resp, "location")

      uri = URI.parse(location)
      assert uri.host == "api.twitter.com"
      assert uri.path == "/oauth/authorize"
      assert URI.decode_query(uri.query) == %{"oauth_token" => "request_token"}
    end

    test "asks for the request token with a callback url carrying the state param" do
      Ueberauth.call(test_conn(:get, "/auth/twitter", %{}), Ueberauth.init([]))

      assert_received {:http_get, "https://api.twitter.com/oauth/request_token", auth, _}
      assert [_, callback] = Regex.run(~r/oauth_callback="([^"]+)"/, auth)
      callback_uri = callback |> URI.decode_www_form() |> URI.parse()
      assert callback_uri.path == "/auth/twitter/callback"
      assert %{"state" => state} = URI.decode_query(callback_uri.query)
      assert byte_size(state) > 0
    end
  end

  describe "callback phase" do
    test "populates the auth struct on success", %{csrf_conn: csrf_conn, csrf_state: csrf_state} do
      conn =
        callback(
          %{oauth_token: "request_token", oauth_verifier: "good_verifier", state: csrf_state},
          csrf_conn
        )

      assert %Plug.Conn{assigns: %{ueberauth_auth: auth}} = conn
      assert auth.provider == :twitter
      assert auth.strategy == Twitter
      assert auth.uid == "12345"

      assert auth.credentials.token == "access_token"
      assert auth.credentials.secret == "access_secret"

      assert auth.info.email == "fred@example.com"
      assert auth.info.name == "Fred Jones"
      assert auth.info.nickname == "fredj"
      assert auth.info.description == "Mystery solver"
      assert auth.info.location == "Coolsville"
      assert auth.info.image == "https://example.com/fred.png"

      assert auth.info.urls == %{
               Twitter: "https://twitter.com/fredj",
               Website: "https://fred.example.com"
             }

      assert auth.extra.raw_info.user == @user
    end

    test "requests the user with email and without entities or status", %{
      csrf_conn: csrf_conn,
      csrf_state: csrf_state
    } do
      callback(
        %{oauth_token: "request_token", oauth_verifier: "good_verifier", state: csrf_state},
        csrf_conn
      )

      assert_received {:http_get, "https://api.twitter.com/1.1/account/verify_credentials.json",
                       auth, opts}

      assert Enum.sort(opts[:params]) ==
               Enum.sort([
                 {"include_email", true},
                 {"include_entities", false},
                 {"skip_status", true}
               ])

      assert auth =~ ~s(oauth_token="access_token")
    end

    test "uid_field option picks a different user field", %{
      csrf_conn: csrf_conn,
      csrf_state: csrf_state
    } do
      conn = test_conn(:get, "/auth/twitter/callback", %{})
      routes = Ueberauth.routes() |> set_options(conn, uid_field: "screen_name")

      assert %Plug.Conn{assigns: %{ueberauth_auth: auth}} =
               callback(
                 %{
                   oauth_token: "request_token",
                   oauth_verifier: "good_verifier",
                   state: csrf_state
                 },
                 csrf_conn,
                 routes
               )

      assert auth.uid == "fredj"
    end

    test "cleans up the session token and private user after a successful auth", %{
      csrf_conn: csrf_conn,
      csrf_state: csrf_state
    } do
      conn =
        callback(
          %{oauth_token: "request_token", oauth_verifier: "good_verifier", state: csrf_state},
          csrf_conn
        )

      assert get_session(conn, :twitter_token) == nil
      assert conn.private.twitter_user == nil
    end
  end

  describe "error handling" do
    test "missing oauth_verifier is reported as missing_code", %{
      csrf_conn: csrf_conn,
      csrf_state: csrf_state
    } do
      conn = callback(%{oauth_token: "request_token", state: csrf_state}, csrf_conn)

      assert %Plug.Conn{assigns: %{ueberauth_failure: failure}} = conn

      assert [%Ueberauth.Failure.Error{message_key: "missing_code", message: "No code received"}] =
               failure.errors

      refute Map.has_key?(conn.assigns, :ueberauth_auth)
    end

    test "an oauth_token that differs from the session request token is rejected", %{
      csrf_conn: csrf_conn,
      csrf_state: csrf_state
    } do
      conn =
        callback(
          %{oauth_token: "other_token", oauth_verifier: "good_verifier", state: csrf_state},
          csrf_conn
        )

      assert %Plug.Conn{assigns: %{ueberauth_failure: failure}} = conn
      assert [%Ueberauth.Failure.Error{message_key: "invalid_token"}] = failure.errors
      refute_received {:http_get, "https://api.twitter.com/oauth/access_token", _, _}
    end

    test "a missing oauth_token is rejected", %{csrf_conn: csrf_conn, csrf_state: csrf_state} do
      conn = callback(%{oauth_verifier: "good_verifier", state: csrf_state}, csrf_conn)

      assert %Plug.Conn{assigns: %{ueberauth_failure: failure}} = conn
      assert [%Ueberauth.Failure.Error{message_key: "invalid_token"}] = failure.errors
      refute_received {:http_get, "https://api.twitter.com/oauth/access_token", _, _}
    end

    test "a missing session request token fails instead of raising", %{
      csrf_conn: csrf_conn,
      csrf_state: csrf_state
    } do
      conn =
        :get
        |> test_conn("/auth/twitter/callback", %{
          oauth_token: "request_token",
          oauth_verifier: "good_verifier",
          state: csrf_state
        })
        |> set_csrf_cookies(csrf_conn)
        |> Ueberauth.call(Ueberauth.init([]))

      assert %Plug.Conn{assigns: %{ueberauth_failure: failure}} = conn
      assert [%Ueberauth.Failure.Error{message_key: "missing_token"}] = failure.errors
      refute_received {:http_get, "https://api.twitter.com/oauth/access_token", _, _}
    end

    test "401 from verify_credentials is reported as unauthorized", %{
      csrf_conn: csrf_conn,
      csrf_state: csrf_state
    } do
      conn =
        callback(
          %{
            oauth_token: "request_token",
            oauth_verifier: "unauthorized_verifier",
            state: csrf_state
          },
          csrf_conn
        )

      assert %Plug.Conn{assigns: %{ueberauth_failure: failure}} = conn

      assert [%Ueberauth.Failure.Error{message_key: "token", message: "unauthorized"}] =
               failure.errors
    end

    test "other error statuses surface the first API error message", %{
      csrf_conn: csrf_conn,
      csrf_state: csrf_state
    } do
      conn =
        callback(
          %{
            oauth_token: "request_token",
            oauth_verifier: "api_error_verifier",
            state: csrf_state
          },
          csrf_conn
        )

      assert %Plug.Conn{assigns: %{ueberauth_failure: failure}} = conn

      assert [%Ueberauth.Failure.Error{message_key: "token", message: "Rate limit exceeded"}] =
               failure.errors
    end

    test "a string error from the access token request fails the callback", %{
      csrf_conn: csrf_conn,
      csrf_state: csrf_state
    } do
      conn = callback(verifier_params("denied_verifier", csrf_state), csrf_conn)

      assert %Plug.Conn{assigns: %{ueberauth_failure: failure}} = conn

      assert [%Ueberauth.Failure.Error{message_key: "access_token_error", message: message}] =
               failure.errors

      assert message =~ "401"
    end

    test "an API error from the access token request fails the callback", %{
      csrf_conn: csrf_conn,
      csrf_state: csrf_state
    } do
      conn = callback(verifier_params("json_error_verifier", csrf_state), csrf_conn)

      assert %Plug.Conn{assigns: %{ueberauth_failure: failure}} = conn

      assert [%Ueberauth.Failure.Error{message_key: "99", message: "Forbidden"}] =
               failure.errors
    end

    test "an unexpected access token response fails the callback", %{
      csrf_conn: csrf_conn,
      csrf_state: csrf_state
    } do
      conn = callback(verifier_params("unexpected_verifier", csrf_state), csrf_conn)

      assert %Plug.Conn{assigns: %{ueberauth_failure: failure}} = conn
      assert [%Ueberauth.Failure.Error{message_key: "access_token_error"}] = failure.errors
    end

    test "a non-JSON error body from verify_credentials fails the callback", %{
      csrf_conn: csrf_conn,
      csrf_state: csrf_state
    } do
      conn = callback(verifier_params("html_error_verifier", csrf_state), csrf_conn)

      assert %Plug.Conn{assigns: %{ueberauth_failure: failure}} = conn

      assert [%Ueberauth.Failure.Error{message_key: "token", message: message}] = failure.errors
      refute message =~ "html"
    end

    test "a verify_credentials body that is not a JSON object fails the callback", %{
      csrf_conn: csrf_conn,
      csrf_state: csrf_state
    } do
      conn = callback(verifier_params("text_user_verifier", csrf_state), csrf_conn)

      assert %Plug.Conn{assigns: %{ueberauth_failure: failure}} = conn
      assert [%Ueberauth.Failure.Error{message_key: "invalid_user"}] = failure.errors
      refute Map.has_key?(conn.assigns, :ueberauth_auth)
    end

    test "a transport error from verify_credentials fails the callback", %{
      csrf_conn: csrf_conn,
      csrf_state: csrf_state
    } do
      conn = callback(verifier_params("transport_verifier", csrf_state), csrf_conn)

      assert %Plug.Conn{assigns: %{ueberauth_failure: failure}} = conn
      assert [%Ueberauth.Failure.Error{message_key: "token", message: "timeout"}] = failure.errors
    end

    test "a mismatched state is rejected as a CSRF attack before any API call", %{
      csrf_conn: csrf_conn
    } do
      conn = callback(%{oauth_verifier: "good_verifier", state: "forged_state"}, csrf_conn)

      assert %Plug.Conn{assigns: %{ueberauth_failure: failure}} = conn

      assert [
               %Ueberauth.Failure.Error{
                 message_key: "csrf_attack",
                 message: "Cross-Site Request Forgery attack"
               }
             ] =
               failure.errors

      refute_received {:http_get, "https://api.twitter.com/oauth/access_token", _, _}
    end

    test "a missing state param is rejected as a CSRF attack", %{csrf_conn: csrf_conn} do
      conn = callback(%{oauth_verifier: "good_verifier"}, csrf_conn)

      assert %Plug.Conn{assigns: %{ueberauth_failure: failure}} = conn
      assert [%Ueberauth.Failure.Error{message_key: "csrf_attack"}] = failure.errors
    end
  end
end
