defmodule Ueberauth.Strategy.GithubTest do
  use ExUnit.Case, async: true

  import Mock
  import Plug.Conn
  import Plug.Test
  import Ueberauth.Strategy.Helpers

  alias Ueberauth.Failure
  alias Ueberauth.Failure.Error

  @secret_key_base String.duplicate("test-secret", 8)

  @user %{
    "id" => 583_231,
    "login" => "octocat",
    "name" => "The Octocat",
    "bio" => "There once was...",
    "location" => "San Francisco",
    "avatar_url" => "https://avatars.githubusercontent.com/u/583231",
    "blog" => "https://github.blog",
    "url" => "https://api.github.com/users/octocat",
    "html_url" => "https://github.com/octocat",
    "followers_url" => "https://api.github.com/users/octocat/followers",
    "following_url" => "https://api.github.com/users/octocat/following{/other_user}",
    "gists_url" => "https://api.github.com/users/octocat/gists{/gist_id}",
    "starred_url" => "https://api.github.com/users/octocat/starred{/owner}{/repo}",
    "subscriptions_url" => "https://api.github.com/users/octocat/subscriptions",
    "organizations_url" => "https://api.github.com/users/octocat/orgs",
    "repos_url" => "https://api.github.com/users/octocat/repos",
    "events_url" => "https://api.github.com/users/octocat/events{/privacy}",
    "received_events_url" => "https://api.github.com/users/octocat/received_events",
    "email" => nil
  }

  @emails [
    %{"email" => "secondary@example.com", "primary" => false, "verified" => true},
    %{"email" => "primary@example.com", "primary" => true, "verified" => true}
  ]

  @not_found {:error, %OAuth2.Response{status_code: 404, body: %{"message" => "Not Found"}}}

  # Email scenarios: the "email:<name>" code selects the profile email returned
  # by /user and the /user/emails response.
  @email_scenarios %{
    "unverified_primary" =>
      {nil,
       [
         %{"email" => "primary@example.com", "primary" => true, "verified" => false},
         %{"email" => "secondary@example.com", "primary" => false, "verified" => true}
       ]},
    "both_verified" =>
      {"public@example.com",
       [
         %{"email" => "public@example.com", "primary" => false, "verified" => true},
         %{"email" => "primary@example.com", "primary" => true, "verified" => true}
       ]},
    "profile_not_listed" =>
      {"public@example.com",
       [%{"email" => "primary@example.com", "primary" => true, "verified" => false}]},
    "profile_unverified" =>
      {"public@example.com",
       [
         %{"email" => "primary@example.com", "primary" => true, "verified" => false},
         %{"email" => "public@example.com", "primary" => false, "verified" => false}
       ]},
    "profile_verified" =>
      {"public@example.com",
       [
         %{"email" => "primary@example.com", "primary" => true, "verified" => false},
         %{"email" => "public@example.com", "primary" => false, "verified" => true}
       ]},
    "verified_string" =>
      {nil, [%{"email" => "primary@example.com", "primary" => true, "verified" => "true"}]},
    "emails_unavailable" => {"public@example.com", @not_found}
  }

  setup_with_mocks([
    {OAuth2.Client, [:passthrough],
     [
       get_token!: &oauth2_get_token!/4,
       get: &oauth2_get/4
     ]}
  ]) do
    # Create a connection with Ueberauth's CSRF cookies so they can be recycled during tests
    routes = Ueberauth.init([])
    csrf_conn = test_conn(:get, "/auth/github", %{}) |> Ueberauth.call(routes)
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

  defp callback(code, %{csrf_state: state, csrf_conn: csrf_conn}, opts \\ []) do
    conn =
      test_conn(:get, "/auth/github/callback", %{code: code, state: state})
      |> set_csrf_cookies(csrf_conn)

    routes = Ueberauth.routes() |> set_options(conn, opts)
    Ueberauth.call(conn, routes)
  end

  defp email_for(scenario, ctx, opts \\ []) do
    assert %Plug.Conn{assigns: %{ueberauth_auth: auth}} =
             callback("email:" <> scenario, ctx, opts)

    auth.info.email
  end

  defp failure(conn) do
    assert %Plug.Conn{assigns: %{ueberauth_failure: failure}} = conn
    failure
  end

  defp query_params(resp) do
    assert [location] = get_resp_header(resp, "location")
    location |> URI.parse() |> Map.fetch!(:query) |> Plug.Conn.Query.decode()
  end

  # --- OAuth2.Client stubs -------------------------------------------------
  # The code selects the scenario, the access token selects the API responses.

  defp access_token(token, extra \\ %{}) do
    OAuth2.AccessToken.new(Map.merge(%{"access_token" => token}, extra))
  end

  defp with_token(client, token), do: %{client | token: token}

  defp oauth2_get_token!(client, [code: "success_code"], _headers, _opts),
    do: with_token(client, access_token("success_token", %{"scope" => "user,repo"}))

  defp oauth2_get_token!(client, [code: "expiring_code"], _headers, _opts) do
    token = access_token("success_token", %{"refresh_token" => "refresh", "expires_in" => 3600})
    with_token(client, token)
  end

  defp oauth2_get_token!(client, [code: "uid_code"], _headers, _opts),
    do: with_token(client, access_token("uid_token"))

  defp oauth2_get_token!(client, [code: "private_email_code"], _headers, _opts),
    do: with_token(client, access_token("private_email_token"))

  defp oauth2_get_token!(client, [code: "no_primary_code"], _headers, _opts),
    do: with_token(client, access_token("no_primary_token"))

  defp oauth2_get_token!(client, [code: "emails_error_code"], _headers, _opts),
    do: with_token(client, access_token("emails_error_token"))

  defp oauth2_get_token!(client, [code: "unauthorized_code"], _headers, _opts),
    do: with_token(client, access_token("unauthorized_token"))

  defp oauth2_get_token!(client, [code: "oauth2_error_code"], _headers, _opts),
    do: with_token(client, access_token("oauth2_error_token"))

  defp oauth2_get_token!(client, [code: "response_error_code"], _headers, _opts),
    do: with_token(client, access_token("response_error_token"))

  defp oauth2_get_token!(client, [code: "unknown_error_code"], _headers, _opts),
    do: with_token(client, access_token("unknown_error_token"))

  defp oauth2_get_token!(client, [code: "email:" <> scenario], _headers, _opts),
    do: with_token(client, access_token("email:" <> scenario))

  defp oauth2_get_token!(_client, [code: "token_error_code"], _headers, _opts),
    do: raise(%OAuth2.Error{reason: "Server responded with status: 500"})

  defp oauth2_get_token!(client, [code: "user_status_code"], _headers, _opts),
    do: with_token(client, access_token("user_status_token"))

  defp oauth2_get_token!(client, [code: "emails_status_code"], _headers, _opts),
    do: with_token(client, access_token("emails_status_token"))

  # GitHub answers a bad code with 200 and an error body, so there is no access token.
  defp oauth2_get_token!(client, [code: "bad_code"], _headers, _opts) do
    error = %{
      "error" => "bad_verification_code",
      "error_description" => "The code passed is incorrect or expired."
    }

    with_token(client, OAuth2.AccessToken.new(error))
  end

  defp response(body, code \\ 200), do: {:ok, %OAuth2.Response{status_code: code, body: body}}

  defp oauth2_get(%{token: %{access_token: "success_token"}}, "/user", _, _), do: response(@user)

  defp oauth2_get(%{token: %{access_token: "success_token"}}, "/user/emails", _, _),
    do: response(@emails)

  defp oauth2_get(%{token: %{access_token: "uid_token"}}, "/user", _, _),
    do: response(Map.put(@user, "login", "uid_login"))

  defp oauth2_get(%{token: %{access_token: "uid_token"}}, "/user/emails", _, _),
    do: response(@emails)

  defp oauth2_get(%{token: %{access_token: "private_email_token"}}, "/user", _, _),
    do: response(@user)

  defp oauth2_get(%{token: %{access_token: "private_email_token"}}, "/user/emails", _, _),
    do: response([])

  defp oauth2_get(%{token: %{access_token: "no_primary_token"}}, "/user", _, _),
    do: response(@user)

  defp oauth2_get(%{token: %{access_token: "no_primary_token"}}, "/user/emails", _, _),
    do: response([%{"email" => "secondary@example.com", "primary" => false}])

  defp oauth2_get(%{token: %{access_token: "emails_error_token"}}, "/user", _, _),
    do: response(@user)

  defp oauth2_get(%{token: %{access_token: "emails_error_token"}}, "/user/emails", _, _),
    do: {:error, %OAuth2.Error{reason: :econnrefused}}

  defp oauth2_get(%{token: %{access_token: "unauthorized_token"}}, "/user", _, _),
    do: {:error, %OAuth2.Response{status_code: 401, body: %{"message" => "Bad credentials"}}}

  defp oauth2_get(%{token: %{access_token: "oauth2_error_token"}}, "/user", _, _),
    do: {:error, %OAuth2.Error{reason: :timeout}}

  defp oauth2_get(%{token: %{access_token: "response_error_token"}}, "/user", _, _),
    do: {:error, %OAuth2.Response{status_code: 500, body: %{"message" => "Server Error"}}}

  defp oauth2_get(%{token: %{access_token: "unknown_error_token"}}, "/user", _, _),
    do: {:error, :boom}

  # oauth2 2.x returns {:error, response} for 4xx, but other versions and
  # adapters may not.
  defp oauth2_get(%{token: %{access_token: "user_status_token"}}, "/user", _, _),
    do: response(%{"message" => "Not Found"}, 404)

  defp oauth2_get(%{token: %{access_token: "emails_status_token"}}, "/user", _, _),
    do: response(@user)

  defp oauth2_get(%{token: %{access_token: "emails_status_token"}}, "/user/emails", _, _),
    do: response(%{"message" => "Not Found"}, 404)

  defp oauth2_get(%{token: %{access_token: "email:" <> scenario}}, "/user", _, _) do
    {email, _emails} = Map.fetch!(@email_scenarios, scenario)
    response(Map.put(@user, "email", email))
  end

  defp oauth2_get(%{token: %{access_token: "email:" <> scenario}}, "/user/emails", _, _) do
    case Map.fetch!(@email_scenarios, scenario) do
      {_email, emails} when is_list(emails) -> response(emails)
      {_email, error} -> error
    end
  end

  describe "request phase" do
    test "redirects to the GitHub authorize url with the expected params" do
      conn = test_conn(:get, "/auth/github", %{})
      resp = Ueberauth.call(conn, Ueberauth.init([]))

      assert resp.status == 302
      assert [location] = get_resp_header(resp, "location")

      uri = URI.parse(location)
      assert uri.scheme == "https"
      assert uri.host == "github.com"
      assert uri.path == "/login/oauth/authorize"

      params = query_params(resp)

      assert %{
               "client_id" => "client_id",
               "redirect_uri" => "http://www.example.com/auth/github/callback",
               "response_type" => "code",
               "scope" => "user:email"
             } = params

      # The client secret must never leak into the browser redirect.
      refute Map.has_key?(params, "client_secret")
    end

    test "includes a state param and sets the CSRF cookie" do
      resp = test_conn(:get, "/auth/github", %{}) |> Ueberauth.call(Ueberauth.init([]))

      assert %{"state" => state} = query_params(resp)
      assert state != ""
      assert get_resp_header(resp, "set-cookie") != []
    end

    test "uses the default_scope option" do
      conn = test_conn(:get, "/auth/github", %{})
      routes = Ueberauth.routes() |> set_options(conn, default_scope: "user,public_repo")

      assert %{"scope" => "user,public_repo"} = conn |> Ueberauth.call(routes) |> query_params()
    end

    test "ignores the scope request param by default" do
      conn = test_conn(:get, "/auth/github", %{scope: "repo,delete_repo"})
      routes = set_options(Ueberauth.routes(), conn, default_scope: "user")

      assert %{"scope" => "user"} = conn |> Ueberauth.call(routes) |> query_params()
    end

    for scope <- ["user:email repo", "user:email,repo"] do
      test "uses an allowed scope request param #{inspect(scope)} space-separated" do
        conn = test_conn(:get, "/auth/github", %{scope: unquote(scope)})
        options = [allowed_scopes: ["user:email", "repo"], default_scope: "user"]
        routes = set_options(Ueberauth.routes(), conn, options)

        assert %{"scope" => "user:email repo"} = conn |> Ueberauth.call(routes) |> query_params()
      end
    end

    test "uses default_scope when the scope request param is not allowed" do
      conn = test_conn(:get, "/auth/github", %{scope: "user:email repo,gist"})
      options = [allowed_scopes: ["user:email", "repo"], default_scope: "user"]
      routes = set_options(Ueberauth.routes(), conn, options)

      assert %{"scope" => "user"} = conn |> Ueberauth.call(routes) |> query_params()
    end

    test "sends an empty redirect_uri when send_redirect_uri is false" do
      conn = test_conn(:get, "/auth/github", %{})
      routes = Ueberauth.routes() |> set_options(conn, send_redirect_uri: false)

      params = conn |> Ueberauth.call(routes) |> query_params()
      # OAuth2 sends an empty redirect_uri when none is configured on the client.
      assert params["redirect_uri"] == ""
      assert params["client_id"] == "client_id"
    end
  end

  describe "callback phase success" do
    test "populates uid, info, credentials and extra", ctx do
      assert %Plug.Conn{assigns: %{ueberauth_auth: auth}} = callback("success_code", ctx)

      assert auth.provider == :github
      assert auth.strategy == Ueberauth.Strategy.Github
      assert auth.uid == 583_231

      assert auth.info.name == "The Octocat"
      assert auth.info.nickname == "octocat"
      assert auth.info.description == "There once was..."
      assert auth.info.location == "San Francisco"
      assert auth.info.image == "https://avatars.githubusercontent.com/u/583231"
      # No public email, so the primary one from /user/emails is used.
      assert auth.info.email == "primary@example.com"

      assert auth.info.urls.html_url == "https://github.com/octocat"
      assert auth.info.urls.api_url == "https://api.github.com/users/octocat"
      assert auth.info.urls.avatar_url == "https://avatars.githubusercontent.com/u/583231"
      assert auth.info.urls.blog == "https://github.blog"
      assert auth.info.urls.repos_url == "https://api.github.com/users/octocat/repos"
      assert auth.info.urls.followers_url == "https://api.github.com/users/octocat/followers"

      assert auth.credentials.token == "success_token"
      assert auth.credentials.scopes == ["user", "repo"]
      assert auth.credentials.token_type == "Bearer"
      assert auth.credentials.expires == false
      assert auth.credentials.expires_at == nil
      assert auth.credentials.refresh_token == nil

      assert %OAuth2.AccessToken{access_token: "success_token"} = auth.extra.raw_info.token
      assert auth.extra.raw_info.user["login"] == "octocat"
      assert auth.extra.raw_info.user["emails"] == @emails
    end

    test "exchanges the code through OAuth2.Client", ctx do
      callback("success_code", ctx)
      assert_called(OAuth2.Client.get_token!(:_, [code: "success_code"], :_, :_))
    end

    test "requests the user and emails endpoints with the access token", ctx do
      callback("success_code", ctx)

      assert_called(
        OAuth2.Client.get(%{token: %{access_token: "success_token"}}, "/user", :_, :_)
      )

      assert_called(
        OAuth2.Client.get(%{token: %{access_token: "success_token"}}, "/user/emails", :_, :_)
      )
    end

    test "reports expiry and refresh token when GitHub returns them", ctx do
      assert %Plug.Conn{assigns: %{ueberauth_auth: auth}} = callback("expiring_code", ctx)

      assert auth.credentials.expires == true
      assert is_integer(auth.credentials.expires_at)
      assert auth.credentials.refresh_token == "refresh"
    end

    test "cleans the raw user and token out of the conn privates", ctx do
      conn = callback("success_code", ctx)

      assert conn.private.github_user == nil
      assert conn.private.github_token == nil
    end
  end

  describe "uid_field option" do
    test "defaults to the numeric user id", ctx do
      assert %Plug.Conn{assigns: %{ueberauth_auth: auth}} = callback("uid_code", ctx)
      assert auth.uid == 583_231
    end

    test "picks another field of the user", ctx do
      assert %Plug.Conn{assigns: %{ueberauth_auth: auth}} =
               callback("uid_code", ctx, uid_field: :login)

      assert auth.uid == "uid_login"
    end

    test "email uses the verified email address", ctx do
      assert %Plug.Conn{assigns: %{ueberauth_auth: auth}} =
               callback("uid_code", ctx, uid_field: :email)

      assert auth.uid == "primary@example.com"
    end

    test "email fails the callback when there is no verified email address", ctx do
      assert %Failure{errors: [%Error{message_key: "missing_email"}]} =
               "email:unverified_primary" |> callback(ctx, uid_field: :email) |> failure()
    end

    test "email fails the callback when /user/emails cannot be read", ctx do
      assert %Failure{errors: [%Error{message_key: "missing_email"}]} =
               "email:emails_unavailable" |> callback(ctx, uid_field: :email) |> failure()
    end

    test "email uses the noreply address with allow_private_emails", ctx do
      assert %Plug.Conn{assigns: %{ueberauth_auth: auth}} =
               callback("email:unverified_primary", ctx,
                 uid_field: :email,
                 allow_private_emails: true
               )

      assert auth.uid == "583231+octocat@users.noreply.github.com"
    end
  end

  describe "email selection" do
    test "uses the verified primary email from /user/emails", ctx do
      assert %Plug.Conn{assigns: %{ueberauth_auth: auth}} = callback("success_code", ctx)
      assert auth.info.email == "primary@example.com"
    end

    test "prefers the verified primary email over a verified profile email", ctx do
      assert email_for("both_verified", ctx) == "primary@example.com"
    end

    test "ignores a primary email that is not verified", ctx do
      assert email_for("unverified_primary", ctx) == nil
    end

    test "only treats a boolean true as verified", ctx do
      assert email_for("verified_string", ctx) == nil
    end

    test "ignores a profile email that is not in /user/emails", ctx do
      assert email_for("profile_not_listed", ctx) == nil
    end

    test "ignores a profile email that /user/emails lists as unverified", ctx do
      assert email_for("profile_unverified", ctx) == nil
    end

    test "uses a profile email that /user/emails lists as verified", ctx do
      assert email_for("profile_verified", ctx) == "public@example.com"
    end

    test "ignores the profile email when /user/emails cannot be read", ctx do
      assert email_for("emails_unavailable", ctx) == nil
    end

    test "uses the noreply address when no verified email exists and allow_private_emails is on",
         ctx do
      assert email_for("unverified_primary", ctx, allow_private_emails: true) ==
               "583231+octocat@users.noreply.github.com"
    end

    test "keeps the full emails list with the verified flags in raw_info", ctx do
      {_email, emails} = @email_scenarios["unverified_primary"]

      assert %Plug.Conn{assigns: %{ueberauth_auth: auth}} =
               callback("email:unverified_primary", ctx)

      assert auth.extra.raw_info.user["emails"] == emails
    end

    test "is nil when the email is private and allow_private_emails is off", ctx do
      assert %Plug.Conn{assigns: %{ueberauth_auth: auth}} = callback("private_email_code", ctx)
      assert auth.info.email == nil
    end

    test "is nil when no listed email is primary and allow_private_emails is off", ctx do
      assert %Plug.Conn{assigns: %{ueberauth_auth: auth}} = callback("no_primary_code", ctx)
      assert auth.info.email == nil
    end

    test "uses the noreply address when allow_private_emails is on", ctx do
      conn = callback("private_email_code", ctx, allow_private_emails: true)

      assert %Plug.Conn{assigns: %{ueberauth_auth: auth}} = conn
      assert auth.info.email == "583231+octocat@users.noreply.github.com"
    end

    test "allow_private_emails does not override a real primary email", ctx do
      assert %Plug.Conn{assigns: %{ueberauth_auth: auth}} =
               callback("success_code", ctx, allow_private_emails: true)

      assert auth.info.email == "primary@example.com"
    end

    test "still succeeds when the emails request fails", ctx do
      assert %Plug.Conn{assigns: %{ueberauth_auth: auth}} = callback("emails_error_code", ctx)

      assert auth.uid == 583_231
      assert auth.info.email == nil
      refute Map.has_key?(auth.extra.raw_info.user, "emails")
    end
  end

  describe "callback phase errors" do
    test "missing code", %{csrf_state: state, csrf_conn: csrf_conn} do
      conn =
        test_conn(:get, "/auth/github/callback", %{state: state})
        |> set_csrf_cookies(csrf_conn)

      assert %Failure{errors: [%Error{message_key: "missing_code", message: "No code received"}]} =
               conn |> Ueberauth.call(Ueberauth.init([])) |> failure()
    end

    test "token response without an access token", ctx do
      assert %Failure{
               provider: :github,
               errors: [
                 %Error{
                   message_key: "bad_verification_code",
                   message: "The code passed is incorrect or expired."
                 }
               ]
             } = "bad_code" |> callback(ctx) |> failure()
    end

    test "401 from the user endpoint reports the bad credentials message", ctx do
      assert %Failure{errors: [%Error{message_key: "OAuth2", message: "Bad credentials"}]} =
               "unauthorized_code" |> callback(ctx) |> failure()
    end

    test "OAuth2.Error from the user endpoint", ctx do
      assert %Failure{errors: [%Error{message_key: "OAuth2"}]} =
               "oauth2_error_code" |> callback(ctx) |> failure()
    end

    test "error response from the user endpoint", ctx do
      assert %Failure{errors: [%Error{message_key: "OAuth2", message: "Server Error"}]} =
               "response_error_code" |> callback(ctx) |> failure()
    end

    test "unrecognised error from the user endpoint", ctx do
      assert %Failure{errors: [%Error{message_key: "OAuth2", message: "unknown error"}]} =
               "unknown_error_code" |> callback(ctx) |> failure()
    end

    test "non-binary code is treated as missing", %{csrf_state: state, csrf_conn: csrf_conn} do
      conn =
        test_conn(:get, "/auth/github/callback", %{code: ["success_code"], state: state})
        |> set_csrf_cookies(csrf_conn)

      assert %Failure{errors: [%Error{message_key: "missing_code"}]} =
               conn |> Ueberauth.call(Ueberauth.init([])) |> failure()

      assert_not_called(OAuth2.Client.get_token!(:_, :_, :_, :_))
    end

    test "token endpoint error fails the callback without its details", ctx do
      assert %Failure{
               errors: [
                 %Error{message_key: "OAuth2", message: "Failed to obtain an access token"}
               ]
             } = "token_error_code" |> callback(ctx) |> failure()
    end

    test "unexpected status from the user endpoint", ctx do
      assert %Failure{errors: [%Error{message_key: "OAuth2", message: "unknown error"}]} =
               "user_status_code" |> callback(ctx) |> failure()
    end

    test "unexpected status from the emails endpoint", ctx do
      assert %Failure{
               errors: [
                 %Error{
                   message_key: "OAuth2",
                   message: "unexpected response from the emails endpoint"
                 }
               ]
             } = "emails_status_code" |> callback(ctx) |> failure()
    end

    test "failed callbacks do not assign an auth struct", ctx do
      conn = callback("unauthorized_code", ctx)
      refute Map.has_key?(conn.assigns, :ueberauth_auth)
    end
  end

  describe "CSRF state handling" do
    test "rejects a callback whose state does not match the cookie", %{csrf_conn: csrf_conn} do
      conn =
        test_conn(:get, "/auth/github/callback", %{code: "success_code", state: "forged"})
        |> set_csrf_cookies(csrf_conn)

      assert %Failure{errors: [%Error{message_key: "csrf_attack"}]} =
               conn |> Ueberauth.call(Ueberauth.init([])) |> failure()

      assert_not_called(OAuth2.Client.get_token!(:_, :_, :_, :_))
    end

    test "rejects a callback without a state param", %{csrf_conn: csrf_conn} do
      conn =
        test_conn(:get, "/auth/github/callback", %{code: "success_code"})
        |> set_csrf_cookies(csrf_conn)

      assert %Failure{errors: [%Error{message_key: "csrf_attack"}]} =
               conn |> Ueberauth.call(Ueberauth.init([])) |> failure()
    end

    test "rejects a callback without the CSRF cookie", %{csrf_state: state} do
      conn = test_conn(:get, "/auth/github/callback", %{code: "success_code", state: state})

      assert %Failure{errors: [%Error{message_key: "csrf_attack"}]} =
               conn |> Ueberauth.call(Ueberauth.init([])) |> failure()
    end
  end
end
