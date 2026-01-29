defmodule ChunkingTest.Repo.Migrations.CreateSearchBenchmarks do
  use Ecto.Migration

  def change do
    create table(:search_benchmarks, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :name, :string, null: false
      add :description, :text
      add :search_method, :string, null: false
      add :chunking_config_id, references(:chunking_configs, type: :binary_id, on_delete: :restrict)
      add :embedding_config_id, references(:embedding_configs, type: :binary_id, on_delete: :restrict)
      add :query_count, :integer
      add :avg_latency_ms, :float
      add :p50_latency_ms, :float
      add :p95_latency_ms, :float
      add :p99_latency_ms, :float
      add :precision_at_k, :map, default: %{}
      add :recall_at_k, :map, default: %{}
      add :ndcg_at_k, :map, default: %{}
      add :mrr, :float
      add :parameters, :map, default: %{}
      add :raw_results, :map, default: %{}

      timestamps()
    end

    create index(:search_benchmarks, [:name])
    create index(:search_benchmarks, [:search_method])
    create index(:search_benchmarks, [:chunking_config_id])
    create index(:search_benchmarks, [:embedding_config_id])
    create index(:search_benchmarks, [:inserted_at])
  end
end
