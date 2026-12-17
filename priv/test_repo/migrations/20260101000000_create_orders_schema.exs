defmodule QueryTables.Test.Repo.Migrations.CreateOrdersSchema do
  use Ecto.Migration

  def change do
    create table(:customers) do
      add :name, :string, null: false
      add :email, :string, null: false
      # Nullable on purpose: nullable sort keys are the interesting case for cursors.
      add :region, :string
      timestamps(type: :utc_datetime)
    end

    create unique_index(:customers, [:email])

    create table(:orders) do
      add :customer_id, references(:customers, on_delete: :delete_all), null: false
      add :status, :string, null: false
      add :placed_on, :date, null: false
      timestamps(type: :utc_datetime)
    end

    create index(:orders, [:customer_id])
    create index(:orders, [:status])

    create table(:order_items) do
      add :order_id, references(:orders, on_delete: :delete_all), null: false
      add :sku, :string, null: false
      add :quantity, :integer, null: false
      add :unit_price_cents, :integer, null: false
      timestamps(type: :utc_datetime)
    end

    create index(:order_items, [:order_id])
  end
end
