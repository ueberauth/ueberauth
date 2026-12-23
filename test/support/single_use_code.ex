defmodule Support.SingleUseCode do
  @moduledoc false

  # Accepts one callback per process, like a provider that rejects a used code.
  use Ueberauth.Strategy, ignores_csrf_attack: true

  def uid(_conn), do: "single-use-uid"

  def handle_callback!(conn) do
    if Process.put(__MODULE__, :used) do
      set_errors!(conn, [error("bad_verification_code", "The code was already used")])
    else
      conn
    end
  end
end
