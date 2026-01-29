defmodule ChunkingTest.Benchmark.Runner do
  @moduledoc """
  Executes benchmarks and collects results.
  """

  require Logger

  import Ecto.Query

  alias ChunkingTest.Repo
  alias ChunkingTest.Schemas.{GroundTruthQuery, SearchBenchmark}
  alias ChunkingTest.Search
  alias ChunkingTest.Benchmark.Metrics

  @type benchmark_result :: %{
          method: atom(),
          query_count: non_neg_integer(),
          latency_stats: map(),
          precision_at_k: map(),
          recall_at_k: map(),
          ndcg_at_k: map(),
          mrr: float(),
          map: float()
        }

  @doc """
  Runs a benchmark against ground truth queries.

  ## Options
    * `:methods` - Search methods to benchmark (default: [:bm25, :vector, :hybrid])
    * `:k_values` - K values for P@K, R@K, NDCG@K (default: [1, 3, 5, 10])
    * `:top_k` - Number of results to retrieve per query (default: 10)
    * `:embedding_config` - Embedding config for vector/hybrid search
    * `:chunking_config_id` - Filter to specific chunking config
    * `:query_ids` - Specific query IDs to benchmark (default: all)
    * `:save_results` - Save benchmark results to database (default: true)
    * `:name` - Name for saved benchmark results

  ## Examples

      {:ok, results} = ChunkingTest.Benchmark.Runner.run()
      {:ok, results} = ChunkingTest.Benchmark.Runner.run(methods: [:bm25, :hybrid])
  """
  @spec run(keyword()) :: {:ok, [benchmark_result()]} | {:error, term()}
  def run(opts \\ []) do
    methods = Keyword.get(opts, :methods, [:bm25, :vector, :hybrid])
    k_values = Keyword.get(opts, :k_values, [1, 3, 5, 10])
    top_k = Keyword.get(opts, :top_k, max(Enum.max(k_values), 10))
    save_results = Keyword.get(opts, :save_results, true)

    Logger.info("Starting benchmark run: methods=#{inspect(methods)}, k_values=#{inspect(k_values)}")
    start_time = System.monotonic_time(:millisecond)

    queries = load_ground_truth_queries(opts)

    if Enum.empty?(queries) do
      Logger.warning("No ground truth queries found for benchmark")
      {:error, :no_ground_truth_queries}
    else
      Logger.info("Running benchmark with #{length(queries)} ground truth queries")

      results =
        Enum.map(methods, fn method ->
          Logger.debug("Benchmarking method: #{method}")
          run_method_benchmark(method, queries, top_k, k_values, opts)
        end)

      if save_results do
        Logger.debug("Saving benchmark results to database")
        Enum.each(results, &save_benchmark_result(&1, opts))
      end

      elapsed = System.monotonic_time(:millisecond) - start_time
      Logger.info("Benchmark run complete in #{elapsed}ms: #{length(results)} method results")

      {:ok, results}
    end
  end

  @doc """
  Runs a single query benchmark (useful for testing).
  """
  @spec run_single(String.t(), keyword()) :: {:ok, map()} | {:error, term()}
  def run_single(query_text, opts \\ []) do
    methods = Keyword.get(opts, :methods, [:bm25, :vector, :hybrid])
    top_k = Keyword.get(opts, :top_k, 10)

    Logger.debug("Running single query benchmark: \"#{String.slice(query_text, 0, 50)}...\"")

    results =
      Enum.map(methods, fn method ->
        {elapsed, result} =
          :timer.tc(fn ->
            Search.search(query_text, method: method, top_k: top_k)
          end)

        case result do
          {:ok, search_results} ->
            Logger.debug("Method #{method}: #{length(search_results)} results in #{Float.round(elapsed / 1000.0, 2)}ms")

            {method,
             %{
               results: search_results,
               latency_ms: elapsed / 1000.0
             }}

          {:error, reason} ->
            Logger.warning("Method #{method} failed: #{inspect(reason)}")
            {method, {:error, reason}}
        end
      end)
      |> Map.new()

    {:ok, results}
  end

  @doc """
  Compares configurations by running benchmarks with different settings.
  """
  @spec compare_configs([{binary(), binary()}], keyword()) :: {:ok, map()} | {:error, term()}
  def compare_configs(config_pairs, opts \\ []) do
    Logger.info("Comparing #{length(config_pairs)} configuration pairs")
    start_time = System.monotonic_time(:millisecond)

    results =
      Enum.map(config_pairs, fn {chunking_config_id, embedding_config_id} ->
        Logger.debug("Testing config pair: chunking=#{chunking_config_id}, embedding=#{embedding_config_id}")

        config_opts =
          opts
          |> Keyword.put(:chunking_config_id, chunking_config_id)
          |> Keyword.put(:embedding_config, embedding_config_id)
          |> Keyword.put(:save_results, false)

        case run(config_opts) do
          {:ok, result} ->
            {%{chunking: chunking_config_id, embedding: embedding_config_id}, result}

          {:error, reason} ->
            Logger.warning("Config pair failed: #{inspect(reason)}")
            {%{chunking: chunking_config_id, embedding: embedding_config_id}, {:error, reason}}
        end
      end)
      |> Map.new()

    elapsed = System.monotonic_time(:millisecond) - start_time
    Logger.info("Config comparison complete in #{elapsed}ms")

    {:ok, results}
  end

  # Private functions

  defp load_ground_truth_queries(opts) do
    query_ids = Keyword.get(opts, :query_ids)

    base_query =
      from(q in GroundTruthQuery,
        preload: [:relevances]
      )

    query =
      if query_ids do
        from(q in base_query, where: q.id in ^query_ids)
      else
        base_query
      end

    Repo.all(query)
  end

  defp run_method_benchmark(method, queries, top_k, k_values, opts) do
    search_opts = [
      method: method,
      top_k: top_k,
      embedding_config: opts[:embedding_config],
      chunking_config_id: opts[:chunking_config_id]
    ]

    {query_results, latencies} =
      Enum.map(queries, fn query ->
        {elapsed, result} =
          :timer.tc(fn ->
            Search.search(query.query_text, search_opts)
          end)

        latency_ms = elapsed / 1000.0

        case result do
          {:ok, search_results} ->
            retrieved_ids = Enum.map(search_results, & &1.chunk.id)

            {relevant_ids, relevance_scores} = extract_relevance(query.relevances)

            metrics = Metrics.compute_all(retrieved_ids, relevant_ids, relevance_scores, k_values)

            {{:ok, metrics}, latency_ms}

          {:error, reason} ->
            {{:error, reason}, latency_ms}
        end
      end)
      |> Enum.unzip()

    # Aggregate metrics
    successful_results =
      query_results
      |> Enum.filter(&match?({:ok, _}, &1))
      |> Enum.map(fn {:ok, m} -> m end)

    if Enum.empty?(successful_results) do
      %{
        method: method,
        query_count: 0,
        error: :all_queries_failed,
        latency_stats: Metrics.latency_stats(latencies)
      }
    else
      aggregated = aggregate_metrics(successful_results, k_values)
      latency_stats = Metrics.latency_stats(latencies)

      %{
        method: method,
        query_count: length(successful_results),
        latency_stats: latency_stats,
        precision_at_k: aggregated.precision_at_k,
        recall_at_k: aggregated.recall_at_k,
        ndcg_at_k: aggregated.ndcg_at_k,
        mrr: aggregated.mrr,
        map: aggregated.map
      }
    end
  end

  defp extract_relevance(relevances) do
    relevant_ids =
      relevances
      |> Enum.filter(&(&1.relevance_score > 0.5))
      |> Enum.map(& &1.chunk_id)
      |> MapSet.new()

    relevance_scores =
      relevances
      |> Enum.map(&{&1.chunk_id, &1.relevance_score})
      |> Map.new()

    {relevant_ids, relevance_scores}
  end

  defp aggregate_metrics(results, k_values) do
    count = length(results)

    precision_at_k =
      for k <- k_values, into: %{} do
        avg = Enum.sum(Enum.map(results, & &1.precision_at_k[k])) / count
        {k, avg}
      end

    recall_at_k =
      for k <- k_values, into: %{} do
        avg = Enum.sum(Enum.map(results, & &1.recall_at_k[k])) / count
        {k, avg}
      end

    ndcg_at_k =
      for k <- k_values, into: %{} do
        avg = Enum.sum(Enum.map(results, & &1.ndcg_at_k[k])) / count
        {k, avg}
      end

    mrr = Enum.sum(Enum.map(results, & &1.mrr)) / count
    map = Enum.sum(Enum.map(results, & &1.map)) / count

    %{
      precision_at_k: precision_at_k,
      recall_at_k: recall_at_k,
      ndcg_at_k: ndcg_at_k,
      mrr: mrr,
      map: map
    }
  end

  defp save_benchmark_result(result, opts) do
    name = Keyword.get(opts, :name, "benchmark_#{DateTime.utc_now() |> DateTime.to_iso8601()}")

    attrs = %{
      name: "#{name}_#{result.method}",
      search_method: to_string(result.method),
      chunking_config_id: opts[:chunking_config_id],
      embedding_config_id: opts[:embedding_config],
      query_count: result.query_count,
      avg_latency_ms: result.latency_stats[:avg],
      p50_latency_ms: result.latency_stats[:p50],
      p95_latency_ms: result.latency_stats[:p95],
      p99_latency_ms: result.latency_stats[:p99],
      precision_at_k: stringify_keys(result[:precision_at_k] || %{}),
      recall_at_k: stringify_keys(result[:recall_at_k] || %{}),
      ndcg_at_k: stringify_keys(result[:ndcg_at_k] || %{}),
      mrr: result[:mrr],
      parameters: %{
        k_values: opts[:k_values] || [1, 3, 5, 10],
        top_k: opts[:top_k] || 10
      },
      raw_results: %{}
    }

    %SearchBenchmark{}
    |> SearchBenchmark.changeset(attrs)
    |> Repo.insert()
  end

  defp stringify_keys(map) do
    map
    |> Enum.map(fn {k, v} -> {to_string(k), v} end)
    |> Map.new()
  end
end
