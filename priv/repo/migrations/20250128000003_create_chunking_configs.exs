defmodule ChunkingTest.Repo.Migrations.CreateChunkingConfigs do
  use Ecto.Migration

  def change do
    create table(:chunking_configs, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :name, :string, null: false
      add :description, :text
      add :strategy, :string, null: false, default: "semantic"
      add :max_chars, :integer, null: false, default: 1024
      add :overlap, :integer, null: false, default: 128
      add :options, :map, default: %{}
      add :is_preset, :boolean, default: false

      timestamps()
    end

    create unique_index(:chunking_configs, [:name])
    create index(:chunking_configs, [:strategy])
    create index(:chunking_configs, [:is_preset])
  end
end
