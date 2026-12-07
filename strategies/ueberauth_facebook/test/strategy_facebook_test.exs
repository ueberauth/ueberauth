defmodule Ueberauth.Strategy.FacebookTest do
  use ExUnit.Case, async: true

  alias Ueberauth.Strategy.Facebook

  defp info_for(user) do
    %Plug.Conn{}
    |> Plug.Conn.put_private(:facebook_user, user)
    |> Facebook.info()
  end

  test "token requests use the app's Graph API version" do
    assert Facebook.OAuth.client().token_url == "/oauth/access_token"
  end

  test "the default profile fields request the profile picture" do
    assert Facebook.default_options()[:profile_fields] =~ "picture.type(large)"
  end

  describe "info/1 image" do
    test "uses the picture URL returned with the profile" do
      user = %{"id" => "123", "picture" => %{"data" => %{"url" => "https://cdn.example/p.jpg"}}}

      assert info_for(user).image == "https://cdn.example/p.jpg"
    end

    test "falls back to the public picture URL without a picture field" do
      assert info_for(%{"id" => "123"}).image ==
               "https://graph.facebook.com/123/picture?type=large"
    end
  end
end
