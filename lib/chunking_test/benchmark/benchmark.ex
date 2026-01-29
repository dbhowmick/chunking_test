defmodule ChunkingTest.Benchmark do
  @moduledoc """
  Main coordinator for benchmarking search methods and configurations.
  """

  require Logger

  import Ecto.Query

  alias ChunkingTest.Repo
  alias ChunkingTest.Schemas.{GroundTruthQuery, GroundTruthRelevance, SearchBenchmark}
  alias ChunkingTest.Benchmark.Runner

  @doc """
  Runs a benchmark against ground truth queries.

  See `ChunkingTest.Benchmark.Runner.run/1` for options.
  """
  @spec run(keyword()) :: {:ok, [map()]} | {:error, term()}
  def run(opts \\ []), do: Runner.run(opts)

  @doc """
  Runs a single query benchmark.

  See `ChunkingTest.Benchmark.Runner.run_single/2` for options.
  """
  @spec run_single(String.t(), keyword()) :: {:ok, map()} | {:error, term()}
  def run_single(query, opts \\ []), do: Runner.run_single(query, opts)

  @doc """
  Compares different configurations.

  See `ChunkingTest.Benchmark.Runner.compare_configs/2` for options.
  """
  @spec compare_configs([{binary(), binary()}], keyword()) :: {:ok, map()} | {:error, term()}
  def compare_configs(config_pairs, opts \\ []), do: Runner.compare_configs(config_pairs, opts)

  @doc """
  Creates a ground truth query with relevance judgments.

  ## Examples

      {:ok, query} = ChunkingTest.Benchmark.create_ground_truth(
        "What is machine learning?",
        [
          {chunk_id_1, 1.0, "highly relevant"},
          {chunk_id_2, 0.7, "relevant"},
          {chunk_id_3, 0.3, "marginally relevant"}
        ]
      )
  """
  @spec create_ground_truth(String.t(), [{binary(), float(), String.t() | nil}], keyword()) ::
          {:ok, GroundTruthQuery.t()} | {:error, term()}
  def create_ground_truth(query_text, relevances, opts \\ []) do
    Logger.info("Creating ground truth query: \"#{String.slice(query_text, 0, 50)}...\" with #{length(relevances)} relevance judgments")

    query_attrs = %{
      query_text: query_text,
      description: opts[:description],
      category: opts[:category],
      difficulty: opts[:difficulty]
    }

    result =
      Repo.transaction(fn ->
        {:ok, query} =
          %GroundTruthQuery{}
          |> GroundTruthQuery.changeset(query_attrs)
          |> Repo.insert()

        Enum.each(relevances, fn {chunk_id, score, notes} ->
          {:ok, _} =
            %GroundTruthRelevance{}
            |> GroundTruthRelevance.changeset(%{
              query_id: query.id,
              chunk_id: chunk_id,
              relevance_score: score,
              relevance_label: GroundTruthRelevance.score_to_label(score),
              notes: notes
            })
            |> Repo.insert()
        end)

        Repo.preload(query, :relevances)
      end)

    case result do
      {:ok, query} ->
        Logger.debug("Ground truth query created: #{query.id}")
        {:ok, query}

      {:error, reason} ->
        Logger.error("Failed to create ground truth query: #{inspect(reason)}")
        {:error, reason}
    end
  end

  @doc """
  Lists all benchmark results with optional filtering.

  ## Options
    * `:search_method` - Filter by method (:bm25, :vector, :hybrid)
    * `:limit` - Maximum results to return
    * `:order_by` - Field to order by (default: :inserted_at)
  """
  @spec list_benchmarks(keyword()) :: [SearchBenchmark.t()]
  def list_benchmarks(opts \\ []) do
    search_method = opts[:search_method] && to_string(opts[:search_method])
    limit = opts[:limit] || 50
    order_by = opts[:order_by] || :inserted_at

    base_query =
      from(b in SearchBenchmark,
        order_by: [desc: ^order_by],
        limit: ^limit,
        preload: [:chunking_config, :embedding_config]
      )

    query =
      if search_method do
        from(b in base_query, where: b.search_method == ^search_method)
      else
        base_query
      end

    Repo.all(query)
  end

  @doc """
  Gets a benchmark result by ID.
  """
  @spec get_benchmark(binary()) :: SearchBenchmark.t() | nil
  def get_benchmark(id) do
    Repo.get(SearchBenchmark, id)
    |> Repo.preload([:chunking_config, :embedding_config])
  end

  @doc """
  Deletes a benchmark result.
  """
  @spec delete_benchmark(binary()) :: {:ok, SearchBenchmark.t()} | {:error, term()}
  def delete_benchmark(id) do
    case Repo.get(SearchBenchmark, id) do
      nil -> {:error, :not_found}
      benchmark -> Repo.delete(benchmark)
    end
  end

  @doc """
  Lists all ground truth queries.
  """
  @spec list_ground_truth_queries(keyword()) :: [GroundTruthQuery.t()]
  def list_ground_truth_queries(opts \\ []) do
    limit = opts[:limit] || 100
    category = opts[:category]

    base_query =
      from(q in GroundTruthQuery,
        order_by: [desc: :inserted_at],
        limit: ^limit,
        preload: [:relevances]
      )

    query =
      if category do
        from(q in base_query, where: q.category == ^category)
      else
        base_query
      end

    Repo.all(query)
  end

  @doc """
  Generates a summary report comparing benchmark results.
  """
  @spec generate_report([binary()]) :: map()
  def generate_report(benchmark_ids) do
    Logger.info("Generating benchmark report for #{length(benchmark_ids)} benchmarks")

    benchmarks =
      from(b in SearchBenchmark,
        where: b.id in ^benchmark_ids,
        preload: [:chunking_config, :embedding_config]
      )
      |> Repo.all()

    Logger.debug("Found #{length(benchmarks)} benchmarks for report")

    report = %{
      benchmarks: Enum.map(benchmarks, &format_benchmark_summary/1),
      comparison: compare_benchmarks(benchmarks),
      generated_at: DateTime.utc_now()
    }

    Logger.info("Benchmark report generated with #{length(report.benchmarks)} entries")
    report
  end

  # Private functions

  defp format_benchmark_summary(benchmark) do
    %{
      id: benchmark.id,
      name: benchmark.name,
      method: benchmark.search_method,
      query_count: benchmark.query_count,
      avg_latency_ms: benchmark.avg_latency_ms,
      mrr: benchmark.mrr,
      precision_at_5:
        get_in(benchmark.precision_at_k, ["5"]) || get_in(benchmark.precision_at_k, [5]),
      recall_at_5: get_in(benchmark.recall_at_k, ["5"]) || get_in(benchmark.recall_at_k, [5]),
      ndcg_at_5: get_in(benchmark.ndcg_at_k, ["5"]) || get_in(benchmark.ndcg_at_k, [5]),
      chunking_config: benchmark.chunking_config && benchmark.chunking_config.name,
      embedding_config: benchmark.embedding_config && benchmark.embedding_config.name
    }
  end

  defp compare_benchmarks([]), do: %{}

  defp compare_benchmarks(benchmarks) do
    by_method =
      benchmarks
      |> Enum.group_by(& &1.search_method)
      |> Enum.map(fn {method, benches} ->
        avg_mrr = Enum.sum(Enum.map(benches, & &1.mrr)) / length(benches)
        avg_latency = Enum.sum(Enum.map(benches, & &1.avg_latency_ms)) / length(benches)

        {method,
         %{
           count: length(benches),
           avg_mrr: avg_mrr,
           avg_latency_ms: avg_latency
         }}
      end)
      |> Map.new()

    best_mrr =
      benchmarks
      |> Enum.max_by(& &1.mrr, fn -> nil end)
      |> then(fn b -> b && %{id: b.id, name: b.name, mrr: b.mrr} end)

    fastest =
      benchmarks
      |> Enum.min_by(& &1.avg_latency_ms, fn -> nil end)
      |> then(fn b -> b && %{id: b.id, name: b.name, avg_latency_ms: b.avg_latency_ms} end)

    %{
      by_method: by_method,
      best_mrr: best_mrr,
      fastest: fastest
    }
  end
end
