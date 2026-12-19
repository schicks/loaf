defmodule Loaf.Test.Repo.Migrations.AddApproverToRefunds do
  use Ecto.Migration

  def change do
    # An internal field that orders have no counterpart for, a Multigrain Detail.
    alter table(:refunds) do
      add :approver, :string
    end
  end
end
