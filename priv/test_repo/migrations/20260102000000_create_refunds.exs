defmodule Loaf.Test.Repo.Migrations.CreateRefunds do
  use Ecto.Migration

  def change do
    # A second grain with a different key type, for Multigrain tests.
    create table(:refunds, primary_key: false) do
      add :id, :uuid, primary_key: true
      add :customer_id, references(:customers, on_delete: :delete_all), null: false
      add :status, :string, null: false
      add :placed_on, :date, null: false
      add :total_cents, :integer, null: false
      timestamps(type: :utc_datetime)
    end
  end
end
