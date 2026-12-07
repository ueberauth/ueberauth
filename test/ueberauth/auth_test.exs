defmodule Ueberauth.AuthTest do
  use ExUnit.Case, async: true

  alias Ueberauth.Auth
  alias Ueberauth.Auth.Info

  defp auth(overrides \\ []) do
    struct(
      Auth,
      Keyword.merge([uid: "123", provider: :github, info: %Info{name: "Some name"}], overrides)
    )
  end

  describe "Auth.valid?/1" do
    test "is true with a uid, a provider and a named info" do
      assert Auth.valid?(auth())
    end

    for field <- [:uid, :provider, :info] do
      test "is false when #{field} is missing" do
        refute Auth.valid?(auth([{unquote(field), nil}]))
      end
    end

    test "is false when the info has no name" do
      refute Auth.valid?(auth(info: %Info{email: "email@foo.com"}))
    end

    test "is false for anything that is not an Auth struct" do
      refute Auth.valid?(nil)
      refute Auth.valid?(%{uid: "123", provider: :github, info: %Info{name: "Some name"}})
    end
  end

  describe "Info.valid?/1" do
    test "is true when the name is a string" do
      assert Info.valid?(%Info{name: "Some name"})
    end

    test "is false when the name is missing or not a string" do
      refute Info.valid?(%Info{})
      refute Info.valid?(%Info{name: :some_name})
    end

    test "is false for anything that is not an Info struct" do
      refute Info.valid?(nil)
      refute Info.valid?(%{name: "Some name"})
    end
  end
end
