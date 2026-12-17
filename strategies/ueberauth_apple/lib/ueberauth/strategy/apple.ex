defmodule Ueberauth.Strategy.Apple do
  @moduledoc """
  Implementation of an Ueberauth Strategy for "Sign In with Apple".

  ## Configuration

  This provider supports the following configuration:

    * **Callback URL**: (Required) The URI to which the authorization redirects. It must include a
      domain name and can’t be an IP address or localhost. Apple will check the provided URL against
      the domains and redirect URIs configured in your Service ID. Defaults to
      `[...]/auth/:provider/callback` according to the configured provider name.

    * **Response mode**: How Apple sends the authorization response to the callback. Set
      `response_mode: "form_post"` and `callback_methods: ["POST"]`, and route `POST` requests to
      the callback path. This strategy always requests an `id_token` (`response_type` is
      `"code id_token"`), and Apple then requires `"fragment"` or `"form_post"`; a fragment never
      reaches the server, so only `"form_post"` works. Apple also requires `"form_post"` when any
      scopes are requested, so it is always sent then. When no scopes are requested, no
      `response_mode` is sent unless you configure one: there is no working default.

      With `"form_post"`, the authorization `code` and `id_token` arrive in the request body rather
      than the callback URL, where access logs, request logs, browser history and `Referer` headers
      could record them. We also recommend adding `"id_token"`, `"code"` and `"user"` to Phoenix's
      `:filter_parameters`.

    * **Scopes**: The amount of user information requested from Apple. Valid values are `name` and
      `email`, with multiple values separated by spaces. You can request one, both, or none.
      Defaults to no scopes (`""`).

    * **Allowed scopes**: The `scope` request parameter (`/auth/apple?scope=email`) is ignored by
      default, because anyone can put it in a sign-in link. Set `allowed_scopes: ["name", "email"]`
      to accept a parameter whose scopes are all in the list, or `allowed_scopes: :any` to accept
      any value (the behaviour before this option existed). See
      `Ueberauth.Strategy.Helpers.request_scope/3`.

    * **Allow unverified email**: By default `info.email` is `nil` unless the ID token's
      `email_verified` claim is `true` (Apple sends a boolean or the string `"true"`). Apple may not
      verify addresses of Sign in with Apple at Work & School users, so apps that look up or link
      accounts by email could otherwise be given an address the user does not control. Set
      `allow_unverified_email: true` to always report the address, for example when you only
      display it. `extra.raw_info.user` always holds the `email` and `email_verified` claims.
      Defaults to `false`.

    * **UID field**: The user field used as `uid`. Defaults to `:uid` (the ID token's `sub`
      claim), which Apple recommends for identifying users. With `uid_field: :email`, sign-in fails
      with the `"missing_email"` error unless the ID token carries an email address that `info.email`
      would report: one Apple verified, or any address when `allow_unverified_email` is `true`. A
      token without an email address always fails.

  """
  use Ueberauth.Strategy, allow_unverified_email: false, default_scope: "", uid_field: :uid

  alias Ueberauth.Auth.Info
  alias Ueberauth.Auth.Credentials
  alias Ueberauth.Auth.Extra
  alias Ueberauth.Strategy.Apple.OAuth
  alias Ueberauth.Strategy.Apple.Token

  #
  # Request Phase
  #

  @doc """
  Handles initial request for Apple authentication.
  """
  @impl Ueberauth.Strategy
  @spec handle_request!(Plug.Conn.t()) :: Plug.Conn.t()
  def handle_request!(conn) do
    params =
      [response_type: "code id_token"]
      |> with_scopes_and_response_mode(conn)
      |> with_ueberauth_state_as_nonce(conn)

    opts = oauth_client_options_from_conn(conn)

    conn
    |> modify_ueberauth_state_cookie(params)
    |> redirect!(OAuth.authorize_url!(params, opts))
  end

  # If the response_mode is "form_post", then the state cookie must use SameSite=None and Secure;
  @spec modify_ueberauth_state_cookie(Plug.Conn.t(), keyword) :: Plug.Conn.t()
  defp modify_ueberauth_state_cookie(conn, params) do
    if Keyword.get(params, :response_mode) == "form_post" do
      cookie_name = ueberauth_state_cookie_name(conn)
      state_cookie = conn.resp_cookies[cookie_name]
      modified_cookie = Map.merge(state_cookie, %{same_site: "None", secure: true})

      %{conn | resp_cookies: Map.put(conn.resp_cookies, cookie_name, modified_cookie)}
    else
      conn
    end
  end

  # Ueberauth 0.12 names the state cookie per provider; older versions share one name.
  @spec ueberauth_state_cookie_name(Plug.Conn.t()) :: String.t()
  defp ueberauth_state_cookie_name(conn) do
    helpers = Ueberauth.Strategy.Helpers

    if Code.ensure_loaded?(helpers) and function_exported?(helpers, :state_cookie_name, 1) do
      helpers.state_cookie_name(conn)
    else
      "ueberauth.state_param"
    end
  end

  @spec with_ueberauth_state_as_nonce(keyword, Plug.Conn.t()) :: keyword
  defp with_ueberauth_state_as_nonce(params, conn) do
    if ueberauth_state = conn.private[:ueberauth_state_param] do
      params
      |> Keyword.put(:nonce, ueberauth_state)
      |> Keyword.put(:state, ueberauth_state)
    else
      params
    end
  end

  #
  # Callback Phase
  #

  @doc """
  Handles the callback from Apple.
  """
  @impl Ueberauth.Strategy
  @spec handle_callback!(Plug.Conn.t()) :: Plug.Conn.t()
  def handle_callback!(%Plug.Conn{params: %{"code" => code, "id_token" => token} = params} = conn)
      when is_binary(code) and is_binary(token) do
    opts =
      conn
      |> oauth_client_options_from_conn()
      |> with_optional(:public_keys, conn)
      |> with_client_id()

    with {:ok, nonce} <- expected_nonce(params),
         {:ok, token_payload} <- Token.payload(token, Keyword.put(opts, :nonce, nonce)),
         user <- Map.merge(extract_user(params), extract_email_and_uid(token_payload)),
         :ok <- validate_uid_email(conn, user),
         {:ok, access_token} <- OAuth.get_access_token([code: code], opts),
         :ok <- verify_exchanged_id_token(access_token, token_payload, nonce, opts) do
      conn
      |> put_private(:apple_token, access_token)
      |> put_private(:apple_user, user)
    else
      {:error, {error_code, error_description}}
      when is_binary(error_code) and is_binary(error_description) ->
        set_errors!(conn, [error(error_code, error_description)])

      {:error, reason} when is_atom(reason) ->
        set_errors!(conn, [error(to_string(reason), "Error while reading authentication token")])

      {:error, _reason} ->
        set_errors!(conn, [error("invalid_token", "Error while reading authentication token")])
    end
  end

  def handle_callback!(%Plug.Conn{params: %{"code" => _code, "id_token" => _token}} = conn) do
    set_errors!(conn, [error("invalid_request", "Invalid code or id_token received")])
  end

  def handle_callback!(%Plug.Conn{params: %{"error" => error}} = conn) do
    set_errors!(conn, [error(error_code(error), "Sign in with Apple returned an error")])
  end

  def handle_callback!(conn) do
    set_errors!(conn, [error("missing_code", "No code received")])
  end

  # The `error` param arrives through the browser, so only pass through values shaped like an
  # OAuth error code (such as `user_cancelled_authorize`).
  @spec error_code(term) :: String.t()
  defp error_code(error) when is_binary(error) do
    if Regex.match?(~r/\A[a-z_]+\z/, error), do: error, else: "auth_failed"
  end

  defp error_code(_error), do: "auth_failed"

  # The request phase sends the Ueberauth state as the token nonce. Ueberauth >= 0.11 checks the
  # `state` param against the signed state cookie before calling this strategy (and removes the
  # cookie), so the param is the verified value to compare against the token's `nonce` claim.
  # Older core versions store the cookie unsigned, so a client could choose both values there.
  @spec expected_nonce(map) :: {:ok, String.t()} | {:error, {String.t(), String.t()}}
  defp expected_nonce(%{"state" => state}) when is_binary(state) and state != "", do: {:ok, state}

  defp expected_nonce(_params) do
    {:error, {"missing_nonce", "No state was received to check the authentication token nonce"}}
  end

  # The callback's id_token travels through the browser. The id_token returned by the code exchange
  # is bound to the code and the client secret, so require it to identify the same user. It is
  # verified without requiring a nonce (it may not carry one), but a nonce it does carry must match.
  @spec verify_exchanged_id_token(OAuth2.AccessToken.t(), map, String.t(), keyword) ::
          :ok | {:error, term}
  defp verify_exchanged_id_token(
         %OAuth2.AccessToken{other_params: %{"id_token" => id_token}},
         callback_payload,
         nonce,
         opts
       )
       when is_binary(id_token) do
    with {:ok, exchanged_payload} <- Token.payload(id_token, opts),
         :ok <- validate_same_subject(exchanged_payload, callback_payload) do
      validate_exchanged_nonce(exchanged_payload, nonce)
    end
  end

  defp verify_exchanged_id_token(_access_token, _callback_payload, _nonce, _opts) do
    {:error, {"missing_id_token", "No id_token was received from the token endpoint"}}
  end

  # With `uid_field: :email` the uid would be the email address, so require one that `info/1`
  # reports. A missing address fails even with `allow_unverified_email`.
  @spec validate_uid_email(Plug.Conn.t(), map) :: :ok | {:error, {String.t(), String.t()}}
  defp validate_uid_email(conn, user) do
    if uid_field(conn) == "email" and is_nil(email(conn, user)) do
      {:error, {"missing_email", "Apple returned no usable email address to use as the uid"}}
    else
      :ok
    end
  end

  @spec validate_same_subject(map, map) :: :ok | {:error, {String.t(), String.t()}}
  defp validate_same_subject(%{"sub" => sub}, %{"sub" => sub}) when is_binary(sub), do: :ok

  defp validate_same_subject(_exchanged_payload, _callback_payload) do
    {:error, {"id_token_mismatch", "The id_token from the token endpoint is for another user"}}
  end

  @spec validate_exchanged_nonce(map, String.t()) :: :ok | {:error, :invalid_nonce}
  defp validate_exchanged_nonce(%{"nonce" => nonce}, nonce), do: :ok
  defp validate_exchanged_nonce(%{"nonce" => _other_nonce}, _nonce), do: {:error, :invalid_nonce}
  defp validate_exchanged_nonce(_exchanged_payload, _nonce), do: :ok

  # Only the first login callback has user information; subsequent callbacks do not.
  # The `user` parameter is sent unsigned through the browser, so only extract the
  # user's name from it; verified identity fields (`uid`, `email`) must come solely
  # from the signed `id_token`.
  @spec extract_user(map) :: map
  defp extract_user(%{"user" => user}) when is_binary(user) do
    with {:ok, %{"name" => name}} when is_map(name) <- Ueberauth.json_library().decode(user),
         name when map_size(name) > 0 <- Map.take(name, ["firstName", "middleName", "lastName"]) do
      %{"name" => name}
    else
      _ -> %{}
    end
  end

  defp extract_user(_params), do: %{}

  # Apple does not always send the email address. `email_verified` is kept so that `info/1` can
  # tell whether Apple verified the address.
  @spec extract_email_and_uid(map) :: map
  defp extract_email_and_uid(%{"sub" => uid} = claims) do
    claims
    |> Map.take(["email", "email_verified"])
    |> Map.put("uid", uid)
  end

  #
  # Other Callbacks
  #

  @doc false
  @impl Ueberauth.Strategy
  @spec handle_cleanup!(Plug.Conn.t()) :: Plug.Conn.t()
  def handle_cleanup!(conn) do
    conn
    |> put_private(:apple_user, nil)
    |> put_private(:apple_token, nil)
  end

  @doc """
  Fetches the uid field from the response.
  """
  @impl Ueberauth.Strategy
  @spec uid(Plug.Conn.t()) :: binary | nil
  def uid(conn) do
    conn.private.apple_user[uid_field(conn)]
  end

  @doc """
  Includes the credentials from the Apple response.

  Apple does not report which scopes the user granted, so `scopes` lists the configured
  `default_scope`, even when an allowed `scope` request parameter asked for other scopes. It is
  not taken from the callback params, which the browser controls.
  """
  @impl Ueberauth.Strategy
  @spec credentials(Plug.Conn.t()) :: Ueberauth.Auth.Credentials.t()
  def credentials(conn) do
    token = conn.private.apple_token
    scopes = conn |> option(:default_scope) |> String.split(" ", trim: true)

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

  `email` is `nil` unless Apple verified the address (the ID token's `email_verified` claim), or
  the `allow_unverified_email` option is `true`.
  """
  @impl Ueberauth.Strategy
  @spec info(Plug.Conn.t()) :: Ueberauth.Auth.Info.t()
  def info(conn) do
    user = conn.private.apple_user
    name = user["name"]

    %Info{
      email: email(conn, user),
      first_name: name && name["firstName"],
      last_name: name && name["lastName"]
    }
  end

  @doc """
  Stores the raw information (including the token) obtained from the google callback.
  """
  @impl Ueberauth.Strategy
  @spec extra(Plug.Conn.t()) :: Ueberauth.Auth.Extra.t()
  def extra(conn) do
    %Extra{
      raw_info: %{
        token: conn.private.apple_token,
        user: conn.private.apple_user
      }
    }
  end

  defp email(conn, user) do
    if option(conn, :allow_unverified_email) == true or email_verified?(user["email_verified"]) do
      user["email"]
    end
  end

  defp uid_field(conn), do: conn |> option(:uid_field) |> to_string()

  # Apple documents `email_verified` as either a boolean or the string "true" / "false".
  defp email_verified?(true), do: true
  defp email_verified?("true"), do: true
  defp email_verified?(_), do: false

  #
  # Configuration Helpers
  #

  # From Apple documentation:
  #
  # response_mode
  #   The type of response mode expected. Valid values are query, fragment, and form_post. If you
  #   requested any scopes, the value must be form_post.
  #
  defp with_scopes_and_response_mode(opts, conn) do
    scopes = request_scope_or_default(conn, option(conn, :default_scope), " ")

    if scopes != "" do
      Keyword.merge(opts, response_mode: "form_post", scope: scopes)
    else
      with_optional(opts, :response_mode, conn)
    end
  end

  # Temporary: use OAuth client configuration to get client_id.
  # This is done for backwards compatibility with existing configuration.
  defp with_client_id(opts) do
    client_id = OAuth.client(opts) |> Map.get(:client_id)
    Keyword.put(opts, :client_id, client_id)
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
