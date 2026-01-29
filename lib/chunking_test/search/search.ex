defmodule ChunkingTest.Search do
  @moduledoc """
  Main coordinator for search functionality.

  Provides a unified interface for BM25, vector, and hybrid search.
  """

  require Logger

  alias ChunkingTest.Search.{BM25, VectorSearch, HybridSearch}
  alias ChunkingTest.Schemas.Chunk

  @type search_method :: :bm25 | :vector | :hybrid
  @type search_result :: %{
          chunk: Chunk.t(),
          score: float(),
          method: search_method()
        }

  @doc """
  Searches chunks using the specified method.

  ## Options
    * `:method` - Search method: :bm25, :vector, or :hybrid (default: :hybrid)
    * `:top_k` - Number of results to return (default: 10)
    * `:alpha` - Weight for vector score in hybrid search (0-1, default: 0.5)
    * `:embedding_config` - Embedding config name or struct (for vector/hybrid)
    * `:document_ids` - Filter to specific documents
    * `:chunking_config_id` - Filter to specific chunking config
    * `:include_documents` - Preload document associations (default: false)

  ## Examples

      {:ok, results} = ChunkingTest.Search.search("machine learning")
      {:ok, results} = ChunkingTest.Search.search("neural networks", method: :bm25)
      {:ok, results} = ChunkingTest.Search.search("deep learning", method: :hybrid, alpha: 0.7)
  """
  @spec search(String.t(), keyword()) :: {:ok, [search_result()]} | {:error, term()}
  def search(query, opts \\ []) do
    method = Keyword.get(opts, :method, :hybrid)
    include_documents = Keyword.get(opts, :include_documents, false)

    Logger.info("Search: method=#{method}, query=\"#{String.slice(query, 0, 50)}...\"")
    start_time = System.monotonic_time(:millisecond)

    search_fn =
      if include_documents do
        &search_with_documents/2
      else
        &search_without_documents/2
      end

    result =
      case method do
        :bm25 -> search_fn.(:bm25, {query, opts})
        :vector -> search_fn.(:vector, {query, opts})
        :hybrid -> search_fn.(:hybrid, {query, opts})
        other -> {:error, {:invalid_method, other}}
      end

    elapsed = System.monotonic_time(:millisecond) - start_time

    case result do
      {:ok, results} ->
        Logger.info("Search complete: #{length(results)} results in #{elapsed}ms")
        result

      {:error, reason} ->
        Logger.error("Search failed after #{elapsed}ms: #{inspect(reason)}")
        result
    end
  end

  @doc """
  Performs BM25 search.
  """
  @spec bm25(String.t(), keyword()) :: {:ok, [map()]} | {:error, term()}
  def bm25(query, opts \\ []), do: BM25.search(query, opts)

  @doc """
  Performs vector similarity search.
  """
  @spec vector(String.t(), keyword()) :: {:ok, [map()]} | {:error, term()}
  def vector(query, opts \\ []), do: VectorSearch.search(query, opts)

  @doc """
  Performs hybrid search (BM25 + vector).
  """
  @spec hybrid(String.t(), keyword()) :: {:ok, [map()]} | {:error, term()}
  def hybrid(query, opts \\ []), do: HybridSearch.search(query, opts)

  @doc """
  Compares search results across multiple methods.

  Returns results from each method for comparison.

  ## Examples

      {:ok, comparison} = ChunkingTest.Search.compare("machine learning", methods: [:bm25, :vector, :hybrid])
  """
  @spec compare(String.t(), keyword()) :: {:ok, map()} | {:error, term()}
  def compare(query, opts \\ []) do
    methods = Keyword.get(opts, :methods, [:bm25, :vector, :hybrid])

    Logger.info("Comparing search methods: #{inspect(methods)} for query=\"#{String.slice(query, 0, 50)}...\"")
    start_time = System.monotonic_time(:millisecond)

    results =
      methods
      |> Enum.map(fn method ->
        case search(query, Keyword.put(opts, :method, method)) do
          {:ok, results} -> {method, {:ok, results}}
          {:error, reason} -> {method, {:error, reason}}
        end
      end)
      |> Map.new()

    # Check if any method failed
    errors =
      results
      |> Enum.filter(fn {_method, result} -> match?({:error, _}, result) end)
      |> Map.new()

    elapsed = System.monotonic_time(:millisecond) - start_time

    if map_size(errors) == map_size(results) do
      Logger.error("All search methods failed in comparison after #{elapsed}ms")
      {:error, {:all_methods_failed, errors}}
    else
      successful =
        results
        |> Enum.filter(fn {_method, result} -> match?({:ok, _}, result) end)
        |> Enum.map(fn {method, {:ok, res}} -> {method, res} end)
        |> Map.new()

      Logger.info("Search comparison complete in #{elapsed}ms: #{map_size(successful)} methods succeeded, #{map_size(errors)} failed")

      {:ok,
       %{
         results: successful,
         errors: errors,
         query: query
       }}
    end
  end

  # Private functions

  defp search_without_documents(:bm25, {query, opts}) do
    case BM25.search(query, opts) do
      {:ok, results} ->
        normalized =
          Enum.map(results, fn r ->
            %{chunk: r.chunk, score: r.normalized_score, method: :bm25}
          end)

        {:ok, normalized}

      error ->
        error
    end
  end

  defp search_without_documents(:vector, {query, opts}) do
    case VectorSearch.search(query, opts) do
      {:ok, results} ->
        normalized =
          Enum.map(results, fn r ->
            %{chunk: r.chunk, score: r.similarity, method: :vector}
          end)

        {:ok, normalized}

      error ->
        error
    end
  end

  defp search_without_documents(:hybrid, {query, opts}) do
    # Remove :method from opts to avoid conflict with HybridSearch's :method option
    # (which controls fusion method, not search method)
    hybrid_opts = Keyword.delete(opts, :method)

    case HybridSearch.search(query, hybrid_opts) do
      {:ok, results} ->
        normalized =
          Enum.map(results, fn r ->
            %{
              chunk: r.chunk,
              score: r.hybrid_score,
              method: :hybrid,
              bm25_score: r.bm25_score,
              vector_score: r.vector_score
            }
          end)

        {:ok, normalized}

      error ->
        error
    end
  end

  defp search_with_documents(:bm25, {query, opts}) do
    case BM25.search_with_documents(query, opts) do
      {:ok, results} ->
        normalized =
          Enum.map(results, fn r ->
            %{chunk: r.chunk, score: r.normalized_score, method: :bm25}
          end)

        {:ok, normalized}

      error ->
        error
    end
  end

  defp search_with_documents(:vector, {query, opts}) do
    case VectorSearch.search_with_documents(query, opts) do
      {:ok, results} ->
        normalized =
          Enum.map(results, fn r ->
            %{chunk: r.chunk, score: r.similarity, method: :vector}
          end)

        {:ok, normalized}

      error ->
        error
    end
  end

  defp search_with_documents(:hybrid, {query, opts}) do
    # Remove :method from opts to avoid conflict with HybridSearch's :method option
    # (which controls fusion method, not search method)
    hybrid_opts = Keyword.delete(opts, :method)

    case HybridSearch.search_with_documents(query, hybrid_opts) do
      {:ok, results} ->
        normalized =
          Enum.map(results, fn r ->
            %{
              chunk: r.chunk,
              score: r.hybrid_score,
              method: :hybrid,
              bm25_score: r.bm25_score,
              vector_score: r.vector_score
            }
          end)

        {:ok, normalized}

      error ->
        error
    end
  end
end
