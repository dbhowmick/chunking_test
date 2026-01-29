defmodule ChunkingTest.Search.HybridSearch do
  @moduledoc """
  Hybrid search combining BM25 and vector similarity.

  Uses weighted combination of normalized scores:
  - BM25 normalized: 1 / (1 + abs(bm25_score))
  - Vector similarity: 1 - cosine_distance

  Final score = alpha * vector_score + (1-alpha) * bm25_score
  """

  require Logger

  alias ChunkingTest.Search.{BM25, VectorSearch}
  alias ChunkingTest.Schemas.Chunk

  @type search_result :: %{
          chunk: Chunk.t(),
          bm25_score: float() | nil,
          vector_score: float() | nil,
          hybrid_score: float(),
          rank: non_neg_integer()
        }

  @default_alpha 0.5

  @doc """
  Searches using both BM25 and vector similarity with weighted combination.

  ## Options
    * `:top_k` - Number of results to return (default: 10)
    * `:alpha` - Weight for vector score (0-1, default: 0.5)
              - alpha=1.0 means pure vector search
              - alpha=0.0 means pure BM25
              - alpha=0.5 means equal weight
    * `:embedding_config` - Embedding config name or struct
    * `:document_ids` - Filter to specific documents
    * `:chunking_config_id` - Filter to specific chunking config
    * `:fusion_k` - Reciprocal rank fusion parameter (default: 60)
    * `:method` - Combination method: :weighted (default), :rrf (reciprocal rank fusion)

  ## Examples

      {:ok, results} = ChunkingTest.Search.HybridSearch.search("machine learning")
      {:ok, results} = ChunkingTest.Search.HybridSearch.search("neural networks", alpha: 0.7)
  """
  @spec search(String.t(), keyword()) :: {:ok, [search_result()]} | {:error, term()}
  def search(query_text, opts \\ []) do
    top_k = Keyword.get(opts, :top_k, 10)
    alpha = Keyword.get(opts, :alpha, @default_alpha)
    method = Keyword.get(opts, :method, :weighted)

    Logger.debug("Hybrid search: query=\"#{String.slice(query_text, 0, 50)}...\", alpha=#{alpha}, method=#{method}")
    start_time = System.monotonic_time(:millisecond)

    # Fetch more results from each method to ensure good coverage
    fetch_k = top_k * 3

    bm25_opts = Keyword.put(opts, :top_k, fetch_k)
    vector_opts = Keyword.put(opts, :top_k, fetch_k)

    with {:ok, bm25_results} <- BM25.search(query_text, bm25_opts),
         {:ok, vector_results} <- VectorSearch.search(query_text, vector_opts) do
      Logger.debug("Hybrid search: BM25 returned #{length(bm25_results)}, Vector returned #{length(vector_results)} results")

      combined =
        case method do
          :rrf ->
            fusion_k = Keyword.get(opts, :fusion_k, 60)
            Logger.debug("Using Reciprocal Rank Fusion with k=#{fusion_k}")
            reciprocal_rank_fusion(bm25_results, vector_results, fusion_k)

          :weighted ->
            Logger.debug("Using weighted combination with alpha=#{alpha}")
            weighted_combination(bm25_results, vector_results, alpha)
        end

      results =
        combined
        |> Enum.sort_by(& &1.hybrid_score, :desc)
        |> Enum.take(top_k)
        |> Enum.with_index(1)
        |> Enum.map(fn {result, rank} -> Map.put(result, :rank, rank) end)

      elapsed = System.monotonic_time(:millisecond) - start_time
      Logger.debug("Hybrid search complete: #{length(results)} results in #{elapsed}ms")

      {:ok, results}
    else
      {:error, reason} ->
        Logger.error("Hybrid search failed: #{inspect(reason)}")
        {:error, reason}
    end
  end

  @doc """
  Searches with document preloading.
  """
  @spec search_with_documents(String.t(), keyword()) ::
          {:ok, [search_result()]} | {:error, term()}
  def search_with_documents(query_text, opts \\ []) do
    case search(query_text, opts) do
      {:ok, results} ->
        results_with_docs =
          Enum.map(results, fn result ->
            chunk = ChunkingTest.Repo.preload(result.chunk, :document)
            %{result | chunk: chunk}
          end)

        {:ok, results_with_docs}

      error ->
        error
    end
  end

  # Private functions

  defp weighted_combination(bm25_results, vector_results, alpha) do
    # Build maps by chunk_id
    bm25_by_id =
      bm25_results
      |> Enum.map(fn r -> {r.chunk.id, r.normalized_score} end)
      |> Map.new()

    vector_by_id =
      vector_results
      |> Enum.map(fn r -> {r.chunk.id, r.similarity} end)
      |> Map.new()

    # Get all unique chunk IDs
    all_chunk_ids =
      MapSet.union(
        MapSet.new(Map.keys(bm25_by_id)),
        MapSet.new(Map.keys(vector_by_id))
      )

    # Build chunk map for lookup
    chunk_map =
      (bm25_results ++ vector_results)
      |> Enum.map(fn r -> {r.chunk.id, r.chunk} end)
      |> Map.new()

    Enum.map(all_chunk_ids, fn chunk_id ->
      bm25_score = Map.get(bm25_by_id, chunk_id)
      vector_score = Map.get(vector_by_id, chunk_id)

      hybrid_score = compute_weighted_score(bm25_score, vector_score, alpha)

      %{
        chunk: Map.fetch!(chunk_map, chunk_id),
        bm25_score: bm25_score,
        vector_score: vector_score,
        hybrid_score: hybrid_score,
        rank: 0
      }
    end)
  end

  defp compute_weighted_score(nil, vector_score, _alpha), do: vector_score || 0.0
  defp compute_weighted_score(bm25_score, nil, _alpha), do: bm25_score || 0.0

  defp compute_weighted_score(bm25_score, vector_score, alpha) do
    alpha * vector_score + (1.0 - alpha) * bm25_score
  end

  defp reciprocal_rank_fusion(bm25_results, vector_results, k) do
    # Assign RRF scores based on rank
    bm25_rrf =
      bm25_results
      |> Enum.with_index(1)
      |> Enum.map(fn {r, rank} -> {r.chunk.id, 1.0 / (k + rank)} end)
      |> Map.new()

    vector_rrf =
      vector_results
      |> Enum.with_index(1)
      |> Enum.map(fn {r, rank} -> {r.chunk.id, 1.0 / (k + rank)} end)
      |> Map.new()

    # Get all unique chunk IDs
    all_chunk_ids =
      MapSet.union(
        MapSet.new(Map.keys(bm25_rrf)),
        MapSet.new(Map.keys(vector_rrf))
      )

    # Build chunk map for lookup
    chunk_map =
      (bm25_results ++ vector_results)
      |> Enum.map(fn r -> {r.chunk.id, r.chunk} end)
      |> Map.new()

    # Also build score maps for original scores
    bm25_scores =
      bm25_results
      |> Enum.map(fn r -> {r.chunk.id, r.normalized_score} end)
      |> Map.new()

    vector_scores =
      vector_results
      |> Enum.map(fn r -> {r.chunk.id, r.similarity} end)
      |> Map.new()

    Enum.map(all_chunk_ids, fn chunk_id ->
      bm25_rrf_score = Map.get(bm25_rrf, chunk_id, 0.0)
      vector_rrf_score = Map.get(vector_rrf, chunk_id, 0.0)
      hybrid_score = bm25_rrf_score + vector_rrf_score

      %{
        chunk: Map.fetch!(chunk_map, chunk_id),
        bm25_score: Map.get(bm25_scores, chunk_id),
        vector_score: Map.get(vector_scores, chunk_id),
        hybrid_score: hybrid_score,
        rank: 0
      }
    end)
  end
end
