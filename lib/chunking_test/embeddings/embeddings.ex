defmodule ChunkingTest.Embeddings do
  @moduledoc """
  Main coordinator for embedding generation.
  """

  require Logger

  import Ecto.Query

  alias ChunkingTest.Repo
  alias ChunkingTest.Schemas.{Document, Chunk, Embedding, EmbeddingConfig}
  alias ChunkingTest.Embeddings.Providers.Ollama
  alias ChunkingTest.Config.Presets

  @providers %{
    "ollama" => Ollama
  }

  @doc """
  Generates embeddings for all chunks of a document.

  ## Options
    * `:embedding_config` - Name of embedding config preset or EmbeddingConfig struct
    * `:skip_existing` - Skip chunks that already have embeddings for this config (default: true)
    * `:batch_size` - Number of chunks to process in parallel (default: 10)

  ## Examples

      {:ok, embeddings} = ChunkingTest.Embeddings.generate(document_id)
      {:ok, embeddings} = ChunkingTest.Embeddings.generate(document, embedding_config: "ollama_nomic")
  """
  @spec generate(Document.t() | binary(), keyword()) :: {:ok, [Embedding.t()]} | {:error, term()}
  def generate(document_or_id, opts \\ [])

  def generate(%Document{} = document, opts) do
    config = resolve_embedding_config(opts[:embedding_config])
    skip_existing = Keyword.get(opts, :skip_existing, true)
    batch_size = Keyword.get(opts, :batch_size, 10)

    Logger.info("Generating embeddings for document #{document.id} with config: #{config.name}")
    Logger.debug("Embedding options: skip_existing=#{skip_existing}, batch_size=#{batch_size}")

    chunks = get_chunks_to_embed(document.id, config.id, skip_existing)

    if Enum.empty?(chunks) do
      Logger.debug("No chunks to embed for document #{document.id}")
      {:ok, []}
    else
      Logger.debug("Found #{length(chunks)} chunks to embed")
      generate_for_chunks(chunks, config, batch_size)
    end
  end

  def generate(document_id, opts) when is_binary(document_id) do
    case Repo.get(Document, document_id) do
      nil ->
        Logger.warning("Document not found for embedding generation: #{document_id}")
        {:error, :document_not_found}

      document ->
        generate(document, opts)
    end
  end

  @doc """
  Generates embeddings for specific chunks.
  """
  @spec generate_for_chunks([Chunk.t()], EmbeddingConfig.t(), non_neg_integer()) ::
          {:ok, [Embedding.t()]} | {:error, term()}
  def generate_for_chunks(chunks, config, batch_size \\ 10) do
    provider = get_provider(config.provider)
    total_chunks = length(chunks)
    total_batches = ceil(total_chunks / batch_size)

    Logger.info("Generating embeddings for #{total_chunks} chunks in #{total_batches} batches (batch_size: #{batch_size})")
    start_time = System.monotonic_time(:millisecond)

    result =
      chunks
      |> Enum.chunk_every(batch_size)
      |> Enum.with_index(1)
      |> Enum.reduce_while({:ok, []}, fn {batch, batch_num}, {:ok, acc} ->
        Logger.debug("Processing batch #{batch_num}/#{total_batches} (#{length(batch)} chunks)")

        case process_batch(batch, config, provider) do
          {:ok, embeddings} ->
            {:cont, {:ok, acc ++ embeddings}}

          {:error, reason} ->
            Logger.error("Batch #{batch_num} failed: #{inspect(reason)}")
            {:halt, {:error, reason}}
        end
      end)

    elapsed = System.monotonic_time(:millisecond) - start_time

    case result do
      {:ok, embeddings} ->
        Logger.info("Embedding generation complete: #{length(embeddings)} embeddings in #{elapsed}ms")
        result

      {:error, _} = error ->
        Logger.error("Embedding generation failed after #{elapsed}ms")
        error
    end
  end

  @doc """
  Generates a single embedding for text (useful for query embedding).
  """
  @spec embed_text(String.t(), keyword()) :: {:ok, [float()]} | {:error, term()}
  def embed_text(text, opts \\ []) do
    config = resolve_embedding_config(opts[:embedding_config])
    provider = get_provider(config.provider)
    text_preview = String.slice(text, 0, 50)

    Logger.debug("Embedding text (#{String.length(text)} chars): \"#{text_preview}...\"")

    case provider.embed(text, config) do
      {:ok, %{vector: vector}} ->
        Logger.debug("Text embedded successfully: #{length(vector)} dimensions")
        {:ok, vector}

      {:error, reason} ->
        Logger.error("Text embedding failed: #{inspect(reason)}")
        {:error, reason}
    end
  end

  @doc """
  Checks if the embedding provider is available.
  """
  @spec provider_available?(keyword()) :: boolean()
  def provider_available?(opts \\ []) do
    config = resolve_embedding_config(opts[:embedding_config])
    provider = get_provider(config.provider)

    if function_exported?(provider, :available?, 1) do
      provider.available?(config)
    else
      true
    end
  end

  @doc """
  Deletes embeddings for a document and config.
  """
  @spec delete_embeddings(binary(), binary()) :: {non_neg_integer(), nil}
  def delete_embeddings(document_id, embedding_config_id) do
    Logger.info("Deleting embeddings for document #{document_id} with config #{embedding_config_id}")

    {count, _} =
      from(e in Embedding,
        join: c in Chunk,
        on: e.chunk_id == c.id,
        where: c.document_id == ^document_id and e.embedding_config_id == ^embedding_config_id
      )
      |> Repo.delete_all()

    Logger.debug("Deleted #{count} embeddings")
    {count, nil}
  end

  # Private functions

  defp resolve_embedding_config(nil) do
    get_or_create_default_config()
  end

  defp resolve_embedding_config(name) when is_binary(name) do
    case Repo.get_by(EmbeddingConfig, name: name) do
      nil -> Presets.ensure_embedding_config!(name)
      config -> config
    end
  end

  defp resolve_embedding_config(%EmbeddingConfig{} = config), do: config

  defp get_or_create_default_config do
    case Repo.get_by(EmbeddingConfig, name: "ollama_nomic") do
      nil -> Presets.ensure_embedding_config!("ollama_nomic")
      config -> config
    end
  end

  defp get_provider(provider_name) do
    Map.get(@providers, provider_name, Ollama)
  end

  defp get_chunks_to_embed(document_id, config_id, true = _skip_existing) do
    from(c in Chunk,
      left_join: e in Embedding,
      on: e.chunk_id == c.id and e.embedding_config_id == ^config_id,
      where: c.document_id == ^document_id and is_nil(e.id),
      select: c
    )
    |> Repo.all()
  end

  defp get_chunks_to_embed(document_id, _config_id, false = _skip_existing) do
    from(c in Chunk, where: c.document_id == ^document_id)
    |> Repo.all()
  end

  defp process_batch(chunks, config, provider) do
    texts = Enum.map(chunks, & &1.content)
    batch_start = System.monotonic_time(:millisecond)

    case provider.embed_batch(texts, config) do
      {:ok, results} ->
        batch_elapsed = System.monotonic_time(:millisecond) - batch_start
        Logger.debug("Batch embedding API call completed in #{batch_elapsed}ms")

        embeddings =
          Enum.zip(chunks, results)
          |> Enum.map(fn {chunk, result} ->
            create_embedding(chunk, config, result)
          end)

        errors = for {:error, reason} <- embeddings, do: reason

        if Enum.empty?(errors) do
          {:ok, for({:ok, emb} <- embeddings, do: emb)}
        else
          Logger.error("Failed to insert #{length(errors)} embeddings")
          {:error, {:insert_failed, errors}}
        end

      {:error, reason} ->
        batch_elapsed = System.monotonic_time(:millisecond) - batch_start
        Logger.error("Batch embedding failed after #{batch_elapsed}ms: #{inspect(reason)}")
        {:error, reason}
    end
  end

  defp create_embedding(chunk, config, %{vector: vector, generation_time_ms: time_ms}) do
    attrs = %{
      chunk_id: chunk.id,
      embedding_config_id: config.id,
      vector: vector,
      generation_time_ms: time_ms
    }

    %Embedding{}
    |> Embedding.changeset(attrs)
    |> Repo.insert(on_conflict: :replace_all, conflict_target: [:chunk_id, :embedding_config_id])
  end
end
