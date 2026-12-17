defmodule Ueberauth.Strategy.TestEnvTest do
  # Not async: this changes the global Mix environment and the application
  # environment. ExUnit runs synchronous modules after all async ones.
  use ExUnit.Case, async: false

  import Plug.Test

  alias Ueberauth.Strategy.Test

  @routes Ueberauth.init()

  setup do
    original = Mix.env()
    Mix.env(:prod)

    on_exit(fn ->
      Mix.env(original)
      Application.delete_env(:ueberauth, Test)
    end)
  end

  test "the request phase raises outside the test environment" do
    assert_raise RuntimeError, ~r/only available in the test environment/, fn ->
      :get |> conn("/auth/test") |> Ueberauth.call(@routes)
    end
  end

  test "the callback phase raises outside the test environment" do
    assert_raise RuntimeError, ~r/only available in the test environment/, fn ->
      :get |> conn("/auth/test/callback") |> Ueberauth.call(@routes)
    end
  end

  test "enabled: true allows both phases outside the test environment" do
    Application.put_env(:ueberauth, Test, enabled: true)

    assert :get |> conn("/auth/test") |> Ueberauth.call(@routes) |> Map.fetch!(:status) == 302

    conn = :get |> conn("/auth/test/callback") |> Ueberauth.call(@routes)
    assert %Ueberauth.Auth{} = conn.assigns.ueberauth_auth
  end

  test "enabled: false does not allow it" do
    Application.put_env(:ueberauth, Test, enabled: false)

    assert_raise RuntimeError, fn -> :get |> conn("/auth/test") |> Ueberauth.call(@routes) end
  end
end
