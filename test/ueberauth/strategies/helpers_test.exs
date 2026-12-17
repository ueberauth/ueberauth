defmodule Ueberauth.Strategy.HelpersTest do
  # Not async: sets application config for :ueberauth_helpers_test.
  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test

  alias Ueberauth.Strategy.Helpers

  defp conn_with_options(headers, options) do
    conn =
      Enum.reduce(headers, conn(:get, "/"), fn {name, value}, conn ->
        put_req_header(conn, name, value)
      end)

    put_private(conn, :ueberauth_request_options, [callback_path: "/auth/p/callback"] ++ options)
  end

  describe "callback_url/1 with forwarded headers" do
    @forwarded [{"x-forwarded-host", "proxy.example.org"}, {"x-forwarded-proto", "https"}]

    test "ignores the headers when trust_forwarded_headers is not set" do
      conn = conn_with_options(@forwarded, [])
      assert Helpers.callback_url(conn) == "http://www.example.com/auth/p/callback"
    end

    test "ignores the headers when trust_forwarded_headers is false" do
      conn = conn_with_options(@forwarded, trust_forwarded_headers: false)
      assert Helpers.callback_url(conn) == "http://www.example.com/auth/p/callback"
    end

    test "uses the headers when trust_forwarded_headers is true" do
      conn = conn_with_options(@forwarded, trust_forwarded_headers: true)
      assert Helpers.callback_url(conn) == "https://proxy.example.org/auth/p/callback"
    end

    test "uses values applied by Plug.RewriteOn" do
      conn =
        [{"x-forwarded-host", "proxy.example.org"}, {"x-forwarded-proto", "https"}]
        |> conn_with_options([])
        |> Plug.RewriteOn.call(Plug.RewriteOn.init([:x_forwarded_host, :x_forwarded_proto]))

      assert Helpers.callback_url(conn) == "https://proxy.example.org/auth/p/callback"
    end
  end

  describe "state_cookie_name/1" do
    test "includes the provider name" do
      conn = put_private(conn(:get, "/"), :ueberauth_request_options, strategy_name: :github)
      assert Helpers.state_cookie_name(conn) == "ueberauth.state_param.github"
    end

    test "falls back to the shared name without provider options" do
      assert Helpers.state_cookie_name(conn(:get, "/")) == "ueberauth.state_param"
    end
  end

  describe "callback_url/1 host parsing" do
    test "supports IPv6 literal hosts" do
      conn =
        conn_with_options([{"x-forwarded-host", "[::1]:4000"}], trust_forwarded_headers: true)

      assert Helpers.callback_url(conn) == "http://[::1]:4000/auth/p/callback"
    end

    for host <- ["evil.com:abc", "evil.com:99999", "user@evil.com", "evil.com/path", "a b", ""] do
      test "falls back to the connection host for #{inspect(host)}" do
        conn =
          conn_with_options([{"x-forwarded-host", unquote(host)}], trust_forwarded_headers: true)

        assert Helpers.callback_url(conn) == "http://www.example.com/auth/p/callback"
      end
    end
  end

  describe "callback_url/2" do
    test "returns the configured callback_url as is" do
      conn = conn_with_options([], callback_url: "https://app.example.com/custom/callback")
      assert Helpers.callback_url(conn) == "https://app.example.com/custom/callback"
    end

    test "returns the configured callback_url unchanged when there are no params" do
      url = "HTTPS://app.example.com:443/custom/callback?a=1%2C2&a=3"

      conn =
        []
        |> conn_with_options(callback_params: ["tenant"], callback_url: url)
        |> Map.put(:params, %{})

      assert Helpers.callback_url(conn, []) == url
    end

    test "adds query params to the configured callback_url" do
      conn = conn_with_options([], callback_url: "https://app.example.com/custom/callback")

      assert Helpers.callback_url(conn, state: "abc") ==
               "https://app.example.com/custom/callback?state=abc"
    end

    test "does not add whitelisted callback_params to the configured callback_url" do
      conn =
        []
        |> conn_with_options(
          callback_params: ["tenant"],
          callback_url: "https://app.example.com/custom/callback"
        )
        |> Map.put(:params, %{"tenant" => "acme"})

      assert Helpers.callback_url(conn) == "https://app.example.com/custom/callback"

      assert Helpers.callback_url(conn, state: "abc") ==
               "https://app.example.com/custom/callback?state=abc"
    end

    test "keeps the configured callback_url byte for byte when adding params" do
      conn = conn_with_options([], callback_url: "HTTPS://app.example.com:443/callback?#frag")

      assert Helpers.callback_url(conn, state: "abc") ==
               "HTTPS://app.example.com:443/callback?state=abc#frag"
    end

    test "keeps the query string of the configured callback_url" do
      conn = conn_with_options([], callback_url: "https://app.example.com/callback?a=1%2C2&b")

      assert Helpers.callback_url(conn, state: "abc") ==
               "https://app.example.com/callback?a=1%2C2&b&state=abc"
    end

    test "lets the configured callback_url win over a param with the same name" do
      conn = conn_with_options([], callback_url: "https://app.example.com/callback?tenant=a")

      assert Helpers.callback_url(conn, tenant: "b", state: "abc") ==
               "https://app.example.com/callback?tenant=a&state=abc"

      assert Helpers.callback_url(conn, tenant: "b") ==
               "https://app.example.com/callback?tenant=a"
    end

    test "adds query params and whitelisted callback_params" do
      conn =
        []
        |> conn_with_options(callback_params: ["tenant", "missing", "provider"])
        |> Map.put(:params, %{"tenant" => "acme", "provider" => "p", "other" => "x"})

      assert Helpers.callback_url(conn, foo: "bar") ==
               "http://www.example.com/auth/p/callback?foo=bar&tenant=acme"
    end
  end

  describe "allowed_callback_methods/1 and allowed_callback_method?/1" do
    test "returns the configured methods" do
      conn = conn_with_options([], callback_methods: ["GET", "POST"])
      assert Helpers.allowed_callback_methods(conn) == ["GET", "POST"]
    end

    test "matches the request method against the configured methods" do
      conn = conn_with_options([], callback_methods: ["POST"])

      assert Helpers.allowed_callback_method?(%{conn | method: "POST"})
      refute Helpers.allowed_callback_method?(%{conn | method: "GET"})
    end

    test "matches case-insensitively and accepts atom methods" do
      conn = conn_with_options([], callback_methods: ["POST"])

      assert Helpers.allowed_callback_method?(%{conn | method: "post"})
      assert Helpers.allowed_callback_method?(%{conn | method: :post})
    end
  end

  describe "with_state_param/2" do
    test "leaves the options alone when there is no state" do
      assert Helpers.with_state_param([scope: "email"], conn(:get, "/")) == [scope: "email"]
    end

    test "adds the state stored on the conn" do
      conn = Helpers.add_state_param(conn(:get, "/"), "abc")
      assert Helpers.with_state_param([scope: "email"], conn) == [state: "abc", scope: "email"]
    end

    test "replaces a state already in the options" do
      conn = Helpers.add_state_param(conn(:get, "/"), "abc")
      assert Helpers.with_state_param([state: "old"], conn) == [state: "abc"]
    end
  end

  describe "request_scope/3" do
    defp scope_conn(params, options) do
      :get
      |> conn("/")
      |> Map.put(:params, params)
      |> put_private(:ueberauth_request_options, options: options)
    end

    test "ignores the scope param when allowed_scopes is not set" do
      conn = scope_conn(%{"scope" => "repo,delete_repo"}, [])
      assert Helpers.request_scope(conn, "user:email", ",") == "user:email"
    end

    test "returns the default without provider options" do
      conn = Map.put(conn(:get, "/"), :params, %{"scope" => "repo"})
      assert Helpers.request_scope(conn, "user:email", ",") == "user:email"
    end

    test "returns the default when the scope param is not a string" do
      conn = scope_conn(%{"scope" => ["email"]}, allowed_scopes: :any)
      assert Helpers.request_scope(conn, "default", " ") == "default"
    end

    test "returns the default when there is no scope param" do
      conn = scope_conn(%{}, allowed_scopes: :any)
      assert Helpers.request_scope(conn, "default", " ") == "default"
    end

    test "returns the scope param as given with allowed_scopes: :any" do
      conn = scope_conn(%{"scope" => "repo,delete_repo"}, allowed_scopes: :any)
      assert Helpers.request_scope(conn, "user:email", ",") == "repo,delete_repo"
    end

    test "returns the scope param when every scope is in the allowed list" do
      conn = scope_conn(%{"scope" => " profile , email,"}, allowed_scopes: ["email", "profile"])
      assert Helpers.request_scope(conn, "email", ",") == "profile,email"
    end

    test "returns the default when a scope is not in the allowed list" do
      conn = scope_conn(%{"scope" => "email,admin"}, allowed_scopes: ["email", "profile"])
      assert Helpers.request_scope(conn, "email", ",") == "email"
    end

    test "only splits on the separator" do
      conn = scope_conn(%{"scope" => "user:email repo"}, allowed_scopes: ["user:email", "repo"])
      assert Helpers.request_scope(conn, "default", ",") == "default"
    end

    test "splits on any separator in a list and joins with the first" do
      conn = scope_conn(%{"scope" => "a b,c"}, allowed_scopes: ["a", "b", "c"])
      assert Helpers.request_scope(conn, "default", [" ", ","]) == "a b c"
      assert Helpers.request_scope(conn, "default", [",", " "]) == "a,b,c"
    end

    test "returns the default with a list separator when a scope is not allowed" do
      conn = scope_conn(%{"scope" => "a b,admin"}, allowed_scopes: ["a", "b"])
      assert Helpers.request_scope(conn, "default", [" ", ","]) == "default"
    end

    test "returns the default with an empty list separator" do
      conn = scope_conn(%{"scope" => "a"}, allowed_scopes: ["a"])
      assert Helpers.request_scope(conn, "default", []) == "default"
    end

    test "returns the default when the scope param has no scopes" do
      conn = scope_conn(%{"scope" => " , ,"}, allowed_scopes: ["email"])
      assert Helpers.request_scope(conn, "email", ",") == "email"
    end

    for allowed_scopes <- [[], true, "email", nil] do
      test "returns the default with allowed_scopes: #{inspect(allowed_scopes)}" do
        conn = scope_conn(%{"scope" => "email"}, allowed_scopes: unquote(allowed_scopes))
        assert Helpers.request_scope(conn, "default", " ") == "default"
      end
    end
  end

  describe "set_errors!/2" do
    alias Ueberauth.Failure
    alias Ueberauth.Failure.Error

    defp failure_errors(errors) do
      conn =
        :get
        |> conn("/")
        |> put_private(:ueberauth_request_options, strategy_name: :p, strategy: __MODULE__)
        |> Helpers.set_errors!(errors)

      assert %Failure{provider: :p, strategy: __MODULE__, errors: errors} =
               conn.assigns.ueberauth_failure

      errors
    end

    test "treats nil and an empty list as no errors" do
      assert failure_errors(nil) == []
      assert failure_errors([]) == []
    end

    test "wraps a single error" do
      error = Helpers.error("key", "message")
      assert failure_errors(error) == [error]
    end

    test "keeps error structs and converts maps and keyword lists" do
      error = Helpers.error("one", "first")

      assert failure_errors([
               error,
               %{message_key: "two", message: "second"},
               [message_key: "three", message: "third"]
             ]) == [
               error,
               %Error{message_key: "two", message: "second"},
               %Error{message_key: "three", message: "third"}
             ]
    end
  end

  describe "trust_forwarded_headers option" do
    setup do
      Application.put_env(:ueberauth_helpers_test, Ueberauth, trust_forwarded_headers: false)
      on_exit(fn -> Application.delete_env(:ueberauth_helpers_test, Ueberauth) end)
    end

    test "is read from the provider options" do
      conn =
        Ueberauth.run_request(
          conn(:get, "/auth/p", id: "foo"),
          "p",
          {Support.SimpleProvider, [trust_forwarded_headers: true]}
        )

      assert conn.private.ueberauth_request_options.trust_forwarded_headers == true
    end

    test "falls back to the application config" do
      conn =
        Ueberauth.run_request(conn(:get, "/auth/p", id: "foo"), "p", {Support.SimpleProvider, []},
          otp_app: :ueberauth_helpers_test
        )

      assert conn.private.ueberauth_request_options.trust_forwarded_headers == false
    end

    test "provider options take precedence over the application config" do
      conn =
        Ueberauth.run_request(
          conn(:get, "/auth/p", id: "foo"),
          "p",
          {Support.SimpleProvider, [trust_forwarded_headers: true]},
          otp_app: :ueberauth_helpers_test
        )

      assert conn.private.ueberauth_request_options.trust_forwarded_headers == true
    end
  end
end
