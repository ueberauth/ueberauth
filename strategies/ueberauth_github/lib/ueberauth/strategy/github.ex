defmodule Ueberauth.Strategy.Github do
  @moduledoc """
  Provides an Ueberauth strategy for authenticating with GitHub.

  ### Setup

  Create an application in Github for you to use.

  Register a new application at: [your github developer page](https://github.com/settings/developers)
  and get the `client_id` and `client_secret`.

  Include the provider in your configuration for Ueberauth;

      config :ueberauth, Ueberauth,
        providers: [
          github: { Ueberauth.Strategy.Github, [] }
        ]

  Then include the configuration for GitHub:

      config :ueberauth, Ueberauth.Strategy.Github.OAuth,
        client_id: System.get_env("GITHUB_CLIENT_ID"),
        client_secret: System.get_env("GITHUB_CLIENT_SECRET")

  If you haven't already, create a pipeline and setup routes for your callback handler

      pipeline :auth do
        Ueberauth.plug "/auth"
      end

      scope "/auth" do
        pipe_through [:browser, :auth]

        get "/:provider/callback", AuthController, :callback
      end

  Create an endpoint for the callback where you will handle the
  `Ueberauth.Auth` struct:

      defmodule MyApp.AuthController do
        use MyApp.Web, :controller

        def callback_phase(%{ assigns: %{ ueberauth_failure: fails } } = conn, _params) do
          # do things with the failure
        end

        def callback_phase(%{ assigns: %{ ueberauth_auth: auth } } = conn, params) do
          # do things with the auth
        end
      end

  You can edit the behaviour of the Strategy by including some options when you
  register your provider.

  To set the `uid_field`:

      config :ueberauth, Ueberauth,
        providers: [
          github: { Ueberauth.Strategy.Github, [uid_field: :email] }
        ]

  Default is `:id`. With `uid_field: :email` the uid is the verified email
  address described under "Email" below, and the callback fails with the
  error key `"missing_email"` when there is none. Email addresses can change, so prefer the default `:id`.

  To set the default 'scopes' (permissions):

      config :ueberauth, Ueberauth,
        providers: [
          github: { Ueberauth.Strategy.Github, [default_scope: "user,public_repo"] }
        ]

  Default is `"user:email"`, which grants read access to the user's email
  addresses so that a verified email can be reported (see "Email" below). Set
  `default_scope: ""` to request only public information; `info.email` is then
  `nil` (or the noreply address with `allow_private_emails: true`).

  ### Allowed scopes

  The `scope` request parameter (`/auth/github?scope=user:email%20gist`) is
  ignored by default, because anyone can put it in a sign-in link and make
  users grant broader access than your app needs. To let requests choose from
  a set of scopes, list them in `allowed_scopes`; a request asking for any
  other scope gets `default_scope`:

      config :ueberauth, Ueberauth,
        providers: [
          github: {Ueberauth.Strategy.Github, [allowed_scopes: ["user:email", "gist"]]}
        ]

  Scopes in the parameter may be separated by spaces or commas
  (`?scope=user:email,gist` works too); an allowed parameter is sent to GitHub
  space-separated, as GitHub documents it.

  `allowed_scopes: :any` accepts any `scope` parameter, as earlier versions
  did. See `Ueberauth.Strategy.Helpers.request_scope/3`.

  ### Email

  `info.email` is only set to an address that GitHub marks as verified in
  `GET /user/emails`, which needs the `user:email` (or `user`) scope. The
  verified primary address is preferred; the public profile email is used only
  when the emails list shows it as verified. Without access to the emails list,
  `info.email` is `nil`, because GitHub does not document that the profile email
  is verified. The full list, with each address's `verified` and `primary`
  flags, is in `extra.raw_info.user["emails"]`.

  With `allow_private_emails: true`, a user without a verified address gets
  GitHub's `id+login@users.noreply.github.com` address instead of `nil`.
  """
  use Ueberauth.Strategy,
    uid_field: :id,
    default_scope: "user:email",
    send_redirect_uri: true,
    oauth2_module: Ueberauth.Strategy.Github.OAuth

  alias Ueberauth.Auth.Info
  alias Ueberauth.Auth.Credentials
  alias Ueberauth.Auth.Extra

  @doc """
  Handles the initial redirect to the github authentication page.

  The requested scope (permissions) is the `default_scope` option. A `scope`
  request parameter, as in `"/auth/github?scope=user%20public_repo%20gist"`, is
  ignored unless the `allowed_scopes` option allows it; see "Allowed scopes"
  in the module documentation.
  """

  def handle_request!(conn) do
    opts =
      []
      |> with_scopes(conn)
      |> with_state_param(conn)
      |> with_redirect_uri(conn)

    module = option(conn, :oauth2_module)
    redirect!(conn, apply(module, :authorize_url!, [opts]))
  end

  @doc """
  Handles the callback from GitHub.

  When there is a failure from Github the failure is included in the
  `ueberauth_failure` struct. Otherwise the information returned from Github is
  returned in the `Ueberauth.Auth` struct.
  """
  def handle_callback!(%Plug.Conn{params: %{"code" => code}} = conn) when is_binary(code) do
    case fetch_token(conn, code) do
      {:ok, %OAuth2.AccessToken{access_token: nil} = token} ->
        set_errors!(conn, [
          error(token.other_params["error"], token.other_params["error_description"])
        ])

      {:ok, token} ->
        conn
        |> fetch_user(token)
        |> require_uid_email()

      :error ->
        set_errors!(conn, [error("OAuth2", "Failed to obtain an access token")])
    end
  end

  @doc false
  def handle_callback!(conn) do
    set_errors!(conn, [error("missing_code", "No code received")])
  end

  @doc """
  Cleans up the private area of the connection used for passing the raw GitHub
  response around during the callback.
  """
  def handle_cleanup!(conn) do
    conn
    |> put_private(:github_user, nil)
    |> put_private(:github_token, nil)
  end

  @doc """
  Fetches the `:uid` field from the GitHub response.

  This defaults to the option `:uid_field` which in-turn defaults to `:id`
  """
  def uid(conn) do
    conn |> option(:uid_field) |> to_string() |> fetch_uid(conn)
  end

  @doc """
  Includes the credentials from the GitHub response.
  """
  def credentials(conn) do
    token = conn.private.github_token
    scope_string = token.other_params["scope"] || ""
    scopes = String.split(scope_string, ",")

    %Credentials{
      token: token.access_token,
      refresh_token: token.refresh_token,
      expires_at: token.expires_at,
      token_type: token.token_type,
      expires: !!token.expires_at,
      scopes: scopes
    }
  end

  @doc """
  Fetches the fields to populate the info section of the `Ueberauth.Auth`
  struct.
  """
  def info(conn) do
    user = conn.private.github_user

    %Info{
      name: user["name"],
      description: user["bio"],
      nickname: user["login"],
      email: email(conn, user),
      location: user["location"],
      image: user["avatar_url"],
      urls: %{
        followers_url: user["followers_url"],
        avatar_url: user["avatar_url"],
        events_url: user["events_url"],
        starred_url: user["starred_url"],
        blog: user["blog"],
        subscriptions_url: user["subscriptions_url"],
        organizations_url: user["organizations_url"],
        gists_url: user["gists_url"],
        following_url: user["following_url"],
        api_url: user["url"],
        html_url: user["html_url"],
        received_events_url: user["received_events_url"],
        repos_url: user["repos_url"]
      }
    }
  end

  @doc """
  Stores the raw information (including the token) obtained from the GitHub
  callback.
  """
  def extra(conn) do
    %Extra{
      raw_info: %{
        token: conn.private.github_token,
        user: conn.private.github_user
      }
    }
  end

  defp fetch_uid("email", conn) do
    email(conn, conn.private.github_user)
  end

  defp fetch_uid(field, conn) do
    conn.private.github_user[field]
  end

  # With uid_field: :email there is no uid without an email, so fail the
  # callback here rather than raise later when the uid is read.
  defp require_uid_email(%Plug.Conn{private: %{github_user: user}} = conn) when is_map(user) do
    if uid_field_email?(conn) and is_nil(email(conn, user)) do
      set_errors!(conn, [error("missing_email", "No verified email address is available")])
    else
      conn
    end
  end

  defp require_uid_email(conn), do: conn

  defp uid_field_email?(conn) do
    conn |> option(:uid_field) |> to_string() == "email"
  end

  defp email(conn, user) do
    allow_private_emails = Keyword.get(options(conn), :allow_private_emails, false)
    maybe_fetch_email(user, allow_private_emails)
  end

  defp maybe_fetch_email(user, allow_private_emails) do
    verified_email(user) || maybe_get_private_email(user, allow_private_emails)
  end

  # Only addresses GitHub marks as verified in /user/emails are trusted. The
  # profile email from /user is not documented to be verified, so it is used
  # only when the emails list confirms it.
  defp verified_email(user) do
    verified = verified_emails(user["emails"])
    primary_email(verified) || profile_email(user["email"], verified)
  end

  defp verified_emails(emails) when is_list(emails) do
    for %{"email" => email, "verified" => true} = entry <- emails, is_binary(email), do: entry
  end

  defp verified_emails(_emails), do: []

  defp primary_email(verified) do
    Enum.find_value(verified, fn entry -> entry["primary"] == true && entry["email"] end)
  end

  defp profile_email(email, verified) when is_binary(email) do
    if Enum.any?(verified, &(&1["email"] == email)), do: email
  end

  defp profile_email(_email, _verified), do: nil

  defp maybe_get_private_email(user, allow_private_emails) do
    if allow_private_emails do
      "#{user["id"]}+#{user["login"]}@users.noreply.github.com"
    end
  end

  defp fetch_token(conn, code) do
    module = option(conn, :oauth2_module)
    {:ok, apply(module, :get_token!, [[code: code]])}
  rescue
    # The error can carry the token endpoint's response headers and body, so
    # it is not copied into the failure.
    OAuth2.Error -> :error
  end

  defp fetch_user(conn, token) do
    conn = put_private(conn, :github_token, token)

    case Ueberauth.Strategy.Github.OAuth.get(token, "/user") do
      {:ok, %OAuth2.Response{status_code: 401, body: _body}} ->
        set_errors!(conn, [error("token", "unauthorized")])

      {:ok, %OAuth2.Response{status_code: status_code, body: user}}
      when status_code in 200..399 and is_map(user) ->
        fetch_emails(conn, token, user)

      {:error, %OAuth2.Error{reason: reason}} ->
        set_errors!(conn, [error("OAuth2", reason)])

      {:error, %OAuth2.Response{body: %{"message" => reason}}} ->
        set_errors!(conn, [error("OAuth2", reason)])

      _other ->
        set_errors!(conn, [error("OAuth2", "unknown error")])
    end
  end

  defp fetch_emails(conn, token, user) do
    case Ueberauth.Strategy.Github.OAuth.get(token, "/user/emails") do
      {:ok, %OAuth2.Response{status_code: status_code, body: emails}}
      when status_code in 200..399 and is_list(emails) ->
        put_private(conn, :github_user, Map.put(user, "emails", emails))

      # Without the user:email scope the request fails; continue without emails.
      {:error, _reason} ->
        put_private(conn, :github_user, user)

      _other ->
        set_errors!(conn, [error("OAuth2", "unexpected response from the emails endpoint")])
    end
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

  defp option(conn, key) do
    Keyword.get(options(conn), key, Keyword.get(default_options(), key))
  end

  # GitHub documents `scope` as space-separated and also accepts commas.
  defp with_scopes(opts, conn) do
    scopes = request_scope_or_default(conn, option(conn, :default_scope), [" ", ","])
    Keyword.put(opts, :scope, scopes)
  end

  defp with_redirect_uri(opts, conn) do
    if option(conn, :send_redirect_uri) do
      opts |> Keyword.put(:redirect_uri, callback_url(conn))
    else
      opts
    end
  end
end
