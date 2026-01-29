defmodule ChunkingTest.Repo.Migrations.CreateEmbeddingConfigs do
  use Ecto.Migration

  def change do
    create table(:embedding_configs, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :name, :string, null: false
      add :description, :text
      add :provider, :string, null: false, default: "ollama"
      add :model, :string, null: false
      add :dimensions, :integer, null: false
      add :base_url, :string
      add :options, :map, default: %{}
      add :is_preset, :boolean, default: false

      timestamps()
    end

    create unique_index(:embedding_configs, [:name])
    create index(:embedding_configs, [:provider])
    create index(:embedding_configs, [:model])
    create index(:embedding_configs, [:is_preset])
  end
end
