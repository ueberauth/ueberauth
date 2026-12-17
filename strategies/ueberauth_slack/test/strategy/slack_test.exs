defmodule Ueberauth.Strategy.SlackTest.LegacyOAuth do
  @moduledoc false
  # A custom oauth2_module written for earlier versions: it has get_token!/2
  # but not get_access_token/2.

  def authorize_url!(params), do: Ueberauth.Strategy.Slack.OAuth.authorize_url!(params)

  def get_token!([code: "legacy_error"], _options),
    do: raise(%OAuth2.Error{reason: "Server responded with status: 500 body-secret"})

  def get_token!([code: "legacy_ok_false"], _options),
    do: OAuth2.AccessToken.new(%{"ok" => false, "error" => "invalid_code"})

  def get_token!([code: _code], _options),
    do: OAuth2.AccessToken.new(%{"access_token" => "success", "scope" => "users:read"})
end

defmodule Ueberauth.Strategy.SlackTest do
  use ExUnit.Case, async: true

  import Mock
  import Plug.Conn
  import Plug.Test
  import Ueberauth.Strategy.Helpers

  alias Ueberauth.Strategy.Slack
  alias Ueberauth.Strategy.SlackTest.LegacyOAuth

  @secret_key_base String.duplicate("test-secret", 8)

  @auth_test %{
    "ok" => true,
    "url" => "https://example.slack.com/",
    "team" => "Example Workspace",
    "user" => "egon",
    "team_id" => "T0001",
    "user_id" => "U0001"
  }

  @user %{
    "id" => "U0001",
    "team_id" => "T0001",
    "name" => "egon",
    "real_name" => "Egon Spengler",
    "is_admin" => false,
    "profile" => %{
      "real_name" => "Egon Spengler",
      "email" => "egon@example.com",
      "image_48" => "https://example.com/egon_48.png"
    }
  }

  @identity %{
    "ok" => true,
    "user" => %{"id" => "U0002", "name" => "Ray Stantz", "email" => "ray@example.com"},
    "team" => %{"id" => "T0002", "name" => "Identity Workspace", "domain" => "identity"}
  }

  @unauthorized {:error, %OAuth2.Response{status_code: 401, body: %{"ok" => false}}}

  # Each scenario is the access token (and the code that obtains it): the
  # scope Slack grants and the response of each Web API method.
  @scenarios %{
    "success" => %{
      "scope" => "users:read",
      "auth.test" => @auth_test,
      "users.info" => %{"ok" => true, "user" => @user}
    },
    "auth_unauthorized" => %{"scope" => "users:read", "auth.test" => @unauthorized},
    # A token with only identity.basic fails auth.test but can call users.identity.
    "identity" => %{
      "scope" => "identity.basic",
      "auth.test" => %{"ok" => false, "error" => "invalid_auth"},
      "users.identity" => @identity
    },
    "auth_team_only" => %{
      "scope" => "identity.basic",
      "auth.test" => Map.delete(@auth_test, "user_id"),
      "users.identity" => @identity
    },
    "no_email" => %{
      "scope" => "users:read",
      "auth.test" => @auth_test,
      "users.info" => %{"ok" => true, "user" => %{@user | "profile" => %{}}}
    },
    "identity_and_users_read" => %{
      "scope" => "identity.basic,users:read",
      "auth.test" => %{"ok" => false, "error" => "invalid_auth"},
      "users.identity" => @identity,
      "users.info" => %{"ok" => true, "user" => %{@user | "id" => "U0002"}}
    },
    "token_slack_error" => %{"token" => %{"ok" => false, "error" => "invalid_code"}},
    "token_slack_error_description" => %{
      "token" => %{"ok" => false, "error" => "invalid_code", "error_description" => "Bad code"}
    },
    "token_ok_false" => %{"token" => %{"ok" => false}},
    "token_ok_false_with_token" => %{
      "token" => %{"ok" => false, "access_token" => "success", "scope" => "users:read"}
    },
    "token_only" => %{"token" => %{"access_token" => "success"}},
    "token_ok_true" => %{
      "token" => %{"ok" => true, "access_token" => "success", "scope" => "users:read"}
    },
    "token_error_not_string" => %{"token" => %{"ok" => false, "error" => %{"code" => 1}}},
    "token_not_json" => %{"token" => "<html>Bad Gateway</html>"},
    "token_http_error" => %{
      "token" =>
        {:error,
         %OAuth2.Response{
           status_code: 500,
           headers: [{"x-secret", "header-secret"}],
           body: %{"error" => "body-secret"}
         }}
    },
    "token_timeout" => %{"token" => {:error, %OAuth2.Error{reason: :timeout}}},
    "token_tls_error" => %{
      "token" => {:error, %OAuth2.Error{reason: {:tls_alert, ~c"handshake failure"}}}
    },
    "token_scope_not_string" => %{
      "token" => %{"ok" => true, "access_token" => "success", "scope" => ["users:read"]}
    },
    "auth_ok_false" => %{"scope" => "users:read", "auth.test" => %{"ok" => false}},
    "auth_slack_error" => %{
      "scope" => "users:read",
      "auth.test" => %{"ok" => false, "error" => "account_inactive"}
    },
    "auth_http_error" => %{
      "scope" => "users:read",
      "auth.test" => {:error, %OAuth2.Response{status_code: 500, body: "body-secret"}}
    },
    "auth_not_map" => %{"scope" => "users:read", "auth.test" => "<html></html>"},
    "auth_status_not_ok" => %{
      "scope" => "users:read",
      "auth.test" => {:ok, %OAuth2.Response{status_code: 404, body: %{"ok" => true}}}
    },
    "auth_tls_error" => %{
      "scope" => "users:read",
      "auth.test" => {:error, %OAuth2.Error{reason: {:tls_alert, ~c"handshake failure"}}}
    },
    "user_not_map" => %{
      "scope" => "users:read",
      "auth.test" => @auth_test,
      "users.info" => %{"ok" => true, "user" => "egon"}
    },
    "profile_not_map" => %{
      "scope" => "users:read",
      "auth.test" => @auth_test,
      "users.info" => %{"ok" => true, "user" => %{@user | "profile" => "egon"}}
    },
    "identity_team_not_map" => %{
      "scope" => "identity.basic",
      "auth.test" => %{"ok" => false, "error" => "invalid_auth"},
      "users.identity" => %{@identity | "team" => "T0002"}
    },
    "team_slack_error" => %{
      "scope" => "users:read,team:read",
      "auth.test" => @auth_test,
      "users.info" => %{"ok" => true, "user" => @user},
      "team.info" => %{"ok" => false, "error" => "missing_scope"}
    },
    "with_team" => %{
      "scope" => "users:read,team:read,identity.basic",
      "auth.test" => @auth_test,
      "users.identity" => %{
        @identity
        | "team" => %{"id" => "T0001"},
          "user" => %{"id" => "U0001"}
      },
      "users.info" => %{"ok" => true, "user" => @user},
      "team.info" => %{"ok" => true, "team" => %{"id" => "T0001", "name" => "Example"}}
    },
    "no_ids" => %{"scope" => "", "auth.test" => Map.drop(@auth_test, ["team_id", "user_id"])},
    "team_id_not_string" => %{"scope" => "", "auth.test" => %{@auth_test | "team_id" => 1}}
  }

  setup_with_mocks([
    {OAuth2.Client, [:passthrough],
     [
       get_token: &oauth2_get_token/4,
       get: &oauth2_get/4
     ]}
  ]) do
    # Create a connection with Ueberauth's CSRF cookies so they can be recycled during tests
    routes = Ueberauth.init([])
    csrf_conn = test_conn(:get, "/auth/slack", %{}) |> Ueberauth.call(routes)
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

  defp callback(code, ctx, opts \\ []), do: callback_with(%{code: code}, ctx, opts)

  defp callback_with(params, %{csrf_state: state, csrf_conn: csrf_conn}, opts) do
    conn =
      :get
      |> test_conn("/auth/slack/callback", Map.put(params, :state, state))
      |> set_csrf_cookies(csrf_conn)

    routes = Ueberauth.routes() |> set_options(conn, opts)
    Ueberauth.call(conn, routes)
  end

  defp auth(conn) do
    assert %Plug.Conn{assigns: %{ueberauth_auth: auth}} = conn
    auth
  end

  defp errors(conn) do
    assert %Plug.Conn{assigns: %{ueberauth_failure: failure}} = conn
    Enum.map(failure.errors, &{&1.message_key, &1.message})
  end

  defp request(params \\ %{}, opts \\ []) do
    conn = test_conn(:get, "/auth/slack", params)
    routes = Ueberauth.routes() |> set_options(conn, opts)
    resp = Ueberauth.call(conn, routes)

    assert [location] = get_resp_header(resp, "location")
    URI.parse(location)
  end

  defp query_params(%URI{query: query}), do: Plug.Conn.Query.decode(query)

  # --- OAuth2.Client stubs -------------------------------------------------

  # The "token" entry overrides the token response: a body, or an error tuple.
  defp oauth2_get_token(client, [code: code], _headers, _opts) do
    scenario = Map.fetch!(@scenarios, code)
    default = %{"access_token" => code, "scope" => scenario["scope"], "team_id" => "T0001"}

    case Map.get(scenario, "token", default) do
      {:error, _} = error -> error
      body -> {:ok, %{client | token: OAuth2.AccessToken.new(body)}}
    end
  end

  defp oauth2_get(_client, url, headers, _opts) do
    assert {:authorization, "Bearer " <> token} = List.keyfind(headers, :authorization, 0)
    %URI{path: "/api/" <> method} = URI.parse(url)

    case @scenarios |> Map.fetch!(token) |> Map.fetch!(method) do
      {:error, _} = error -> error
      {:ok, _} = ok -> ok
      body -> {:ok, %OAuth2.Response{status_code: 200, body: body}}
    end
  end

  describe "request phase" do
    test "redirects to the Slack authorize url" do
      uri = request()

      assert %URI{scheme: "https", host: "slack.com", path: "/oauth/authorize"} = uri

      assert %{
               "client_id" => "client_id",
               "redirect_uri" => "http://www.example.com/auth/slack/callback",
               "response_type" => "code",
               "scope" => "users:read",
               "state" => state
             } = query_params(uri)

      assert state != ""
      refute Map.has_key?(query_params(uri), "client_secret")
    end
  end

  describe "scope request param" do
    test "is ignored by default" do
      assert %{"scope" => "users:read"} =
               %{scope: "users:read,admin"} |> request() |> query_params()
    end

    test "is used when every scope is allowed" do
      opts = [allowed_scopes: ["users:read", "team:read"]]

      assert %{"scope" => "users:read,team:read"} =
               %{scope: "users:read team:read"} |> request(opts) |> query_params()
    end

    test "falls back to the default scope when a scope is not allowed" do
      opts = [allowed_scopes: ["users:read", "team:read"]]

      assert %{"scope" => "users:read"} =
               %{scope: "users:read,admin"} |> request(opts) |> query_params()
    end

    test "is used as given with allowed_scopes: :any" do
      assert %{"scope" => "users:read admin"} =
               %{scope: "users:read admin"} |> request(allowed_scopes: :any) |> query_params()
    end
  end

  describe "token request" do
    test "sends the client secret with HTTP Basic auth, not as a param" do
      client = Slack.OAuth.client()
      client = Slack.OAuth.get_token(client, [code: "abc"], [])

      refute Map.has_key?(client.params, "client_secret")
      refute Map.has_key?(client.params, :client_secret)

      expected = "Basic " <> Base.encode64("client_id:client_secret")
      assert {"authorization", ^expected} = List.keyfind(client.headers, "authorization", 0)
    end
  end

  describe "callback phase" do
    test "builds the auth from auth.test and users.info", ctx do
      auth = auth(callback("success", ctx))

      assert auth.provider == :slack
      assert auth.uid == "T0001:U0001"
      assert auth.info.name == "Egon Spengler"
      assert auth.info.nickname == "egon"
      assert auth.info.email == "egon@example.com"
      assert auth.info.image == "https://example.com/egon_48.png"
      assert auth.credentials.token == "success"
      assert auth.credentials.scopes == ["users:read"]
      assert auth.credentials.other.team_id == "T0001"
      assert auth.credentials.other.user_id == "U0001"
      assert auth.extra.raw_info.auth == @auth_test
      assert auth.extra.raw_info.user == @user
    end

    test "exposes the team and user ids in extra", ctx do
      auth = auth(callback("success", ctx))

      assert auth.extra.raw_info.team_id == "T0001"
      assert auth.extra.raw_info.user_id == "U0001"
    end

    test "reports an unauthorized token", ctx do
      assert [{"token", "unauthorized"}] = errors(callback("auth_unauthorized", ctx))
    end

    test "fails without a code", ctx do
      assert [{"missing_code", _}] = errors(callback_with(%{}, ctx, []))
    end
  end

  describe "uid" do
    test "is the team id and user id from users.identity", ctx do
      auth = auth(callback("identity", ctx))

      assert auth.uid == "T0002:U0002"
      assert auth.extra.raw_info.team_id == "T0002"
      assert auth.credentials.other.team_id == "T0002"
    end

    test "does not combine ids from auth.test and users.identity", ctx do
      auth = auth(callback("auth_team_only", ctx))

      assert auth.uid == "T0002:U0002"

      assert {auth.credentials.other.team_id, auth.credentials.other.user_id} ==
               {"T0002", "U0002"}
    end

    test "uid_field :user_id is the Slack user id", ctx do
      assert auth(callback("success", ctx, uid_field: :user_id)).uid == "U0001"
    end

    test "uid_field :email is the profile email", ctx do
      assert auth(callback("success", ctx, uid_field: :email)).uid == "egon@example.com"
    end

    test "uid_field :email fails when Slack returns no email", ctx do
      assert [{"missing_email", _}] = errors(callback("no_email", ctx, uid_field: :email))
    end

    test "the default uid does not need an email", ctx do
      assert auth(callback("no_email", ctx)).uid == "T0001:U0001"
    end

    test "fails when Slack returns no team and user id", ctx do
      assert [{"missing_uid", _}] = errors(callback("no_ids", ctx))
    end

    test "fails when the team id is not a string", ctx do
      assert [{"missing_uid", _}] = errors(callback("team_id_not_string", ctx))
    end

    for field <- [:nickname, :name, "nickname"] do
      test "fails for the unsupported uid_field #{inspect(field)}", ctx do
        conn = callback("success", ctx, uid_field: unquote(field))

        assert [{"invalid_uid_field", _}] = errors(conn)
      end
    end
  end

  describe "team option" do
    test "allows a member of the configured team", ctx do
      assert auth(callback("success", ctx, team: "T0001")).uid == "T0001:U0001"
    end

    test "rejects a member of another team", ctx do
      assert [{"invalid_team", _}] = errors(callback("success", ctx, team: "T9999"))
    end

    test "checks the users.identity team", ctx do
      assert [{"invalid_team", _}] = errors(callback("identity", ctx, team: "T0001"))
    end

    test "rejects a response without a team id", ctx do
      assert [{"invalid_team", _}] = errors(callback("no_ids", ctx, team: "T0001"))
    end

    test "is sent to Slack in the request phase" do
      assert %{"team" => "T0001"} = %{} |> request(team: "T0001") |> query_params()
    end
  end

  describe "callback errors" do
    test "fails on a code that is not a string", ctx do
      assert [{"invalid_code", _}] = errors(callback_with(%{code: %{"a" => "b"}}, ctx, []))
    end

    test "reports a Slack token error without a description", ctx do
      assert [{"invalid_code", "Slack returned an error"}] =
               errors(callback("token_slack_error", ctx))
    end

    test "reports a Slack token error description", ctx do
      assert [{"invalid_code", "Bad code"}] =
               errors(callback("token_slack_error_description", ctx))
    end

    test "fails on a token response with ok false and no error", ctx do
      assert [{"OAuth2", "No access token received"}] = errors(callback("token_ok_false", ctx))
    end

    test "fails on a token error that is not a string", ctx do
      assert [{"OAuth2", "No access token received"}] =
               errors(callback("token_error_not_string", ctx))
    end

    test "accepts a token response with ok true", ctx do
      assert auth(callback("token_ok_true", ctx)).uid == "T0001:U0001"
    end

    test "rejects a token response with ok false and an access token", ctx do
      assert [{"OAuth2", "No access token received"}] =
               errors(callback("token_ok_false_with_token", ctx))
    end

    test "rejects a token response with nothing but an access token", ctx do
      assert [{"OAuth2", "No access token received"}] = errors(callback("token_only", ctx))
    end

    test "does not use a token response that is not JSON as the token", ctx do
      assert [{"OAuth2", "No access token received"}] = errors(callback("token_not_json", ctx))
    end

    test "does not copy the token error response into the failure", ctx do
      conn = callback("token_http_error", ctx)

      assert [{"OAuth2", "Slack token request failed"}] = errors(conn)
      refute inspect(conn.assigns.ueberauth_failure) =~ "secret"
    end

    test "reports an atom transport error on the token request", ctx do
      assert [{"OAuth2", "timeout"}] = errors(callback("token_timeout", ctx))
    end

    test "reports a transport error that is not an atom", ctx do
      assert [{"OAuth2", "Request to Slack failed"}] = errors(callback("token_tls_error", ctx))
    end

    test "ignores a granted scope that is not a string", ctx do
      assert auth(callback("token_scope_not_string", ctx)).credentials.scopes == []
    end

    test "reports auth.test ok false without an error", ctx do
      assert [{"slack_error", "Slack returned an error"}] =
               errors(callback("auth_ok_false", ctx))
    end

    test "reports the auth.test error code", ctx do
      assert [{"account_inactive", "account_inactive"}] =
               errors(callback("auth_slack_error", ctx))
    end

    test "does not copy an API error response into the failure", ctx do
      conn = callback("auth_http_error", ctx)

      assert [{"OAuth2", "Slack API request failed"}] = errors(conn)
      refute inspect(conn.assigns.ueberauth_failure) =~ "secret"
    end

    test "fails on an API response that is not a map", ctx do
      assert [{"OAuth2", "Unexpected response from Slack"}] =
               errors(callback("auth_not_map", ctx))
    end

    test "fails on an API response with an error status", ctx do
      assert [{"OAuth2", "Unexpected response from Slack"}] =
               errors(callback("auth_status_not_ok", ctx))
    end

    test "reports an API transport error that is not an atom", ctx do
      assert [{"OAuth2", "Request to Slack failed"}] = errors(callback("auth_tls_error", ctx))
    end

    test "fails on a users.info user that is not a map", ctx do
      assert [{"OAuth2", "Unexpected response from Slack"}] =
               errors(callback("user_not_map", ctx))
    end

    test "ignores a users.info profile that is not a map", ctx do
      auth = auth(callback("profile_not_map", ctx))

      assert auth.info.email == nil
      assert auth.info.name == "Egon Spengler"
    end

    test "fails on a users.identity team that is not a map", ctx do
      assert [{"OAuth2", "Unexpected response from Slack"}] =
               errors(callback("identity_team_not_map", ctx))
    end

    test "reports a team.info error", ctx do
      assert [{"missing_scope", _}] = errors(callback("team_slack_error", ctx))
    end

    test "signs in with a custom oauth2_module that only has get_token!", ctx do
      auth = auth(callback("legacy", ctx, oauth2_module: LegacyOAuth))

      assert auth.uid == "T0001:U0001"
    end

    test "turns an OAuth2.Error from get_token! into a fixed message", ctx do
      conn = callback("legacy_error", ctx, oauth2_module: LegacyOAuth)

      assert [{"OAuth2", "Slack token request failed"}] = errors(conn)
      refute inspect(conn.assigns.ueberauth_failure) =~ "secret"
    end

    test "checks a token from get_token! like any other", ctx do
      assert [{"invalid_code", _}] =
               errors(callback("legacy_ok_false", ctx, oauth2_module: LegacyOAuth))
    end

    test "fetches users.info with the users.identity user id", ctx do
      auth = auth(callback("identity_and_users_read", ctx))

      assert auth.uid == "T0002:U0002"
      assert auth.info.email == "egon@example.com"
      assert_called(OAuth2.Client.get(:_, :meck.is(&(&1 =~ "user=U0002")), :_, :_))
    end
  end

  test "cleanup clears all Slack data from the conn", ctx do
    conn = callback("with_team", ctx)

    assert auth(conn).extra.raw_info.team == %{"id" => "T0001", "name" => "Example"}

    for key <- [:slack_auth, :slack_identity, :slack_team, :slack_token, :slack_user] do
      assert conn.private[key] == nil, "#{key} was not cleared"
    end
  end
end
