defmodule Support.PostByDefault do
  @moduledoc false

  use Ueberauth.Strategy, callback_methods: ["POST"], ignores_csrf_attack: true
  use Support.Mixins
end
