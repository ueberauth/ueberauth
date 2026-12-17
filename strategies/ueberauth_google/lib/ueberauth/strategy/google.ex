defmodule Ueberauth.Strategy.Google do
  @moduledoc """
  Google Strategy for Überauth.

  ## Options

    * `:default_scope` - the scopes to request, separated by spaces. Defaults
      to `"email"`.

    * `:allowed_scopes` - the `scope` request parameter
      (`/auth/google?scope=email%20profile`) is ignored by default, because
      anyone can put it in a sign-in link. Set a list such as
      `["email", "profile"]` to accept a parameter whose scopes are all in the
      list (any other request gets `:default_scope`), or `:any` to accept any
      value, as earlier versions did. See
      `Ueberauth.Strategy.Helpers.request_scope/3`.

    * `:hd` - restricts sign-in to a Google Workspace hosted domain, such as
      `"example.com"`. The value is sent to Google as a hint and is enforced at
      the callback: the callback fails with the `"invalid_hd"` error unless the
      userinfo `hd` claim equals it exactly (the comparison is case-sensitive).
      Use `"*"` to allow any Workspace account (any non-empty `hd` claim).
      Defaults to `nil`, which allows any Google account; only `nil` disables
      the check.

    * `:allow_unverified_email` - by default `info.email` is `nil` unless
      Google reports the address as verified (`email_verified`). Verified only
      means the user controlled the address when Google checked it; Google warns
      the address may not be unique to an account and could change over time, so key
      accounts on the uid (Google's `sub` claim, the default `:uid_field`)
      rather than on the email. Set to `true` to always report the address,
      for example when you only display it. The same check applies to the uid
      when `uid_field: :email` is set: the callback fails with the
      `"missing_email"` error if there is no address that passes it.
      `extra.raw_info.user` always holds the full userinfo response, including
      `email_verified`. Defaults to `false`.
  """

  use Ueberauth.Strategy,
    allow_unverified_email: false,
    uid_field: :sub,
    default_scope: "email",
    hd: nil,
    userinfo_endpoint: "https://www.googleapis.com/oauth2/v3/userinfo"

  alias Ueberauth.Auth.Info
  alias Ueberauth.Auth.Credentials
  alias Ueberauth.Auth.Extra

  @doc """
  Handles initial request for Google authentication.
  """
  def handle_request!(conn) do
    scopes = request_scope_or_default(conn, option(conn, :default_scope), " ")
    redirect_to_authorize_url(conn, scopes)
  end

  @doc """
  Handles the callback from Google.
  """
  def handle_callback!(%Plug.Conn{params: %{"code" => code}} = conn) when is_binary(code) do
    params = [code: code]
    opts = oauth_client_options_from_conn(conn)

    case Ueberauth.Strategy.Google.OAuth.get_access_token(params, opts) do
      {:ok, token} ->
        fetch_user(conn, token)

      {:error, {error_code, error_description}} ->
        set_errors!(conn, [error(error_code, error_description)])
    end
  end

  def handle_callback!(%Plug.Conn{params: %{"code" => _code}} = conn) do
    set_errors!(conn, [error("invalid_code", "Code must be a string")])
  end

  def handle_callback!(conn) do
    set_errors!(conn, [error("missing_code", "No code received")])
  end

  @doc false
  def handle_cleanup!(conn) do
    conn
    |> put_private(:google_user, nil)
    |> put_private(:google_token, nil)
  end

  @doc """
  Fetches the uid field from the response.

  With `uid_field: :email` the uid is the email address only if it passes
  the same verification check as `info.email` (see `:allow_unverified_email`);
  otherwise the callback fails with the `"missing_email"` error.
  """
  def uid(conn) do
    user = conn.private.google_user

    case uid_field(conn) do
      "email" -> email(conn, user)
      uid_field -> user[uid_field]
    end
  end

  @doc """
  Includes the credentials from the google response.
  """
  def credentials(conn) do
    token = conn.private.google_token
    scope_string = token.other_params["scope"] || ""
    scopes = String.split(scope_string, " ")

    %Credentials{
      expires: !!token.expires_at,
      expires_at: token.expires_at,
      scopes: scopes,
      token_type: Map.get(token, :token_type),
      refresh_token: token.refresh_token,
      token: token.access_token
    }
  end

  @doc """
  Fetches the fields to populate the info section of the `Ueberauth.Auth` struct.
  """
  def info(conn) do
    user = conn.private.google_user

    %Info{
      email: email(conn, user),
      first_name: user["given_name"],
      image: user["picture"],
      last_name: user["family_name"],
      name: user["name"],
      birthday: user["birthday"],
      urls: %{
        profile: user["profile"],
        website: user["hd"]
      }
    }
  end

  @doc """
  Stores the raw information (including the token) obtained from the google callback.
  """
  def extra(conn) do
    %Extra{
      raw_info: %{
        token: conn.private.google_token,
        user: conn.private.google_user
      }
    }
  end

  defp fetch_user(conn, token) do
    conn = put_private(conn, :google_token, token)

    # userinfo_endpoint from https://accounts.google.com/.well-known/openid-configuration
    # the userinfo_endpoint may be overridden in options when necessary.
    resp = Ueberauth.Strategy.Google.OAuth.get(token, get_userinfo_endpoint(conn))

    case resp do
      {:ok, %OAuth2.Response{status_code: status_code, body: user}}
      when status_code in 200..399 and is_map(user) ->
        put_user(conn, user)

      {_, %OAuth2.Response{status_code: 401}} ->
        set_errors!(conn, [error("token", "unauthorized")])

      {:error, %OAuth2.Response{status_code: status_code}} ->
        set_errors!(conn, [error("OAuth2", status_code)])

      {:error, %OAuth2.Error{reason: reason}} ->
        set_errors!(conn, [error("OAuth2", reason)])

      _ ->
        set_errors!(conn, [error("OAuth2", "Unexpected userinfo response")])
    end
  end

  defp redirect_to_authorize_url(conn, scopes) do
    params =
      [scope: scopes]
      |> with_optional(:hd, conn)
      |> with_optional(:prompt, conn)
      |> with_optional(:access_type, conn)
      |> with_optional(:login_hint, conn)
      |> with_optional(:include_granted_scopes, conn)
      |> with_param(:access_type, conn)
      |> with_param(:prompt, conn)
      |> with_param(:login_hint, conn)
      |> with_param(:hl, conn)
      |> with_state_param(conn)

    opts = oauth_client_options_from_conn(conn)
    redirect!(conn, Ueberauth.Strategy.Google.OAuth.authorize_url!(params, opts))
  end

  defp email(conn, user) do
    if option(conn, :allow_unverified_email) == true or email_verified?(user["email_verified"]) do
      user["email"]
    end
  end

  # Google returns a boolean; accept the string form defensively.
  defp email_verified?(true), do: true
  defp email_verified?("true"), do: true
  defp email_verified?(_), do: false

  defp put_user(conn, user) do
    cond do
      not hosted_domain_allowed?(option(conn, :hd), user["hd"]) ->
        set_errors!(conn, [error("invalid_hd", "The account does not belong to the allowed hosted domain")])

      uid_field(conn) == "email" and is_nil(email(conn, user)) ->
        set_errors!(conn, [error("missing_email", "Google returned no verified email address to use as the uid")])

      true ->
        put_private(conn, :google_user, user)
    end
  end

  defp uid_field(conn), do: conn |> option(:uid_field) |> to_string()

  # `hd` is only a hint to Google's account chooser, so the claim in the
  # userinfo response must be checked. "*" allows any Google Workspace account.
  defp hosted_domain_allowed?(nil, _claim), do: true
  defp hosted_domain_allowed?("*", claim), do: is_binary(claim) and claim != ""
  defp hosted_domain_allowed?(expected, claim), do: claim == expected

  defp get_userinfo_endpoint(conn) do
    case option(conn, :userinfo_endpoint) do
      {:system, varname, default} ->
        System.get_env(varname) || default

      {:system, varname} ->
        System.get_env(varname) || Keyword.get(default_options(), :userinfo_endpoint)

      other ->
        other
    end
  end

  # Only string values are forwarded; others (such as `?hl[]=x`) are ignored.
  defp with_param(opts, key, conn) do
    case conn.params[to_string(key)] do
      value when is_binary(value) -> Keyword.put(opts, key, value)
      _ -> opts
    end
  end

  defp with_optional(opts, key, conn) do
    if option(conn, key), do: Keyword.put(opts, key, option(conn, key)), else: opts
  end

  defp oauth_client_options_from_conn(conn) do
    base_options = [redirect_uri: callback_url(conn)]
    request_options = conn.private[:ueberauth_request_options].options

    case {request_options[:client_id], request_options[:client_secret]} do
      {nil, _} -> base_options
      {_, nil} -> base_options
      {id, secret} -> [client_id: id, client_secret: secret] ++ base_options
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
end
