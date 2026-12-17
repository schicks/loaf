defmodule Mesa.Test.Repo do
  @moduledoc false
  use Ecto.Repo, otp_app: :mesa, adapter: Ecto.Adapters.Postgres
end
