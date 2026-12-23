import Config

config :ueberauth, Ueberauth,
  providers: [
    simple: {Support.SimpleCallback, []},
    redirector: {Support.Redirector, []},
    with_request_path: {Support.Redirector, [request_path: "/login"]},
    with_callback_path: {Support.SimpleCallback, [callback_path: "/login_callback"]},
    with_callback_path_trailing_slash:
      {Support.SimpleCallback, [callback_path: "/trailing_slash_callback/"]},
    using_default_options: {Support.DefaultOptions, []},
    using_custom_options: {Support.DefaultOptions, [the_uid: "custom uid"]},
    with_errors: {Support.WithErrors, []},
    single_use_code: {Support.SingleUseCode, []},
    test: {Ueberauth.Strategy.Test, []},
    test_with_defaults:
      {Ueberauth.Strategy.Test, [uid: "configured-uid", info: %{email: "configured@example.com"}]},
    post_callback: {Support.SimpleCallback, [callback_methods: ["POST"]]},
    post_by_default: {Support.PostByDefault, []},
    post_by_default_with_get: {Support.PostByDefault, [callback_methods: ["get"]]},
    post_callback_and_same_request_path:
      {Support.SimpleCallback,
       [
         callback_methods: ["POST"],
         request_path: "/auth/post_callback_and_same_request_path",
         callback_path: "/auth/post_callback_and_same_request_path"
       ]}
  ]
