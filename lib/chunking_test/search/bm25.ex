defmodule ChunkingTest.Search.BM25 do
  @moduledoc """
  BM25 search using pg_textsearch extension.

  Uses the `<@>` operator with `to_bm25query()` function.
  Returns negative BM25 scores, so we use ASC ordering.
  """

  require Logger

  import Ecto.Query

  alias ChunkingTest.Repo
  alias ChunkingTest.Schemas.Chunk

  @type search_result :: %{
          chunk: Chunk.t(),
          score: float(),
          normalized_score: float()
        }

  @doc """
  Searches chunks using BM25 ranking.

  ## Options
    * `:top_k` - Number of results to return (default: 10)
    * `:document_ids` - Filter to specific documents
    * `:chunking_config_id` - Filter to specific chunking config
    * `:min_score` - Minimum BM25 score threshold (negative values, higher is worse)

  ## Examples

      {:ok, results} = ChunkingTest.Search.BM25.search("machine learning")
      {:ok, results} = ChunkingTest.Search.BM25.search("neural networks", top_k: 5)
  """
  @spec search(String.t(), keyword()) :: {:ok, [search_result()]} | {:error, term()}
  def search(query, opts \\ []) do
    top_k = Keyword.get(opts, :top_k, 10)
    document_ids = Keyword.get(opts, :document_ids)
    chunking_config_id = Keyword.get(opts, :chunking_config_id)
    min_score = Keyword.get(opts, :min_score)

    Logger.debug("BM25 search: query=\"#{String.slice(query, 0, 50)}...\", top_k=#{top_k}")
    start_time = System.monotonic_time(:millisecond)

    base_query =
      from(c in Chunk,
        select: %{
          chunk: c,
          score: fragment("content <@> to_bm25query(?)", ^query)
        },
        order_by: [asc: fragment("content <@> to_bm25query(?)", ^query)],
        limit: ^top_k
      )

    ecto_query =
      base_query
      |> maybe_filter_documents(document_ids)
      |> maybe_filter_config(chunking_config_id)
      |> maybe_filter_min_score(min_score, query)

    results =
      ecto_query
      |> Repo.all()
      |> Enum.map(&normalize_result/1)

    elapsed = System.monotonic_time(:millisecond) - start_time
    Logger.debug("BM25 search complete: #{length(results)} results in #{elapsed}ms")

    {:ok, results}
  rescue
    e ->
      Logger.error("BM25 search failed: #{inspect(e)}")
      {:error, e}
  end

  @doc """
  Searches with document preloading.
  """
  @spec search_with_documents(String.t(), keyword()) ::
          {:ok, [search_result()]} | {:error, term()}
  def search_with_documents(query, opts \\ []) do
    case search(query, opts) do
      {:ok, results} ->
        results_with_docs =
          Enum.map(results, fn result ->
            chunk = Repo.preload(result.chunk, :document)
            %{result | chunk: chunk}
          end)

        {:ok, results_with_docs}

      error ->
        error
    end
  end

  @doc """
  Gets the raw BM25 score for a specific chunk and query.
  """
  @spec score(Chunk.t() | binary(), String.t()) :: {:ok, float()} | {:error, term()}
  def score(%Chunk{id: chunk_id}, query), do: score(chunk_id, query)

  def score(chunk_id, query) when is_binary(chunk_id) do
    result =
      from(c in Chunk,
        where: c.id == ^chunk_id,
        select: fragment("content <@> to_bm25query(?)", ^query)
      )
      |> Repo.one()

    case result do
      nil -> {:error, :not_found}
      score -> {:ok, score}
    end
  end

  # Private functions

  defp maybe_filter_documents(query, nil), do: query

  defp maybe_filter_documents(query, document_ids) when is_list(document_ids) do
    from(c in query, where: c.document_id in ^document_ids)
  end

  defp maybe_filter_documents(query, document_id) when is_binary(document_id) do
    from(c in query, where: c.document_id == ^document_id)
  end

  defp maybe_filter_config(query, nil), do: query

  defp maybe_filter_config(query, config_id) do
    from(c in query, where: c.chunking_config_id == ^config_id)
  end

  defp maybe_filter_min_score(query, nil, _search_query), do: query

  defp maybe_filter_min_score(query, min_score, search_query) do
    from(c in query,
      where: fragment("content <@> to_bm25query(?)", ^search_query) >= ^min_score
    )
  end

  defp normalize_result(%{chunk: chunk, score: score}) do
    # BM25 returns negative scores (more negative = better match)
    # Normalize to 0-1 range where 1 is best
    normalized = 1.0 / (1.0 + abs(score))

    %{
      chunk: chunk,
      score: score,
      normalized_score: normalized
    }
  end
end
