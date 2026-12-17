defmodule Ueberauth.ConfigTest do
  # Not async: temporarily changes the global :ueberauth config.
  use ExUnit.Case, async: false

  import Plug.Test

  setup do
    config = Application.fetch_env!(:ueberauth, Ueberauth)
    on_exit(fn -> Application.put_env(:ueberauth, Ueberauth, config) end)
    %{config: config}
  end

  test "call/2 raises a descriptive error when no providers are configured", %{config: config} do
    options = Ueberauth.init()
    Application.put_env(:ueberauth, Ueberauth, Keyword.delete(config, :providers))

    assert_raise ArgumentError, ~r/no Ueberauth providers are configured/, fn ->
      Ueberauth.call(conn(:get, "/auth/simple"), options)
    end
  end

  test "call/2 reads provider config set after init/1", %{config: config} do
    # Phoenix may run init/1 at compile time, before config/runtime.exs is loaded.
    options = Ueberauth.init()

    Application.put_env(:ueberauth, Ueberauth,
      providers: [late: {Ueberauth.Strategy.Test, [uid: "runtime-uid"]}]
    )

    conn = Ueberauth.call(conn(:get, "/auth/late/callback"), options)
    assert Ueberauth.auth(conn).uid == "runtime-uid"

    Application.put_env(:ueberauth, Ueberauth, config)
    assert Ueberauth.call(conn(:get, "/auth/late/callback"), options).assigns == %{}
  end

  test "init/1 does not read the application config" do
    assert Ueberauth.init(providers: [:simple], base_path: "/login", other: :ignored) ==
             %{providers: [:simple], base_path: "/login"}
  end

  test "call/2 still accepts a list of routes" do
    routes = Ueberauth.routes()
    conn = Ueberauth.call(conn(:get, "/auth/test/callback"), routes)
    assert Ueberauth.auth(conn).uid == "test-uid"
  end

  test "routes/1 only builds routes for the providers listed in the :providers option" do
    paths = for {{path, _method}, _mfa} <- Ueberauth.routes(providers: [:test]), do: path

    assert paths == ["/auth/test", "/auth/test/callback"]
  end

  describe "callback methods" do
    test "default to GET" do
      assert callback_methods(:simple) == ["GET"]
    end

    test "come from the strategy's default options when the provider sets none" do
      assert callback_methods(:post_by_default) == ["POST"]
    end

    test "come from the provider options over the strategy's default" do
      assert callback_methods(:post_by_default_with_get) == ["GET"]
    end
  end

  describe "json_library/1" do
    setup do
      on_exit(fn ->
        Application.delete_env(:ueberauth, :json_library)
        Application.delete_env(:ueberauth_config_test, Ueberauth)
      end)
    end

    test "defaults to Jason" do
      assert Ueberauth.json_library() == Jason
    end

    test "reads the library from the :ueberauth application config" do
      Application.put_env(:ueberauth, :json_library, Poison)
      assert Ueberauth.json_library() == Poison
    end

    test "reads the library from the per-app config" do
      Application.put_env(:ueberauth_config_test, Ueberauth, json_library: Poison)
      assert Ueberauth.json_library(:ueberauth_config_test) == Poison
    end
  end

  defp callback_methods(provider) do
    for {{"/auth/" <> path, method}, _mfa} <- Ueberauth.routes(providers: [provider]),
        String.ends_with?(path, "/callback"),
        do: method
  end
end
