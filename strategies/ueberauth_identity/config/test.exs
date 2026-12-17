import Config

config :ueberauth, Ueberauth,
  providers: [
    identity: {Ueberauth.Strategy.Identity, [callback_methods: ["POST"]]},
    identity_with_csrf: {Ueberauth.Strategy.Identity, [callback_methods: ["POST"], ignores_csrf_attack: false]},
    identity_with_get: {Ueberauth.Strategy.Identity, [callback_methods: ["GET", "POST"]]},
    identity_without_methods: {Ueberauth.Strategy.Identity, []},
    identity_without_scrub: {Ueberauth.Strategy.Identity, [callback_methods: ["POST"], scrub_params: false]},
    identity_with_options: {
      Ueberauth.Strategy.Identity,
      [
        callback_methods: ["POST"],
        nickname_field: :username,
        param_nesting: "user",
        uid_field: :username
      ]
    },
    identity_with_nested_options: {
      Ueberauth.Strategy.Identity,
      [
        callback_methods: ["POST"],
        param_nesting: ["data", "attributes"]
      ]
    }
  ]
