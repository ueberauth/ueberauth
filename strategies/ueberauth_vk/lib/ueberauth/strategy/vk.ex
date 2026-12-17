defmodule Ueberauth.Strategy.VK do
  @moduledoc """
  VK Strategy for Überauth.

  ### Setup

  Create an VK application for you to use.

  Register a new application at: [VK devs](https://vk.com/dev) and get the `client_id` and `client_secret`.

  Include the provider in your configuration for Ueberauth

      config :ueberauth, Ueberauth,
        providers: [
          vk: { Ueberauth.Strategy.VK, [] }
        ]

  Then include the configuration for github.

      config :ueberauth, Ueberauth.Strategy.VK.OAuth,
        client_id: System.get_env("VK_CLIENT_ID"),
        client_secret: System.get_env("VK_CLIENT_SECRET"),

  If you haven't already, create a pipeline and setup routes for your callback handler

      pipeline :auth do
        Ueberauth.plug "/auth"
      end
      scope "/auth" do
        pipe_through [:browser, :auth]
        get "/:provider/callback", AuthController, :callback
      end

  Create an endpoint for the callback where you will handle the `Ueberauth.Auth` struct

      defmodule MyApp.AuthController do
        use MyApp.Web, :controller

        def callback_phase(%{ assigns: %{ ueberauth_failure: fails } } = conn, _params) do
          # do things with the failure
        end
        def callback_phase(%{ assigns: %{ ueberauth_auth: auth } } = conn, params) do
          # do things with the auth
        end
      end

  You can edit the behaviour of the Strategy by including some options when you register your provider.

  You can customize [multiple fields](https://vk.com/dev/auth_sites), such as `default_scope`, `default_display`, `default_state`, `profile_fields`, `uid_field`

    * `:allow_unverified_email` - by default `info.email` is `nil`. VK sends the
      email address (with the `email` scope) in the token response, and does not
      document whether it has been verified, so the strategy does not report it.
      Set to `true` to report it anyway, for example when you only display it.
      The address is always available in `extra.raw_info.token.other_params`.
    * `:allowed_scopes` - the `scope` request parameter is ignored by default,
      because anyone can put it in a sign-in link, even when
      `:allowed_request_params` lists `:scope`; `:default_scope` is requested
      instead. Set `:allowed_scopes` to a list such as `["email", "friends"]` to
      accept a comma-separated parameter whose scopes are all in the list, or to
      `:any` to accept any value, as earlier versions did. See
      `Ueberauth.Strategy.Helpers.request_scope/3`. With ueberauth 0.11, which
      does not have that function, the parameter is always ignored.
    * `:api_version` - the VK API version (`v`) used to call `users.get`.
      Defaults to `"5.124"`. Set it to a newer version when VK retires this one;
      the strategy reads the 5.x response format.
    * `:uid_field` - the `users.get` field to use as the uid. The default `:uid`
      is the user's numeric VK id. `:email` uses the email address from the token
      response, which needs `allow_unverified_email: true` and the `email` scope;
      otherwise the callback fails with the `"missing_email"` error. Email
      addresses can change, so prefer the default.

  Ueberauth sets the `state` param itself to protect against CSRF, so `default_state`
  and a `state` query param only take effect when the provider is configured with
  `ignores_csrf_attack: true`.

      config :ueberauth, Ueberauth,
        providers: [
          vk: { Ueberauth.Strategy.VK, [
            default_scope: "email,friends,video,offline",
            default_display: "popup",
            default_state: "secret-state-value",
            profile_fields: "photo_200"
          ] }
        ]

  The default `default_scope` is empty (""), which requests no extra permissions.

  """

  use Ueberauth.Strategy,
    allow_unverified_email: false,
    api_version: "5.124",
    default_scope: "",
    default_display: "page",
    default_state: "",
    profile_fields: "",
    uid_field: :uid,
    allowed_request_params: [
      :display,
      :state
    ]

  alias OAuth2.{Client, Error, Response}
  alias Ueberauth.Auth.{Info, Credentials, Extra}
  alias Ueberauth.Strategy.VK.OAuth

  @form_headers [
    {"accept", "application/json"},
    {"content-type", "application/x-www-form-urlencoded"}
  ]
  @users_get_url "https://api.vk.com/method/users.get"

  @doc """
  Handles initial request for VK authentication.
  """
  def handle_request!(conn) do
    allowed_params =
      conn
      |> option(:allowed_request_params)
      |> Enum.map(&to_string/1)

    authorize_url =
      conn.params
      |> maybe_replace_param(conn, "auth_type", :auth_type)
      |> maybe_replace_param(conn, "display", :default_display)
      |> maybe_replace_param(conn, "state", :default_state)
      |> Enum.filter(fn {k, _} -> Enum.member?(allowed_params, k) end)
      |> Enum.map(fn {k, v} -> {String.to_existing_atom(k), v} end)
      |> with_scope(conn)
      |> with_state_param(conn)
      |> Keyword.put(:redirect_uri, callback_url(conn))
      |> OAuth.authorize_url!()

    redirect!(conn, authorize_url)
  end

  @doc """
  Handles the callback from VK.
  """
  def handle_callback!(%Plug.Conn{params: %{"code" => code}} = conn) when is_binary(code) do
    {code, state} = parse_params(conn)
    opts = [redirect_uri: callback_url(conn)]

    case OAuth.get_access_token([code: code], opts) do
      {:ok, token} -> fetch_user(conn, token, state)
      {:error, {err, desc}} -> set_errors!(conn, [error(err, desc)])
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
    |> put_private(:vk_user, nil)
    |> put_private(:vk_token, nil)
  end

  @doc """
  Fetches the uid field from the response.

  With the default `uid_field: :uid` the uid is the user's numeric VK id, the
  `id` field of the `users.get` response (`uid` in API versions before 5.0).
  If the field is missing the callback fails with the `"missing_uid"` error.

  With `uid_field: :email` the uid is the email address from the token
  response, only when `allow_unverified_email: true` is set (see `info/1`);
  otherwise the callback fails with the `"missing_email"` error.
  """
  def uid(conn) do
    fetch_uid(conn, conn.private.vk_user)
  end

  @doc """
  Includes the credentials from the VK response.
  """
  def credentials(conn) do
    token = conn.private.vk_token

    %Credentials{
      expires: token.expires_at != nil,
      expires_at: token.expires_at,
      scopes: scopes(token.other_params["scope"]),
      token: token.access_token
    }
  end

  @doc """
  Fetches the fields to populate the info section of the
  `Ueberauth.Auth` struct.

  `email` is `nil` unless the provider is configured with
  `allow_unverified_email: true`, because VK does not say whether the address
  it returns has been verified.
  """
  def info(conn) do
    token = conn.private.vk_token
    user = conn.private.vk_user

    %Info{
      first_name: user["first_name"],
      last_name: user["last_name"],
      email: email(conn, token),
      name: fetch_name(user),
      image: fetch_image(user),
      location: location(user["city"]),
      description: user["about"],
      urls: %{
        vk: "https://vk.com/id" <> to_string(user_id(user))
      }
    }
  end

  @doc """
  Stores the raw information (including the token) obtained from
  the vk callback.
  """
  def extra(conn) do
    %Extra{
      raw_info: %{
        token: conn.private.vk_token,
        user: conn.private.vk_user
      }
    }
  end

  defp parse_params(%Plug.Conn{params: %{"code" => code, "state" => state}}) do
    {code, state}
  end

  defp parse_params(%Plug.Conn{params: %{"code" => code}}) do
    {code, nil}
  end

  defp scopes(scope) when is_binary(scope) and scope != "", do: String.split(scope, ",")
  defp scopes(_scope), do: []

  # users.get returns the city as %{"id" => _, "title" => _} since API 5.0.
  defp location(%{"title" => title}) when is_binary(title), do: title
  defp location(_city), do: nil

  defp fetch_name(user) do
    case Enum.filter([user["first_name"], user["last_name"]], &(is_binary(&1) and &1 != "")) do
      [] -> nil
      names -> Enum.join(names, " ")
    end
  end

  defp fetch_image(user) do
    user_photo =
      user
      |> Enum.filter(fn {k, _v} -> String.starts_with?(k, "photo_") end)
      |> Enum.sort_by(fn {"photo_" <> size, _v} -> Integer.parse(size) end)
      |> List.last()

    case user_photo do
      nil -> nil
      {_, photo_url} -> photo_url
    end
  end

  defp fetch_user(conn, token, state) do
    conn =
      conn
      |> put_private(:vk_token, token)
      |> put_private(:vk_state, state)

    client = OAuth.client(token: token)

    case Client.post(client, @users_get_url, user_params(conn), @form_headers) do
      {:ok, %Response{status_code: status_code, body: %{"response" => [user | _]}}}
      when status_code in 200..399 and is_map(user) ->
        put_user(conn, user)

      {:ok, %Response{body: %{"error" => vk_error}}} ->
        set_errors!(conn, [error("vk", vk_error_message(vk_error))])

      {:error, %Response{status_code: 401}} ->
        set_errors!(conn, [error("token", "unauthorized")])

      {:error, %Response{status_code: status_code}} ->
        set_errors!(conn, [error("OAuth2", "unexpected status #{status_code}")])

      {:error, %Error{reason: reason}} ->
        set_errors!(conn, [error("OAuth2", OAuth.reason_message(reason))])

      _ ->
        set_errors!(conn, [error("vk", "Unexpected users.get response")])
    end
  end

  defp vk_error_message(%{"error_msg" => message}) when is_binary(message), do: message
  defp vk_error_message(_vk_error), do: "VK returned an error"

  defp put_user(conn, user) do
    cond do
      not is_nil(fetch_uid(conn, user)) ->
        put_private(conn, :vk_user, user)

      uid_field(conn) == "email" ->
        set_errors!(conn, [
          error("missing_email", "No email address is available to use as the uid")
        ])

      true ->
        set_errors!(conn, [error("missing_uid", "VK returned no user id")])
    end
  end

  defp fetch_uid(conn, user) do
    case uid_field(conn) do
      "email" -> email(conn, conn.private.vk_token)
      "uid" -> user_id(user)
      uid_field -> user[uid_field]
    end
  end

  defp uid_field(conn), do: conn |> option(:uid_field) |> to_string()

  # VK documents no verification flag for the email in the token response.
  defp email(conn, token) do
    if option(conn, :allow_unverified_email) == true, do: token.other_params["email"]
  end

  # users.get returns the id as "id" since API 5.0 and as "uid" before it.
  defp user_id(user), do: user["id"] || user["uid"]

  # Sent as a POST form body so the access token is not in the URL, where
  # proxies and HTTP client logs record it.
  defp user_params(conn) do
    conn
    |> query_params(:locale)
    |> Map.merge(query_params(conn, :profile))
    |> Map.merge(query_params(conn, :user_id))
    |> Map.merge(query_params(conn, :access_token))
    |> Map.merge(query_params(conn, :version))
  end

  defp query_params(conn, :profile) do
    case option(conn, :profile_fields) do
      nil -> %{}
      fields -> %{"fields" => fields}
    end
  end

  defp query_params(conn, :locale) do
    case option(conn, :locale) do
      nil -> %{}
      locale -> %{"lang" => locale}
    end
  end

  defp query_params(conn, :user_id) do
    %{"user_ids" => conn.private.vk_token.other_params["user_id"]}
  end

  defp query_params(conn, :access_token) do
    %{"access_token" => conn.private.vk_token.access_token}
  end

  defp query_params(conn, :version) do
    %{"v" => option(conn, :api_version)}
  end

  # VK separates scopes with commas.
  defp with_scope(params, conn) do
    scope = request_scope_or_default(conn, option(conn, :default_scope), ",")
    Keyword.put(params, :scope, scope)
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
    default = Keyword.get(default_options(), key)

    conn
    |> options
    |> Keyword.get(key, default)
  end

  defp option(nil, conn, key), do: option(conn, key)
  defp option(value, _conn, _key), do: value

  defp maybe_replace_param(params, conn, name, config_key) do
    if params[name] do
      params
    else
      Map.put(params, name, option(params[name], conn, config_key))
    end
  end
end
