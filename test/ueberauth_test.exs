defmodule UeberauthTest do
  use ExUnit.Case, async: true

  import Plug.Conn
  import Plug.Test

  alias Support.SpecRouter

  doctest Ueberauth

  @secret_key_base String.duplicate("test-secret", 8)
  @state_cookie "ueberauth.state_param.simple-provider"
  @opts Support.SpecRouter.init([])
  @session_options Plug.Session.init(
                     store: Plug.Session.COOKIE,
                     key: "_hello_key",
                     signing_salt: "CXlmrshG"
                   )

  test "simple request phase" do
    conn = conn(:get, "/auth/simple")
    resp = SpecRouter.call(conn, @opts)
    assert resp.resp_body == "simple_request_phase"
  end

  test "return 404 in request phase when no provider is found" do
    conn = conn(:get, "/auth/unknown_provider")
    resp = SpecRouter.call(conn, @opts)
    assert resp.status == 404
  end

  test "simple callback phase" do
    conn =
      :get
      |> conn("/auth/simple/callback")
      |> SpecRouter.call(@opts)

    auth = conn.assigns.ueberauth_auth

    assert auth.uid == "Elixir.Support.SimpleCallback-uid"
    assert auth.provider == :simple
    assert auth.strategy == Support.SimpleCallback

    assert_standard_info(auth)
    assert_standard_credentials(auth)

    extra = auth.extra
    assert extra.raw_info.request_path == "/auth/simple"
    assert extra.raw_info.callback_path == "/auth/simple/callback"

    assert extra.raw_info.request_url == "http://www.example.com/auth/simple"
    assert extra.raw_info.callback_url == "http://www.example.com/auth/simple/callback"
  end

  test "simple request and callback phase for same url but different method" do
    conn = conn(:get, "/auth/post_callback_and_same_request_path")
    resp = SpecRouter.call(conn, @opts)
    assert resp.resp_body == "ok"

    conn =
      :post
      |> conn("/auth/post_callback_and_same_request_path")
      |> SpecRouter.call(@opts)

    auth = conn.assigns.ueberauth_auth
    assert auth.provider == :post_callback_and_same_request_path
  end

  test "redirecting a request phase without trailing slash" do
    conn = conn(:get, "/auth/redirector") |> SpecRouter.call(@opts)
    assert get_resp_header(conn, "location") == ["https://redirectme.example.com/foo"]
  end

  test "redirecting a request phase with trailing slash" do
    conn = conn(:get, "/auth/redirector/") |> SpecRouter.call(@opts)
    assert get_resp_header(conn, "location") == ["https://redirectme.example.com/foo"]
  end

  test "setting request phase path" do
    conn = conn(:get, "/login") |> SpecRouter.call(@opts)
    assert get_resp_header(conn, "location") == ["https://redirectme.example.com/foo"]

    conn = conn(:get, "/auth/with_request_path/callback") |> SpecRouter.call(@opts)
    auth = conn.assigns.ueberauth_auth

    assert auth.provider == :with_request_path
    assert auth.strategy == Support.Redirector
    assert auth.extra.raw_info.request_path == "/login"
    assert auth.extra.raw_info.callback_path == "/auth/with_request_path/callback"
  end

  test "setting request phase path with multiple conn script names" do
    %Plug.Conn{} = conn = conn(:get, "/auth/with_request_path/callback")
    conn = %Plug.Conn{conn | script_name: ["v1", "auth"]} |> SpecRouter.call(@opts)
    auth = conn.assigns.ueberauth_auth

    assert auth.extra.raw_info.request_path == "/v1/auth/login"
  end

  test "setting callback phase path" do
    conn = conn(:get, "/login_callback") |> SpecRouter.call(@opts)
    auth = conn.assigns.ueberauth_auth

    assert auth.provider == :with_callback_path
    assert auth.strategy == Support.SimpleCallback
    assert auth.extra.raw_info.request_path == "/auth/with_callback_path"
    assert auth.extra.raw_info.callback_path == "/login_callback"
  end

  test "setting callback phase path with a trailing slash" do
    for path <- ["/trailing_slash_callback", "/trailing_slash_callback/"] do
      conn = conn(:get, path) |> SpecRouter.call(@opts)
      auth = conn.assigns.ueberauth_auth

      assert auth.provider == :with_callback_path_trailing_slash
      assert auth.extra.raw_info.callback_path == "/trailing_slash_callback"
    end
  end

  test "setting callback phase path with multiple conn script names" do
    %Plug.Conn{} = conn = conn(:get, "/login_callback")
    conn = %Plug.Conn{conn | script_name: ["v1", "auth"]} |> SpecRouter.call(@opts)
    auth = conn.assigns.ueberauth_auth

    assert auth.extra.raw_info.callback_path == "/v1/auth/login_callback"
  end

  test "using default options" do
    conn = conn(:get, "/auth/using_default_options/callback") |> SpecRouter.call(@opts)
    auth = conn.assigns.ueberauth_auth
    assert auth.uid == "default uid"
  end

  test "using custom options" do
    conn = conn(:get, "/auth/using_custom_options/callback") |> SpecRouter.call(@opts)
    auth = conn.assigns.ueberauth_auth
    assert auth.uid == "custom uid"
  end

  test "returning errors" do
    conn = conn(:get, "/auth/with_errors/callback") |> SpecRouter.call(@opts)

    assert conn.assigns[:ueberauth_auth] == nil
    assert conn.assigns[:ueberauth_failure] != nil

    failure = conn.assigns.ueberauth_failure
    assert failure.provider == :with_errors
    assert failure.strategy == Support.WithErrors

    assert length(failure.errors) == 2

    [first | second] = failure.errors
    second = hd(second)

    assert first.message_key == "one"
    assert first.message == "error one"
    assert second.message_key == "two"
    assert second.message == "error two"
  end

  test "setting the callback http method" do
    conn = conn(:get, "/auth/post_callback/callback") |> SpecRouter.call(@opts)
    assert conn.status == 404
    assert conn.assigns[:ueberauth_auth] == nil
    assert conn.assigns[:ueberauth_failure] == nil

    conn = conn(:post, "/auth/post_callback/callback") |> SpecRouter.call(@opts)
    assert conn.status == 200
    assert conn.assigns[:ueberauth_failure] == nil
    assert conn.assigns[:ueberauth_auth] != nil

    auth = conn.assigns[:ueberauth_auth]

    assert auth.provider == :post_callback
    assert auth.strategy == Support.SimpleCallback
  end

  test "callback_url port" do
    conn = %{conn(:get, "/") | scheme: :https, port: 80}
    conn = put_private(conn, :ueberauth_request_options, callback_path: "/auth/provider/callback")
    conn = %{conn | params: %{}}

    assert Ueberauth.Strategy.Helpers.callback_url(conn) ==
             "https://www.example.com/auth/provider/callback"
  end

  test "callback_url non-standard port" do
    conn = %{conn(:get, "/") | scheme: :https, port: 5555}
    conn = put_private(conn, :ueberauth_request_options, callback_path: "/auth/provider/callback")
    conn = %{conn | params: %{}}

    assert Ueberauth.Strategy.Helpers.callback_url(conn) ==
             "https://www.example.com:5555/auth/provider/callback"
  end

  test "callback_url forwarded protocol when trusted" do
    conn = %{
      (conn(:get, "/")
       |> put_req_header("x-forwarded-proto", "https"))
      | scheme: :http,
        port: 80
    }

    conn =
      put_private(conn, :ueberauth_request_options,
        callback_path: "/auth/provider/callback",
        trust_forwarded_headers: true
      )

    assert Ueberauth.Strategy.Helpers.callback_url(conn) ==
             "https://www.example.com/auth/provider/callback"
  end

  test "callback_url uses forwarded host when trusted" do
    conn = %{
      (conn(:get, "/")
       |> put_req_header("x-forwarded-host", "changelog.com"))
      | scheme: :http,
        port: 80
    }

    conn =
      put_private(conn, :ueberauth_request_options,
        callback_path: "/auth/provider/callback",
        trust_forwarded_headers: true
      )

    assert Ueberauth.Strategy.Helpers.callback_url(conn) ==
             "http://changelog.com/auth/provider/callback"
  end

  test "callback_url defaults to port 443 for https scheme" do
    conn = %{
      conn(:get, "/")
      | scheme: :https,
        host: "changelog.com",
        port: 80
    }

    conn = put_private(conn, :ueberauth_request_options, callback_path: "/auth/provider/callback")

    assert Ueberauth.Strategy.Helpers.callback_url(conn) ==
             "https://changelog.com/auth/provider/callback"
  end

  test "callback_url uses host port when specified" do
    conn = %{
      conn(:get, "/")
      | scheme: :http,
        host: "changelog.com:3333",
        port: 200
    }

    conn = put_private(conn, :ueberauth_request_options, callback_path: "/auth/provider/callback")

    assert Ueberauth.Strategy.Helpers.callback_url(conn) ==
             "http://changelog.com:3333/auth/provider/callback"
  end

  test "callback_url uses forwarded host with custom port when trusted" do
    conn = %{
      (conn(:get, "/")
       |> put_req_header("x-forwarded-host", "changelog.com:8088"))
      | scheme: :http,
        port: 80
    }

    conn =
      put_private(conn, :ueberauth_request_options,
        callback_path: "/auth/provider/callback",
        trust_forwarded_headers: true
      )

    assert Ueberauth.Strategy.Helpers.callback_url(conn) ==
             "http://changelog.com:8088/auth/provider/callback"
  end

  test "callback_url has custom scheme" do
    conn = %{
      conn(:get, "/")
      | scheme: :http,
        port: 80
    }

    conn =
      put_private(conn, :ueberauth_request_options,
        callback_path: "/auth/provider/callback",
        callback_scheme: "https"
      )

    assert Ueberauth.Strategy.Helpers.callback_url(conn) ==
             "https://www.example.com/auth/provider/callback"
  end

  test "callback_url has custom port" do
    conn = %{
      conn(:get, "/")
      | scheme: :http,
        port: 80
    }

    conn =
      put_private(conn, :ueberauth_request_options,
        callback_path: "/auth/provider/callback",
        callback_port: 4000
      )

    assert Ueberauth.Strategy.Helpers.callback_url(conn) ==
             "http://www.example.com:4000/auth/provider/callback"
  end

  test "callback_url uses custom port even when forwarded hosts conflicts" do
    conn = %{
      (conn(:get, "/")
       |> put_req_header("x-forwarded-host", "www.example.com:8088"))
      | scheme: :http,
        port: 8088
    }

    conn =
      put_private(conn, :ueberauth_request_options,
        callback_path: "/auth/provider/callback",
        callback_port: 4000
      )

    assert Ueberauth.Strategy.Helpers.callback_url(conn) ==
             "http://www.example.com:4000/auth/provider/callback"
  end

  test "callback_url has extra params" do
    conn = conn(:get, "/")
    conn = put_private(conn, :ueberauth_request_options, callback_params: ["type"])
    conn = %{conn | params: %{"type" => "user", "param_2" => "param_2"}}
    assert Ueberauth.Strategy.Helpers.callback_url(conn) == "http://www.example.com?type=user"
  end

  test "callback_url leaves out the provider param" do
    conn = conn(:get, "/")

    conn =
      put_private(conn, :ueberauth_request_options, callback_params: ["provider", "type"])

    conn = %{conn | params: %{"provider" => "github", "type" => "user"}}

    assert Ueberauth.Strategy.Helpers.callback_url(conn) == "http://www.example.com?type=user"
  end

  test "run_request" do
    conn =
      conn(:get, "/oauth/simple-provider/", id: "foo")
      |> Ueberauth.run_request(
        "simple-provider",
        {Support.SimpleProvider, [callback_path: "/oauth/simple-provider/callback"]}
      )

    location = conn |> Plug.Conn.get_resp_header("location") |> List.first()
    assert location === "/oauth/simple-provider/callback?code=foo"
  end

  test "run_request with a state param by default" do
    conn =
      conn(:get, "/oauth/simple-provider/", id: "foo")
      |> Map.put(:secret_key_base, @secret_key_base)
      |> Ueberauth.run_request(
        "simple-provider",
        {Support.ProviderWithCsrfAttackEnabled,
         [callback_path: "/oauth/simple-provider/callback"]}
      )
      |> Plug.Conn.fetch_cookies()

    assert conn.resp_cookies[@state_cookie].value !=
             conn.private[:ueberauth_state_param]

    assert conn.resp_cookies[@state_cookie].same_site == "Lax"
    assert conn.private[:ueberauth_state_param] != nil
  end

  test "run_request with a custom state param cookie samesite" do
    conn =
      conn(:get, "/oauth/simple-provider/", id: "foo")
      |> Map.put(:secret_key_base, @secret_key_base)
      |> Ueberauth.run_request(
        "simple-provider",
        {Support.ProviderWithCustomCookieSameSite,
         [callback_path: "/oauth/simple-provider/callback"]}
      )

    assert conn.resp_cookies[@state_cookie][:same_site] == "None"
  end

  defp state_cookie_header(conn) do
    conn
    |> send_resp(200, "")
    |> get_resp_header("set-cookie")
    |> Enum.find(&String.starts_with?(&1, "#{@state_cookie}="))
  end

  test "run_request marks a SameSite=None state cookie as Secure" do
    conn =
      conn(:get, "/oauth/simple-provider/")
      |> Map.put(:secret_key_base, @secret_key_base)
      |> Ueberauth.run_request("simple-provider", {Support.ProviderWithCustomCookieSameSite, []})

    assert conn.resp_cookies[@state_cookie].secure == true
    assert state_cookie_header(conn) =~ "; secure"
    assert state_cookie_header(conn) =~ "; SameSite=None"
  end

  test "run_request marks the state cookie as Secure only over HTTPS" do
    run = fn scheme ->
      %{conn(:get, "/oauth/simple-provider/") | scheme: scheme}
      |> Map.put(:secret_key_base, @secret_key_base)
      |> Ueberauth.run_request("simple-provider", {Support.ProviderWithCsrfAttackEnabled, []})
    end

    assert run.(:https).resp_cookies[@state_cookie].secure == true
    assert run.(:http).resp_cookies[@state_cookie].secure == false
  end

  test "run_request expires the state cookie after 10 minutes by default" do
    conn =
      conn(:get, "/oauth/simple-provider/")
      |> Map.put(:secret_key_base, @secret_key_base)
      |> Ueberauth.run_request("simple-provider", {Support.ProviderWithCsrfAttackEnabled, []})

    assert conn.resp_cookies[@state_cookie].max_age == 600
    assert state_cookie_header(conn) =~ "; max-age=600"
  end

  test "run_request with a custom state param cookie max age" do
    conn =
      conn(:get, "/oauth/simple-provider/")
      |> Map.put(:secret_key_base, @secret_key_base)
      |> Ueberauth.run_request("simple-provider", {Support.ProviderWithCustomCookieMaxAge, []})

    assert conn.resp_cookies[@state_cookie].max_age == 1800
  end

  test "run_request scopes the state cookie to the provider" do
    conn =
      conn(:get, "/auth/simple-provider")
      |> Map.put(:secret_key_base, @secret_key_base)
      |> Ueberauth.run_request("simple-provider", {Support.ProviderWithCsrfAttackEnabled, []})

    assert conn.resp_cookies[@state_cookie].path == "/auth/simple-provider"
    assert state_cookie_header(conn) =~ "; path=/auth/simple-provider;"
  end

  test "run_request uses the root path when the callback is outside the request path" do
    conn =
      conn(:get, "/auth/simple-provider")
      |> Map.put(:secret_key_base, @secret_key_base)
      |> Ueberauth.run_request(
        "simple-provider",
        {Support.ProviderWithCsrfAttackEnabled,
         [callback_path: "/oauth/simple-provider/callback"]}
      )

    assert conn.resp_cookies[@state_cookie].path == "/"
  end

  test "run_request uses the root path when callback_url is outside the request path" do
    conn =
      conn(:get, "/auth/simple-provider")
      |> Map.put(:secret_key_base, @secret_key_base)
      |> Ueberauth.run_request(
        "simple-provider",
        {Support.ProviderWithCsrfAttackEnabled,
         [callback_url: "https://www.example.com/oauth/callback"]}
      )

    assert conn.resp_cookies[@state_cookie].path == "/"
  end

  test "run_request scopes the state cookie to the request path when callback_url is inside it" do
    conn =
      conn(:get, "/auth/simple-provider")
      |> Map.put(:secret_key_base, @secret_key_base)
      |> Ueberauth.run_request(
        "simple-provider",
        {Support.ProviderWithCsrfAttackEnabled,
         [callback_url: "https://www.example.com/auth/simple-provider/callback"]}
      )

    assert conn.resp_cookies[@state_cookie].path == "/auth/simple-provider"
  end

  test "run_request scopes the state cookie when the request options carry no strategy options" do
    conn =
      conn(:get, "/auth/simple-provider")
      |> Map.put(:secret_key_base, @secret_key_base)
      |> put_private(:ueberauth_request_options,
        strategy_name: :"simple-provider",
        request_path: "/auth/simple-provider",
        callback_path: "/auth/simple-provider/callback"
      )
      |> Ueberauth.Strategy.run_request(Support.ProviderWithCsrfAttackEnabled)

    assert conn.resp_cookies[@state_cookie].path == "/auth/simple-provider"
  end

  test "runs the callback phase once when the plug is called twice" do
    options = Ueberauth.init()

    conn =
      :get
      |> conn("/auth/single_use_code/callback")
      |> Ueberauth.call(options)
      |> Ueberauth.call(options)

    assert conn.assigns.ueberauth_auth.uid == "single-use-uid"
    refute Map.has_key?(conn.assigns, :ueberauth_failure)
  end

  test "run_callback keeps an auth that the strategy already assigned" do
    auth = %Ueberauth.Auth{uid: "preassigned", provider: :preassigned}

    conn =
      conn(:get, "/auth/preassigned/callback")
      |> Ueberauth.run_callback("preassigned", {Support.PreassignedAuth, [auth: auth]})

    assert conn.assigns.ueberauth_auth == auth
  end

  test "concurrent flows for different providers keep separate state cookies" do
    request = fn provider ->
      conn(:get, "/auth/#{provider}")
      |> Map.put(:secret_key_base, @secret_key_base)
      |> Ueberauth.run_request(provider, {Support.ProviderWithCsrfAttackEnabled, []})
    end

    first = request.("first")
    second = request.("second")

    callback =
      conn(:get, "/auth/first/callback",
        code: "simple-code",
        state: first.private[:ueberauth_state_param]
      )
      |> Map.put(:secret_key_base, @secret_key_base)
      |> recycle_cookies(first)
      |> recycle_cookies(second)
      |> Ueberauth.run_callback("first", {Support.ProviderWithCsrfAttackEnabled, []})

    assert callback.assigns[:ueberauth_auth] != nil
    assert callback.resp_cookies["ueberauth.state_param.first"].max_age == 0
    assert callback.resp_cookies["ueberauth.state_param.first"].path == "/auth/first"
    refute Map.has_key?(callback.resp_cookies, "ueberauth.state_param.second")
  end

  test "run_request with state param disabled" do
    conn =
      conn(:get, "/oauth/simple-provider/", id: "foo")
      |> Ueberauth.run_request(
        "simple-provider",
        {Support.SimpleProvider, [callback_path: "/oauth/simple-provider/callback"]}
      )

    assert conn.private[:ueberauth_state_param] == nil
    refute Map.has_key?(conn.resp_cookies, @state_cookie)
  end

  describe "provider option ignores_csrf_attack" do
    @enforced {Support.SimpleProvider,
               [callback_path: "/oauth/simple-provider/callback", ignores_csrf_attack: false]}

    test "false turns the state check on for a strategy that ignores it" do
      request = csrf_request(@enforced)

      assert is_binary(request.private[:ueberauth_state_param])
      assert Map.has_key?(request.resp_cookies, @state_cookie)
    end

    test "false accepts a callback whose state matches the cookie" do
      request = csrf_request(@enforced)
      state = request.private[:ueberauth_state_param]
      conn = csrf_callback(request, [state: state], @enforced)

      assert conn.assigns.ueberauth_auth.uid == "foo"
      assert conn.assigns[:ueberauth_failure] == nil
    end

    test "false rejects a callback whose state does not match the cookie" do
      conn = @enforced |> csrf_request() |> csrf_callback([state: "wrong-state"], @enforced)

      assert conn.assigns[:ueberauth_auth] == nil
      assert [%{message_key: "csrf_attack"}] = conn.assigns.ueberauth_failure.errors
    end

    test "false rejects a callback without a state" do
      conn = @enforced |> csrf_request() |> csrf_callback([], @enforced)

      assert conn.assigns[:ueberauth_auth] == nil
      assert [%{message_key: "csrf_attack"}] = conn.assigns.ueberauth_failure.errors
    end

    test "true cannot disable the state check for a strategy that enforces it" do
      provider = {Support.ProviderWithCsrfAttackEnabled, [ignores_csrf_attack: true]}
      request = csrf_request(provider)

      assert is_binary(request.private[:ueberauth_state_param])
      assert Map.has_key?(request.resp_cookies, @state_cookie)

      conn = csrf_callback(request, [], provider)

      assert conn.assigns[:ueberauth_auth] == nil
      assert [%{message_key: "csrf_attack"}] = conn.assigns.ueberauth_failure.errors
    end
  end

  test "run_callback" do
    conn =
      conn(:get, "/oauth/simple-provider/callback", id: "foo", code: "simple-code")
      |> Plug.Session.call(@session_options)
      |> Ueberauth.run_callback(
        "simple-provider",
        {Support.SimpleProvider, [token_prefix: "token-"]}
      )

    assert conn.assigns[:ueberauth_auth].credentials.token === "token-simple-code"
  end

  test "run_callback triggers an error if the state does not match" do
    conn =
      conn(:get, "/oauth/simple-provider/callback", id: "foo", code: "simple-code")
      |> Plug.Session.call(@session_options)
      |> Ueberauth.run_callback(
        "simple-provider",
        {Support.ProviderWithCsrfAttackEnabled, [token_prefix: "token-"]}
      )

    assert conn.assigns.ueberauth_failure != nil
    assert List.first(conn.assigns.ueberauth_failure.errors).message_key == "csrf_attack"
  end

  test "run_callback deletes the state cookie when the state does not match" do
    request_conn =
      conn(:get, "/oauth/simple-provider/")
      |> Map.put(:secret_key_base, @secret_key_base)
      |> Ueberauth.run_request("simple-provider", {Support.ProviderWithCsrfAttackEnabled, []})

    conn =
      conn(:get, "/oauth/simple-provider/callback", code: "simple-code", state: "wrong-state")
      |> Map.put(:secret_key_base, @secret_key_base)
      |> recycle_cookies(request_conn)
      |> Ueberauth.run_callback("simple-provider", {Support.ProviderWithCsrfAttackEnabled, []})

    assert List.first(conn.assigns.ueberauth_failure.errors).message_key == "csrf_attack"
    assert conn.resp_cookies[@state_cookie].max_age == 0
  end

  test "run_callback rejects a non-string state param" do
    request_conn =
      conn(:get, "/oauth/simple-provider/")
      |> Map.put(:secret_key_base, @secret_key_base)
      |> Ueberauth.run_request("simple-provider", {Support.ProviderWithCsrfAttackEnabled, []})

    state = request_conn.private[:ueberauth_state_param]

    conn =
      conn(:get, "/oauth/simple-provider/callback", code: "simple-code", state: [state])
      |> Map.put(:secret_key_base, @secret_key_base)
      |> recycle_cookies(request_conn)
      |> Ueberauth.run_callback("simple-provider", {Support.ProviderWithCsrfAttackEnabled, []})

    assert List.first(conn.assigns.ueberauth_failure.errors).message_key == "csrf_attack"
  end

  test "make ensure run_callback properly clean the internal state param in cookie" do
    conn =
      :get
      |> conn("/oauth/simple-provider/", id: "foo")
      |> Map.put(:secret_key_base, @secret_key_base)
      |> Ueberauth.run_request(
        "simple-provider",
        {Support.ProviderWithCsrfAttackEnabled,
         [callback_path: "/oauth/simple-provider/callback"]}
      )
      |> Plug.Conn.fetch_cookies()

    state = conn.private[:ueberauth_state_param]
    code = "simple-code"

    conn =
      :get
      |> conn("/oauth/simple-provider/callback",
        next_url: "http://localhost/fetch_user",
        id: "foo",
        code: code,
        state: state
      )
      |> Map.put(:secret_key_base, @secret_key_base)
      |> put_req_cookie(@state_cookie, conn.resp_cookies[@state_cookie].value)
      |> Plug.Session.call(@session_options)
      |> Ueberauth.run_callback(
        "simple-provider",
        {Support.ProviderWithCsrfAttackEnabled, []}
      )

    assert conn.halted == true
    assert fetch_cookies(conn).cookies == %{}
    assert conn.resp_cookies[@state_cookie].max_age == 0
    assert conn.resp_body =~ ~s|http://localhost/fetch_user?code=#{code}|
  end

  test "protected requests require a valid secret" do
    for secret <- [nil, :invalid] do
      assert_raise ArgumentError, fn ->
        conn(:get, "/oauth/simple-provider/")
        |> Map.put(:secret_key_base, secret)
        |> Ueberauth.run_request("simple-provider", {Support.ProviderWithCsrfAttackEnabled, []})
      end
    end
  end

  test "run_callback verifies signed state cookies even when cookies were already fetched" do
    request =
      conn(:get, "/oauth/simple-provider/")
      |> Map.put(:secret_key_base, @secret_key_base)
      |> Ueberauth.run_request("simple-provider", {Support.ProviderWithCsrfAttackEnabled, []})

    state = request.private[:ueberauth_state_param]
    cookie = request.resp_cookies[@state_cookie].value

    for fetched? <- [false, true] do
      callback =
        conn(:get, "/oauth/simple-provider/callback", state: state, code: "simple-code")
        |> Map.put(:secret_key_base, @secret_key_base)
        |> put_req_cookie(@state_cookie, cookie)

      callback = if fetched?, do: fetch_cookies(callback), else: callback

      assert fetch_cookies(callback, signed: [@state_cookie]).cookies[
               @state_cookie
             ] == state

      callback =
        Ueberauth.run_callback(
          callback,
          "simple-provider",
          {Support.ProviderWithCsrfAttackEnabled, []}
        )

      assert callback.assigns[:ueberauth_auth] != nil
      assert callback.assigns[:ueberauth_failure] == nil
      assert callback.resp_cookies[@state_cookie].max_age == 0
    end
  end

  test "run_callback rejects invalid state cookies before invoking the provider" do
    request =
      conn(:get, "/oauth/simple-provider/")
      |> Map.put(:secret_key_base, @secret_key_base)
      |> Ueberauth.run_request("simple-provider", {Support.ProviderWithCsrfAttackEnabled, []})

    state = request.private[:ueberauth_state_param]
    cookie = request.resp_cookies[@state_cookie].value

    for {value, param, secret} <- [
          {state, state, @secret_key_base},
          {cookie <> "tampered", state, @secret_key_base},
          {"SFMyNTY.invalid.signature", state, @secret_key_base},
          {cookie, state, String.duplicate("other-secret", 8)},
          {cookie, "different-state", @secret_key_base},
          {cookie, nil, @secret_key_base},
          {nil, state, @secret_key_base}
        ],
        fetched? <- [false, true] do
      callback =
        conn(:get, "/oauth/simple-provider/callback", state: param)
        |> Map.put(:secret_key_base, secret)

      callback =
        if value, do: put_req_cookie(callback, @state_cookie, value), else: callback

      callback = if fetched?, do: fetch_cookies(callback), else: callback

      callback =
        Ueberauth.run_callback(
          callback,
          "simple-provider",
          {Support.ProviderWithCsrfAttackEnabled, []}
        )

      assert callback.assigns[:ueberauth_auth] == nil
      assert [error] = callback.assigns.ueberauth_failure.errors
      assert error.message_key == "csrf_attack"
    end
  end

  defp csrf_request(provider) do
    :get
    |> conn("/oauth/simple-provider/", id: "foo")
    |> Map.put(:secret_key_base, @secret_key_base)
    |> Ueberauth.run_request("simple-provider", provider)
  end

  defp csrf_callback(request, params, provider) do
    params = Keyword.merge([code: "simple-code", id: "foo"], params)

    :get
    |> conn("/oauth/simple-provider/callback", params)
    |> Map.put(:secret_key_base, @secret_key_base)
    |> recycle_cookies(request)
    |> Ueberauth.run_callback("simple-provider", provider)
  end

  defp assert_standard_info(auth) do
    info = auth.info

    assert info.name == "Some name"
    assert info.first_name == "First name"
    assert info.last_name == "Last name"
    assert info.nickname == "Nickname"
    assert info.email == "email@foo.com"
    assert info.location == "Some location"
    assert info.description == "Some description"
    assert info.phone == "555-555-5555"
    assert info.birthday == "2000-01-01"
    assert info.urls == %{"Blog" => "http://foo.com", "Thing" => "http://thing.com"}
  end

  defp assert_standard_credentials(auth) do
    creds = auth.credentials

    assert creds.token == "Some token"
    assert creds.refresh_token == "Some refresh token"
    assert creds.secret == "Some secret"
    assert creds.expires == true
    assert creds.expires_at == 1111
    assert creds.other == %{password: "sekrit"}
  end
end
