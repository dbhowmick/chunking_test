defmodule ChunkingTest.Search.VectorSearch do
  @moduledoc """
  Vector similarity search using pgvector with StreamingDiskANN index.

  Uses the `<=>` operator for cosine distance.
  """

  require Logger

  import Ecto.Query

  alias ChunkingTest.Repo
  alias ChunkingTest.Schemas.{Chunk, Embedding, EmbeddingConfig}
  alias ChunkingTest.Embeddings

  @type search_result :: %{
          chunk: Chunk.t(),
          embedding: Embedding.t(),
          distance: float(),
          similarity: float()
        }

  @doc """
  Searches chunks using vector similarity.

  ## Options
    * `:top_k` - Number of results to return (default: 10)
    * `:embedding_config` - Embedding config name or struct
    * `:document_ids` - Filter to specific documents
    * `:chunking_config_id` - Filter to specific chunking config
    * `:min_similarity` - Minimum similarity threshold (0-1, default: 0)

  ## Examples

      {:ok, results} = ChunkingTest.Search.VectorSearch.search("machine learning concepts")
      {:ok, results} = ChunkingTest.Search.VectorSearch.search("neural networks", top_k: 5)
  """
  @spec search(String.t(), keyword()) :: {:ok, [search_result()]} | {:error, term()}
  def search(query_text, opts \\ []) do
    embedding_config = resolve_embedding_config(opts[:embedding_config])

    Logger.debug("Vector search: query=\"#{String.slice(query_text, 0, 50)}...\", config=#{embedding_config.name}")
    start_time = System.monotonic_time(:millisecond)

    case Embeddings.embed_text(query_text, embedding_config: embedding_config) do
      {:ok, query_vector} ->
        embed_time = System.monotonic_time(:millisecond) - start_time
        Logger.debug("Query embedding generated in #{embed_time}ms")
        search_by_vector(query_vector, embedding_config.id, opts)

      {:error, reason} ->
        Logger.error("Vector search failed - could not embed query: #{inspect(reason)}")
        {:error, {:embedding_failed, reason}}
    end
  end

  @doc """
  Searches using a pre-computed query vector.
  """
  @spec search_by_vector([float()], binary(), keyword()) ::
          {:ok, [search_result()]} | {:error, term()}
  def search_by_vector(query_vector, embedding_config_id, opts \\ []) do
    top_k = Keyword.get(opts, :top_k, 10)
    document_ids = Keyword.get(opts, :document_ids)
    chunking_config_id = Keyword.get(opts, :chunking_config_id)
    min_similarity = Keyword.get(opts, :min_similarity, 0)

    Logger.debug("Vector search by vector: top_k=#{top_k}, vector_dims=#{length(query_vector)}")
    start_time = System.monotonic_time(:millisecond)

    # Convert to Pgvector for query
    vector_param = Pgvector.new(query_vector)

    base_query =
      from(e in Embedding,
        join: c in Chunk,
        on: e.chunk_id == c.id,
        where: e.embedding_config_id == ^embedding_config_id,
        select: %{
          chunk: c,
          embedding: e,
          distance: fragment("vector <=> ?::vector", ^vector_param)
        },
        order_by: [asc: fragment("vector <=> ?::vector", ^vector_param)],
        limit: ^top_k
      )

    query =
      base_query
      |> maybe_filter_documents(document_ids)
      |> maybe_filter_config(chunking_config_id)
      |> maybe_filter_min_similarity(min_similarity, vector_param)

    results =
      query
      |> Repo.all()
      |> Enum.map(&add_similarity/1)

    elapsed = System.monotonic_time(:millisecond) - start_time
    Logger.debug("Vector search complete: #{length(results)} results in #{elapsed}ms")

    {:ok, results}
  rescue
    e ->
      Logger.error("Vector search failed: #{inspect(e)}")
      {:error, e}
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
            chunk = Repo.preload(result.chunk, :document)
            %{result | chunk: chunk}
          end)

        {:ok, results_with_docs}

      error ->
        error
    end
  end

  @doc """
  Computes cosine similarity between two vectors.
  """
  @spec cosine_similarity([float()], [float()]) :: float()
  def cosine_similarity(v1, v2) when length(v1) == length(v2) do
    dot_product = Enum.zip(v1, v2) |> Enum.map(fn {a, b} -> a * b end) |> Enum.sum()
    norm1 = :math.sqrt(Enum.map(v1, &(&1 * &1)) |> Enum.sum())
    norm2 = :math.sqrt(Enum.map(v2, &(&1 * &1)) |> Enum.sum())

    if norm1 == 0 or norm2 == 0 do
      0.0
    else
      dot_product / (norm1 * norm2)
    end
  end

  # Private functions

  defp resolve_embedding_config(nil) do
    case Repo.get_by(EmbeddingConfig, name: "ollama_nomic") do
      nil -> ChunkingTest.Config.Presets.ensure_embedding_config!("ollama_nomic")
      config -> config
    end
  end

  defp resolve_embedding_config(name) when is_binary(name) do
    case Repo.get_by(EmbeddingConfig, name: name) do
      nil -> ChunkingTest.Config.Presets.ensure_embedding_config!(name)
      config -> config
    end
  end

  defp resolve_embedding_config(%EmbeddingConfig{} = config), do: config

  defp maybe_filter_documents(query, nil), do: query

  defp maybe_filter_documents(query, document_ids) when is_list(document_ids) do
    from([e, c] in query, where: c.document_id in ^document_ids)
  end

  defp maybe_filter_documents(query, document_id) when is_binary(document_id) do
    from([e, c] in query, where: c.document_id == ^document_id)
  end

  defp maybe_filter_config(query, nil), do: query

  defp maybe_filter_config(query, config_id) do
    from([e, c] in query, where: c.chunking_config_id == ^config_id)
  end

  defp maybe_filter_min_similarity(query, min_similarity, _vector)
       when min_similarity == 0 or min_similarity == 0.0,
       do: query

  defp maybe_filter_min_similarity(query, min_similarity, vector) do
    # Cosine distance of d means similarity of 1-d
    # So min_similarity of 0.8 means max distance of 0.2
    max_distance = 1.0 - min_similarity

    from([e, c] in query,
      where: fragment("vector <=> ?::vector", ^vector) <= ^max_distance
    )
  end

  defp add_similarity(%{distance: distance} = result) do
    # Cosine distance to similarity: similarity = 1 - distance
    similarity = 1.0 - distance
    Map.put(result, :similarity, similarity)
  end
end
