defmodule Ueberauth.Strategy.IdentityTest do
  use ExUnit.Case
  use Plug.Test
  doctest Ueberauth.Strategy.Identity

  @router SpecRouter.init([])
  @secret_key_base String.duplicate("test-secret", 8)
  @state_cookie "ueberauth.state_param.identity_with_csrf"

  test "request phase" do
    conn =
      :get
      |> conn("/auth/identity")
      |> SpecRouter.call(@router)

    assert conn.resp_body == "identity request"
  end

  test "default callback phase" do
    opts = %{
      email: "foo@example.com",
      name: "Fred Flintstone",
      first_name: "Fred",
      last_name: "Flintstone",
      nickname: "freddy",
      phone: "555-555-5555",
      description: "Cave man",
      birthday: "1963-05-04",
      location: "Bedrock",
      password: "sekrit",
      password_confirmation: "sekrit"
    }

    conn = post_callback("/auth/identity/callback", opts)

    assert conn.resp_body == "identity callback"

    auth = conn.assigns.ueberauth_auth

    assert auth.provider == :identity
    assert auth.strategy == Ueberauth.Strategy.Identity
    assert auth.uid == opts.email

    info = auth.info
    assert info.email == opts.email
    assert info.name == opts.name
    assert info.first_name == opts.first_name
    assert info.last_name == opts.last_name
    assert info.nickname == opts.nickname
    assert info.phone == opts.phone
    assert info.location == opts.location
    assert info.description == opts.description
    assert info.birthday == opts.birthday

    creds = auth.credentials
    assert creds.other.password == opts.password
    assert creds.other.password_confirmation == opts.password_confirmation

    extra = auth.extra

    assert extra.raw_info["email"] == opts.email
    assert extra.raw_info["name"] == opts.name
    assert extra.raw_info["first_name"] == opts.first_name
    assert extra.raw_info["last_name"] == opts.last_name
    assert extra.raw_info["nickname"] == opts.nickname
    assert extra.raw_info["phone"] == opts.phone
    assert extra.raw_info["location"] == opts.location
    assert extra.raw_info["description"] == opts.description
    assert extra.raw_info["birthday"] == opts.birthday
  end

  test "overridden callback phase" do
    opts = %{
      "user[email]" => "foo@example.com",
      "user[name]" => "Fred Flintstone",
      "user[first_name]" => "Fred",
      "user[last_name]" => "Flintstone",
      "user[username]" => "freddy",
      "user[phone]" => "555-555-5555",
      "user[description]" => "Cave man",
      "user[birthday]" => "1963-05-04",
      "user[location]" => "Bedrock",
      "user[password]" => "sekrit",
      "user[password_confirmation]" => "sekrit"
    }

    conn = post_callback("/auth/identity_with_options/callback", opts)

    assert conn.resp_body == "identity_with_options callback"

    auth = conn.assigns.ueberauth_auth

    assert auth.provider == :identity_with_options
    assert auth.strategy == Ueberauth.Strategy.Identity
    assert auth.uid == Map.get(opts, "user[username]")

    info = auth.info
    assert info.email == Map.get(opts, "user[email]")
    assert info.name == Map.get(opts, "user[name]")
    assert info.first_name == Map.get(opts, "user[first_name]")
    assert info.last_name == Map.get(opts, "user[last_name]")
    assert info.nickname == Map.get(opts, "user[username]")
    assert info.phone == Map.get(opts, "user[phone]")
    assert info.location == Map.get(opts, "user[location]")
    assert info.description == Map.get(opts, "user[description]")
    assert info.birthday == Map.get(opts, "user[birthday]")
    assert auth.credentials.other.password == Map.get(opts, "user[password]")
  end

  test "callback phase with nested params" do
    opts = %{
      "data[attributes][email]" => "foo@example.com",
      "data[attributes][name]" => "Fred Flintstone",
      "data[attributes][first_name]" => "Fred",
      "data[attributes][last_name]" => "Flintstone",
      "data[attributes][nickname]" => "freddy",
      "data[attributes][phone]" => "555-555-5555",
      "data[attributes][description]" => "Cave man",
      "data[attributes][birthday]" => "1963-05-04",
      "data[attributes][location]" => "Bedrock",
      "data[attributes][password]" => "sekrit",
      "data[attributes][password_confirmation]" => "sekrit"
    }

    conn = post_callback("/auth/identity_with_nested_options/callback", opts)

    assert conn.resp_body == "identity_with_nested_options callback"

    auth = conn.assigns.ueberauth_auth

    assert auth.provider == :identity_with_nested_options
    assert auth.strategy == Ueberauth.Strategy.Identity
    assert auth.uid == Map.get(opts, "data[attributes][email]")

    info = auth.info
    assert info.email == Map.get(opts, "data[attributes][email]")
    assert info.name == Map.get(opts, "data[attributes][name]")
    assert info.first_name == Map.get(opts, "data[attributes][first_name]")
    assert info.last_name == Map.get(opts, "data[attributes][last_name]")
    assert info.nickname == Map.get(opts, "data[attributes][nickname]")
    assert info.phone == Map.get(opts, "data[attributes][phone]")
    assert info.location == Map.get(opts, "data[attributes][location]")
    assert info.description == Map.get(opts, "data[attributes][description]")
    assert info.birthday == Map.get(opts, "data[attributes][birthday]")
    assert auth.credentials.other.password == Map.get(opts, "data[attributes][password]")
  end

  test "scrub params" do
    opts = %{
      email: "foo@example.com",
      name: "",
      password: "sekrit"
    }

    conn = post_callback("/auth/identity/callback", opts)

    assert conn.resp_body == "identity callback"

    auth = conn.assigns.ueberauth_auth

    assert auth.provider == :identity
    assert auth.strategy == Ueberauth.Strategy.Identity
    assert auth.uid == opts.email

    info = auth.info
    assert info.email == opts.email
    assert info.name == nil

    extra = auth.extra
    assert extra.raw_info["email"] == opts.email
    assert extra.raw_info["name"] == opts.name
  end

  describe "extra.raw_info" do
    test "holds only the configured profile fields, without the password" do
      conn =
        post_callback("/auth/identity/callback",
          email: "foo@example.com",
          is_admin: "true",
          name: "Fred",
          password: "sekrit",
          password_confirmation: "sekrit"
        )

      auth = conn.assigns.ueberauth_auth

      assert auth.extra.raw_info == %{"email" => "foo@example.com", "name" => "Fred"}
      refute inspect(auth.extra) =~ "sekrit"
      assert auth.credentials.other.password == "sekrit"
      assert auth.credentials.other.password_confirmation == "sekrit"
    end

    test "holds only the configured fields from nested params" do
      conn =
        post_callback("/auth/identity_with_options/callback", %{
          "user[username]" => "freddy",
          "user[password]" => "sekrit",
          "user[role]" => "admin",
          "other" => "value"
        })

      auth = conn.assigns.ueberauth_auth

      assert auth.extra.raw_info == %{"username" => "freddy"}
      refute inspect(auth.extra) =~ "sekrit"
      assert auth.credentials.other.password == "sekrit"
    end
  end

  describe "non-string params" do
    test "a list or map in place of a profile field is ignored" do
      conn = post_callback("/auth/identity/callback", "email=foo%40example.com&name[a]=Fred&phone[]=555&password=sekrit")

      auth = conn.assigns.ueberauth_auth

      assert auth.uid == "foo@example.com"
      assert auth.info.name == nil
      assert auth.info.phone == nil
      assert auth.extra.raw_info == %{"email" => "foo@example.com"}
    end

    test "a list in place of the uid fails the callback" do
      conn = post_callback("/auth/identity/callback", "email[]=foo%40example.com&password=sekrit")

      assert [%{message_key: "missing_uid"}] = conn.assigns.ueberauth_failure.errors
    end

    test "a list in place of the password fails the callback" do
      conn = post_callback("/auth/identity/callback", "email=foo%40example.com&password[]=sekrit")

      assert [%{message_key: "missing_password"}] = conn.assigns.ueberauth_failure.errors
    end

    test "a string in place of the nested params fails the callback" do
      conn = post_callback("/auth/identity_with_options/callback", "user=freddy")

      assert [%{message_key: "missing_uid"}] = conn.assigns.ueberauth_failure.errors
    end

    test "a string in the middle of the nesting fails the callback" do
      for body <- ["data=x", "data[attributes]=x"] do
        conn = post_callback("/auth/identity_with_nested_options/callback", body)

        assert [%{message_key: "missing_uid"}] = conn.assigns.ueberauth_failure.errors
      end
    end
  end

  describe "required params" do
    test "a missing uid fails the callback" do
      conn = post_callback("/auth/identity/callback", password: "sekrit")

      assert conn.assigns[:ueberauth_auth] == nil
      assert [%{message_key: "missing_uid"}] = conn.assigns.ueberauth_failure.errors
    end

    test "a missing password fails the callback" do
      conn = post_callback("/auth/identity/callback", email: "foo@example.com")

      assert conn.assigns[:ueberauth_auth] == nil
      assert [%{message_key: "missing_password"}] = conn.assigns.ueberauth_failure.errors
    end

    test "a blank uid or password fails the callback even without scrubbing" do
      for {params, key} <- [
            {[email: " ", password: "sekrit"], "missing_uid"},
            {[email: "foo@example.com", password: ""], "missing_password"}
          ] do
        conn = post_callback("/auth/identity_without_scrub/callback", params)

        assert conn.assigns[:ueberauth_auth] == nil
        assert [%{message_key: ^key}] = conn.assigns.ueberauth_failure.errors
      end
    end
  end

  describe "callback method" do
    test "without callback_methods only POST is routed" do
      conn =
        post_callback("/auth/identity_without_methods/callback",
          email: "foo@example.com",
          password: "sekrit"
        )

      assert conn.assigns.ueberauth_auth.uid == "foo@example.com"

      query = URI.encode_query(email: "foo@example.com", password: "sekrit")

      conn =
        :get
        |> conn("/auth/identity_without_methods/callback?#{query}")
        |> SpecRouter.call(@router)

      assert conn.assigns == %{}
    end

    # Ueberauth 0.11 routes GET callbacks whatever the strategy's default.
    test "credentials sent by GET fail the callback by default" do
      conn =
        :get
        |> conn("/auth/identity/callback", email: "foo@example.com", password: "sekrit")
        |> Ueberauth.run_callback("identity", {Ueberauth.Strategy.Identity, []})

      assert conn.assigns[:ueberauth_auth] == nil
      assert [%{message_key: "invalid_method"}] = conn.assigns.ueberauth_failure.errors
    end

    test "callback_methods with GET accepts credentials by GET" do
      query = URI.encode_query(email: "foo@example.com", password: "sekrit")

      conn =
        :get
        |> conn("/auth/identity_with_get/callback?#{query}")
        |> SpecRouter.call(@router)

      assert conn.assigns.ueberauth_auth.uid == "foo@example.com"
    end
  end

  describe "ignores_csrf_attack: false" do
    test "request phase sets the state cookie and exposes the state" do
      conn = csrf_request()

      assert conn.resp_body == conn.private.ueberauth_state_param
      assert conn.resp_body != ""
      assert Map.has_key?(conn.resp_cookies, @state_cookie)
    end

    test "callback succeeds when the state matches the cookie" do
      request = csrf_request()
      conn = csrf_callback(request, state: request.private.ueberauth_state_param)

      assert conn.assigns.ueberauth_auth.uid == "foo@example.com"
    end

    test "callback fails when the state does not match the cookie" do
      conn = csrf_callback(csrf_request(), state: "wrong-state")

      assert conn.assigns[:ueberauth_auth] == nil
      assert [%{message_key: "csrf_attack"}] = conn.assigns.ueberauth_failure.errors
    end

    test "callback fails when the state is missing" do
      conn = csrf_callback(csrf_request(), [])

      assert conn.assigns[:ueberauth_auth] == nil
      assert [%{message_key: "csrf_attack"}] = conn.assigns.ueberauth_failure.errors
    end
  end

  test "the state check is off by default" do
    conn =
      :get
      |> conn("/auth/identity")
      |> SpecRouter.call(@router)

    assert conn.private[:ueberauth_state_param] == nil
    assert conn.resp_cookies == %{}
  end

  defp post_callback(path, params) do
    path
    |> post_conn(params)
    |> SpecRouter.call(@router)
  end

  defp post_conn(path, body) when is_binary(body) do
    :post
    |> conn(path, body)
    |> put_req_header("content-type", "application/x-www-form-urlencoded")
  end

  defp post_conn(path, params), do: post_conn(path, URI.encode_query(params))

  defp csrf_request do
    :get
    |> conn("/auth/identity_with_csrf")
    |> Map.put(:secret_key_base, @secret_key_base)
    |> SpecRouter.call(@router)
  end

  defp csrf_callback(request, params) do
    params = Keyword.merge([email: "foo@example.com", password: "sekrit"], params)

    "/auth/identity_with_csrf/callback"
    |> post_conn(params)
    |> Map.put(:secret_key_base, @secret_key_base)
    |> recycle_cookies(request)
    |> SpecRouter.call(@router)
  end
end
