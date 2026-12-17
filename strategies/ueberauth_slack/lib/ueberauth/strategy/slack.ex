defmodule Ueberauth.Strategy.Slack do
  @moduledoc """
  Implements an ÜeberauthSlack strategy for authentication with slack.com.

  When configuring the strategy in the Üeberauth providers, you can specify some defaults.

  * `uid_field` - What to use as the uid. Default `:team_user`; see "UID" below.
  * `default_scope` - The scope to request by default from slack (permissions). Default "users:read"
  * `allowed_scopes` - Scopes a `scope` request parameter may ask for. Default
    `nil` (the parameter is ignored); see "Allowed scopes" below.
  * `oauth2_module` - The OAuth2 module to use. Default Ueberauth.Strategy.Slack.OAuth.
    A replacement must implement `authorize_url!/1`, and `get_access_token/2` like it
    or `get_token!/2` returning an `OAuth2.AccessToken`.
  * `team` - A Slack team id, such as `"T0001"`. Only members of that team can
    sign in; see "Team" below. Default `nil` (any team).

  ```elixir

  config :ueberauth, Ueberauth,
    providers: [
      slack: { Ueberauth.Strategy.Slack, [default_scope: "users:read,users:write"] }
    ]
  ```

  ### Allowed scopes

  The `scope` request parameter (`/auth/slack?scope=users:read,team:read`) is
  ignored by default, because anyone can put it in a sign-in link and make users
  grant broader access than your app needs. To let requests choose from a set of
  scopes, list them in `allowed_scopes`; a request asking for any other scope
  gets `default_scope`:

  ```elixir
  config :ueberauth, Ueberauth,
    providers: [
      slack: {Ueberauth.Strategy.Slack, [allowed_scopes: ["users:read", "team:read"]]}
    ]
  ```

  Scopes in the parameter may be separated by commas or spaces and are sent to
  Slack comma-separated. `allowed_scopes: :any` accepts any `scope` parameter,
  as earlier versions did. This needs a version of `ueberauth` with
  `Ueberauth.Strategy.Helpers.request_scope/3`; with older versions the
  parameter is always ignored.

  ### Team

  With `team` set, the id is sent to Slack to preselect the workspace, and the
  callback fails with the error key `"invalid_team"` unless the team id Slack
  returns (from `auth.test` or `users.identity`) equals it. Do not rely on Slack
  to enforce the team; this check is what restricts sign-in.

  ### UID

  Slack user ids are only unique within a workspace, so by default the uid is
  the team id and the user id joined by a colon, `"T0001:U0001"`. Both come from
  the same response: `auth.test` (`team_id`, `user_id`) or, when the token only
  has the `identity.basic` scope, `users.identity` (`team.id`, `user.id`). They
  are also available as `extra.raw_info.team_id` and `extra.raw_info.user_id`.

  `uid_field` accepts:

  * `:team_user` (default) - `"<team_id>:<user_id>"`.
  * `:user_id` - the Slack user id alone. Only use it when every user signs in
    to one workspace.
  * `:email` - the profile email. The callback fails with the error key
    `"missing_email"` when Slack returns no email (reading it needs the
    `users:read.email` scope). Not recommended: Slack's `users.info` and
    `users.identity` do not say whether the email is verified.

  Any other value fails the callback with the error key `"invalid_uid_field"`,
  and the callback fails with `"missing_uid"` when Slack returns no team and
  user id. Earlier versions used `:email` by default and accepted any `Info`
  field, such as `:nickname`, which Slack users can change; see the README for
  how to migrate.
  """
  use Ueberauth.Strategy,
    uid_field: :team_user,
    default_scope: "users:read",
    oauth2_module: Ueberauth.Strategy.Slack.OAuth

  alias Ueberauth.Auth.Info
  alias Ueberauth.Auth.Credentials
  alias Ueberauth.Auth.Extra
  alias Ueberauth.Strategy.Helpers
  alias Ueberauth.Strategy.Slack.OAuth

  @uid_fields ["email", "team_user", "user_id"]

  defguardp present?(value) when is_binary(value) and value != ""

  # When handling the request just redirect to Slack
  @doc false
  def handle_request!(conn) do
    scopes = request_scope_or_default(conn, option(conn, :default_scope), [",", " "])
    opts = [scope: scopes]

    opts =
      if conn.params["state"], do: Keyword.put(opts, :state, conn.params["state"]), else: opts

    team = option(conn, :team)
    opts = if team, do: Keyword.put(opts, :team, team), else: opts

    callback_url = callback_url(conn)

    callback_url =
      if String.ends_with?(callback_url, "?"),
        do: String.slice(callback_url, 0..-2//1),
        else: callback_url

    opts =
      opts
      |> Keyword.put(:redirect_uri, callback_url)
      |> Helpers.with_state_param(conn)

    module = option(conn, :oauth2_module)

    redirect!(conn, apply(module, :authorize_url!, [opts]))
  end

  # When handling the callback, if there was no errors we need to
  # make two calls. The first, to fetch the slack auth is so that we can get hold of
  # the user id so we can make a query to fetch the user info.
  # So that it is available later to build the auth struct, we put it in the private section of the conn.
  @doc false
  def handle_callback!(%Plug.Conn{params: %{"code" => code}} = conn) when is_binary(code) do
    module = option(conn, :oauth2_module)
    options = %{options: [client_options: [redirect_uri: get_redirect_uri(conn)]]}

    case fetch_token(module, code, options) do
      {:ok, token} ->
        conn
        |> store_token(token)
        |> fetch_auth(token)
        |> fetch_identity(token)
        |> fetch_user(token)
        |> fetch_team(token)
        |> check_user()

      {:error, {key, message}} ->
        set_errors!(conn, [error(key, message)])
    end
  end

  def handle_callback!(%Plug.Conn{params: %{"code" => _code}} = conn) do
    set_errors!(conn, [error("invalid_code", "Code must be a string")])
  end

  # If we don't match code, then we have an issue
  @doc false
  def handle_callback!(conn) do
    set_errors!(conn, [error("missing_code", "No code received")])
  end

  # We store the token for use later when fetching the slack auth and user and constructing the auth struct.
  @doc false
  defp store_token(conn, token) do
    put_private(conn, :slack_token, token)
  end

  defp fetch_token(module, code, options) do
    if Code.ensure_loaded?(module) and function_exported?(module, :get_access_token, 2) do
      apply(module, :get_access_token, [[code: code], options])
    else
      get_token_with_bang(module, code, options)
    end
  end

  # For custom oauth2_module modules written for earlier versions, which only
  # have get_token!/2.
  defp get_token_with_bang(module, code, options) do
    module |> apply(:get_token!, [[code: code], options]) |> OAuth.check_token()
  rescue
    # The error can carry the token endpoint's response headers and body, so
    # it is not copied into the failure.
    OAuth2.Error -> {:error, {"OAuth2", "Slack token request failed"}}
  end

  # Remove the temporary storage in the conn for our data. Run after the auth struct has been built.
  @doc false
  def handle_cleanup!(conn) do
    conn
    |> put_private(:slack_auth, nil)
    |> put_private(:slack_identity, nil)
    |> put_private(:slack_user, nil)
    |> put_private(:slack_team, nil)
    |> put_private(:slack_token, nil)
  end

  @doc false
  def uid(conn) do
    conn |> uid_field() |> fetch_uid(conn)
  end

  @doc false
  def credentials(conn) do
    token = conn.private.slack_token
    auth = conn.private[:slack_auth]
    identity = conn.private[:slack_identity]
    user = conn.private[:slack_user]

    %Credentials{
      token: token.access_token,
      refresh_token: token.refresh_token,
      expires_at: token.expires_at,
      token_type: token.token_type,
      expires: !!token.expires_at,
      scopes: token_scopes(token),
      other:
        Map.merge(
          %{
            user: get_in(auth, ["user"]),
            user_id: conn |> slack_ids() |> elem(1),
            team: get_in(auth, ["team"]) || get_in(identity, ["team", "name"]),
            team_id: conn |> slack_ids() |> elem(0),
            team_domain: get_in(identity, ["team", "domain"]),
            team_url: get_in(auth, ["url"])
          },
          user_credentials(user)
        )
    }
  end

  @doc false
  def info(conn) do
    user = conn.private[:slack_user]
    auth = conn.private[:slack_auth]
    identity = conn.private[:slack_identity]

    profile = map_at(user, "profile") || map_at(identity, "user") || %{}

    image_urls =
      profile
      |> Map.keys()
      |> Enum.filter(&(&1 =~ ~r/^image_/))
      |> Enum.into(%{}, &{&1, profile[&1]})

    team_image_urls =
      (identity || %{})
      |> Map.get("team", %{})
      |> Enum.filter(fn {key, _value} -> key =~ ~r/^image_/ end)
      |> Enum.into(%{}, fn {key, value} -> {"team_#{key}", value} end)

    %Info{
      name: name_from_user(user) || get_in(identity, ["user", "name"]),
      nickname: get_in(user, ["name"]),
      email: get_in(profile, ["email"]),
      image: get_in(profile, ["image_48"]),
      urls:
        image_urls
        |> Map.merge(team_image_urls)
        |> Map.merge(%{
          team_url: get_in(auth, ["url"])
        })
    }
  end

  @doc false
  def extra(conn) do
    %Extra{
      raw_info: %{
        auth: conn.private[:slack_auth],
        identity: conn.private[:slack_identity],
        token: conn.private[:slack_token],
        user: conn.private[:slack_user],
        team: conn.private[:slack_team],
        team_id: conn |> slack_ids() |> elem(0),
        user_id: conn |> slack_ids() |> elem(1)
      }
    }
  end

  defp fetch_uid("team_user", conn), do: conn |> slack_ids() |> team_user_uid()
  defp fetch_uid("user_id", conn), do: conn |> slack_ids() |> elem(1)
  defp fetch_uid("email", conn), do: info(conn).email
  defp fetch_uid(_field, _conn), do: nil

  defp team_user_uid({team_id, user_id}) when present?(team_id) and present?(user_id),
    do: team_id <> ":" <> user_id

  defp team_user_uid(_ids), do: nil

  # The team and user ids, both from auth.test or both from users.identity, so a
  # uid never combines ids from two different responses.
  defp slack_ids(conn) do
    auth_ids(conn.private[:slack_auth]) || identity_ids(conn.private[:slack_identity]) ||
      {nil, nil}
  end

  defp auth_ids(%{"team_id" => team_id, "user_id" => user_id})
       when present?(team_id) and present?(user_id),
       do: {team_id, user_id}

  defp auth_ids(_auth), do: nil

  defp identity_ids(%{"team" => %{"id" => team_id}, "user" => %{"id" => user_id}})
       when present?(team_id) and present?(user_id),
       do: {team_id, user_id}

  defp identity_ids(_identity), do: nil

  defp check_user(%Plug.Conn{assigns: %{ueberauth_failure: _failure}} = conn), do: conn

  defp check_user(conn) do
    cond do
      uid_field(conn) not in @uid_fields ->
        set_errors!(conn, [
          error("invalid_uid_field", "uid_field must be :team_user, :user_id or :email")
        ])

      not team_allowed?(option(conn, :team), conn |> slack_ids() |> elem(0)) ->
        set_errors!(conn, [
          error("invalid_team", "The account does not belong to the allowed Slack team")
        ])

      uid_field(conn) == "email" and not present?(info(conn).email) ->
        set_errors!(conn, [error("missing_email", "Slack returned no email address")])

      is_nil(uid(conn)) ->
        set_errors!(conn, [error("missing_uid", "Slack returned no team and user id")])

      true ->
        conn
    end
  end

  defp team_allowed?(nil, _team_id), do: true
  defp team_allowed?(team, team_id), do: team_id == team

  defp uid_field(conn), do: conn |> option(:uid_field) |> to_string()

  defp user_credentials(nil), do: %{}

  defp user_credentials(user) do
    %{
      has_2fa: user["has_2fa"],
      is_admin: user["is_admin"],
      is_owner: user["is_owner"],
      is_primary_owner: user["is_primary_owner"],
      is_restricted: user["is_restricted"],
      is_ultra_restricted: user["is_ultra_restricted"]
    }
  end

  # auth.test gives the team and user ids needed for users.info.
  defp fetch_auth(conn, token) do
    case api_get(token, "/auth.test") do
      {:ok, auth} -> put_private(conn, :slack_auth, auth)
      {:error, error} -> auth_test_failed(conn, token, error)
    end
  end

  # A token with only the identity.basic scope may fail auth.test but still
  # succeed at users.identity, which then reports an invalid token.
  defp auth_test_failed(conn, token, %{message_key: "invalid_auth"} = error) do
    if "identity.basic" in token_scopes(token), do: conn, else: set_errors!(conn, [error])
  end

  defp auth_test_failed(conn, _token, error), do: set_errors!(conn, [error])

  defp fetch_identity(%Plug.Conn{assigns: %{ueberauth_failure: _fails}} = conn, _token), do: conn

  defp fetch_identity(conn, token) do
    if "identity.basic" in token_scopes(token) do
      result = api_get(token, "/users.identity")
      put_response(conn, :slack_identity, result, &identity_body/1)
    else
      conn
    end
  end

  defp fetch_user(%Plug.Conn{assigns: %{ueberauth_failure: _fails}} = conn, _token), do: conn

  defp fetch_user(conn, token) do
    {_team_id, user_id} = slack_ids(conn)

    if "users:read" in token_scopes(token) and user_id do
      result = api_get(token, "/users.info", %{user: user_id})
      put_response(conn, :slack_user, result, & &1["user"])
    else
      conn
    end
  end

  defp fetch_team(%Plug.Conn{assigns: %{ueberauth_failure: _fails}} = conn, _token), do: conn

  defp fetch_team(conn, token) do
    if "team:read" in token_scopes(token) do
      result = api_get(token, "/team.info")
      put_response(conn, :slack_team, result, & &1["team"])
    else
      conn
    end
  end

  defp identity_body(%{"team" => %{}, "user" => %{}} = identity), do: identity
  defp identity_body(_identity), do: nil

  # Stores the part of a successful response picked by `fun`, which must be a map.
  defp put_response(conn, key, {:ok, body}, fun) do
    case fun.(body) do
      %{} = value -> put_private(conn, key, value)
      _other -> set_errors!(conn, [unexpected_response()])
    end
  end

  defp put_response(conn, _key, {:error, error}, _fun), do: set_errors!(conn, [error])

  # Calls a Slack Web API method. Slack reports most errors with HTTP 200 and
  # "ok": false. Failures carry fixed messages, never response bodies or headers.
  defp api_get(token, method, params \\ %{}) do
    case OAuth.get(token, method, params) do
      {:ok, %OAuth2.Response{status_code: status, body: %{"ok" => true} = body}}
      when status in 200..399 ->
        {:ok, body}

      {:ok, %OAuth2.Response{status_code: status, body: %{} = body}} when status in 200..399 ->
        {:error, slack_error(body)}

      {:error, %OAuth2.Response{status_code: 401}} ->
        {:error, error("token", "unauthorized")}

      {:error, %OAuth2.Response{}} ->
        {:error, error("OAuth2", "Slack API request failed")}

      {:error, %OAuth2.Error{reason: reason}} ->
        {:error, error("OAuth2", OAuth.reason_message(reason))}

      _other ->
        {:error, unexpected_response()}
    end
  end

  defp slack_error(%{"error" => code}) when present?(code), do: error(code, code)
  defp slack_error(_body), do: error("slack_error", "Slack returned an error")

  defp unexpected_response, do: error("OAuth2", "Unexpected response from Slack")

  defp token_scopes(token) do
    case token.other_params["scope"] do
      scope when is_binary(scope) -> String.split(scope, ",")
      _scope -> []
    end
  end

  # Fetch the name to use. We try to start with the most specific name avaialble and
  # fallback to the least.
  defp name_from_user(nil), do: nil

  defp name_from_user(user) do
    profile = map_at(user, "profile") || %{}

    [
      profile["real_name_normalized"],
      profile["real_name"],
      user["real_name"],
      user["name"]
    ]
    |> Enum.reject(&(&1 == "" || &1 == nil))
    |> List.first()
  end

  # Ueberauth.Strategy.Helpers.request_scope/3 is not in ueberauth 0.11. With
  # that core the scope request param is ignored and the default is used.
  defp request_scope_or_default(conn, default, separator) do
    helpers = Ueberauth.Strategy.Helpers

    if Code.ensure_loaded?(helpers) and function_exported?(helpers, :request_scope, 3) do
      helpers.request_scope(conn, default, separator)
    else
      default
    end
  end

  defp map_at(%{} = map, key) do
    case map do
      %{^key => %{} = value} -> value
      _map -> nil
    end
  end

  defp map_at(_map, _key), do: nil

  defp option(conn, key) do
    Keyword.get(options(conn), key, Keyword.get(default_options(), key))
  end

  defp get_redirect_uri(%Plug.Conn{} = conn) do
    config = Application.get_env(:ueberauth, Ueberauth)
    redirect_uri = Keyword.get(config, :redirect_uri)

    if is_nil(redirect_uri) do
      callback_url(conn)
    else
      redirect_uri
    end
  end
end
