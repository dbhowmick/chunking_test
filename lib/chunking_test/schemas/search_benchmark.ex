defmodule ChunkingTest.Schemas.SearchBenchmark do
  @moduledoc """
  Schema for storing search benchmark results.
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias ChunkingTest.Schemas.{ChunkingConfig, EmbeddingConfig}

  @type t :: %__MODULE__{
          id: binary() | nil,
          name: String.t() | nil,
          description: String.t() | nil,
          search_method: String.t() | nil,
          query_count: integer() | nil,
          avg_latency_ms: float() | nil,
          p50_latency_ms: float() | nil,
          p95_latency_ms: float() | nil,
          p99_latency_ms: float() | nil,
          precision_at_k: map(),
          recall_at_k: map(),
          ndcg_at_k: map(),
          mrr: float() | nil,
          parameters: map(),
          raw_results: map(),
          chunking_config_id: binary() | nil,
          chunking_config: ChunkingConfig.t() | Ecto.Association.NotLoaded.t() | nil,
          embedding_config_id: binary() | nil,
          embedding_config: EmbeddingConfig.t() | Ecto.Association.NotLoaded.t() | nil,
          inserted_at: DateTime.t() | nil,
          updated_at: DateTime.t() | nil
        }

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  @search_methods ~w(bm25 vector hybrid)

  schema "search_benchmarks" do
    field(:name, :string)
    field(:description, :string)
    field(:search_method, :string)
    field(:query_count, :integer)
    field(:avg_latency_ms, :float)
    field(:p50_latency_ms, :float)
    field(:p95_latency_ms, :float)
    field(:p99_latency_ms, :float)
    field(:precision_at_k, :map, default: %{})
    field(:recall_at_k, :map, default: %{})
    field(:ndcg_at_k, :map, default: %{})
    field(:mrr, :float)
    field(:parameters, :map, default: %{})
    field(:raw_results, :map, default: %{})

    belongs_to(:chunking_config, ChunkingConfig)
    belongs_to(:embedding_config, EmbeddingConfig)

    timestamps()
  end

  @required_fields ~w(name search_method)a
  @optional_fields ~w(description chunking_config_id embedding_config_id query_count
                      avg_latency_ms p50_latency_ms p95_latency_ms p99_latency_ms
                      precision_at_k recall_at_k ndcg_at_k mrr parameters raw_results)a

  def changeset(benchmark, attrs) do
    benchmark
    |> cast(attrs, @required_fields ++ @optional_fields)
    |> validate_required(@required_fields)
    |> validate_inclusion(:search_method, @search_methods)
    |> foreign_key_constraint(:chunking_config_id)
    |> foreign_key_constraint(:embedding_config_id)
  end
end
