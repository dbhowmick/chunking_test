defmodule ChunkingTest.Ingestion.Chunker do
  @moduledoc """
  Wrapper around Kreuzberg for document chunking.

  Uses Kreuzberg's built-in chunking capabilities by configuring
  the extraction process with chunking parameters.
  """

  require Logger

  alias ChunkingTest.Schemas.ChunkingConfig

  @type chunk_result :: %{
          content: String.t(),
          chunk_index: non_neg_integer(),
          start_byte: non_neg_integer() | nil,
          end_byte: non_neg_integer() | nil,
          metadata: map()
        }

  @doc """
  Chunks text using Kreuzberg with the specified configuration.

  This extracts the text content again with chunking enabled to get
  properly chunked results from Kreuzberg's native implementation.
  """
  @spec chunk_text(String.t(), ChunkingConfig.t()) :: {:ok, [chunk_result()]} | {:error, term()}
  def chunk_text(text, %ChunkingConfig{} = config) do
    text_length = String.length(text)
    Logger.debug("Chunking text of #{text_length} chars with config: #{config.name}")

    chunking_config = build_chunking_config(config)

    extraction_config = %Kreuzberg.ExtractionConfig{
      chunking: chunking_config,
      use_cache: false
    }

    case Kreuzberg.extract(text, "text/plain", extraction_config) do
      {:ok, result} ->
        chunks = format_kreuzberg_chunks(result.chunks)
        Logger.debug("Text chunking complete: #{length(chunks)} chunks created")
        {:ok, chunks}

      {:error, reason} ->
        Logger.error("Text chunking failed: #{inspect(reason)}")
        {:error, reason}
    end
  end

  @doc """
  Chunks a file directly using Kreuzberg with the specified configuration.

  This is more efficient than extracting text first and then chunking,
  as Kreuzberg can chunk during the initial extraction.
  """
  @spec chunk_file(String.t(), ChunkingConfig.t()) ::
          {:ok, [chunk_result()], String.t(), map()} | {:error, term()}
  def chunk_file(file_path, %ChunkingConfig{} = config) do
    Logger.debug("Chunking file: #{file_path} with config: #{config.name} (max_chars: #{config.max_chars}, overlap: #{config.overlap})")

    chunking_config = build_chunking_config(config)

    extraction_config = %Kreuzberg.ExtractionConfig{
      chunking: chunking_config,
      use_cache: true
    }

    start_time = System.monotonic_time(:millisecond)

    case Kreuzberg.extract_file(file_path, nil, extraction_config) do
      {:ok, result} ->
        elapsed = System.monotonic_time(:millisecond) - start_time
        chunks = format_kreuzberg_chunks(result.chunks)
        metadata = extract_metadata(result)
        content_length = String.length(result.content)

        Logger.debug("File chunking complete in #{elapsed}ms: #{content_length} chars extracted, #{length(chunks)} chunks created")
        Logger.debug("Detected content type: #{result.mime_type}, languages: #{inspect(result.detected_languages)}")

        {:ok, chunks, result.content, metadata}

      {:error, reason} ->
        elapsed = System.monotonic_time(:millisecond) - start_time
        Logger.error("File chunking failed after #{elapsed}ms: #{inspect(reason)}")
        {:error, reason}
    end
  end

  @doc """
  Builds Kreuzberg chunking configuration from ChunkingConfig schema or a map of options.
  """
  @spec build_chunking_config(ChunkingConfig.t() | map()) :: map()
  def build_chunking_config(config_or_opts)

  def build_chunking_config(%ChunkingConfig{} = config) do
    base = %{
      "enabled" => true,
      "max_chars" => config.max_chars,
      "max_overlap" => config.overlap
    }

    # Merge any additional options from the config
    # config.options has default value of %{} in schema
    if config.options && map_size(config.options) > 0 do
      Map.merge(base, stringify_keys(config.options))
    else
      base
    end
  end

  def build_chunking_config(opts) when is_map(opts) do
    %{
      "enabled" => true,
      "max_chars" => Map.get(opts, :max_chars, Map.get(opts, "max_chars", 1024)),
      "max_overlap" => Map.get(opts, :overlap, Map.get(opts, "overlap", 128))
    }
  end

  # Private functions

  defp format_kreuzberg_chunks(nil) do
    Logger.debug("No chunks returned from Kreuzberg")
    []
  end

  defp format_kreuzberg_chunks([]), do: []

  defp format_kreuzberg_chunks(chunks) when is_list(chunks) do
    chunks
    |> Enum.with_index()
    |> Enum.map(fn {chunk, index} ->
      format_chunk(chunk, index)
    end)
  end

  defp format_chunk(%Kreuzberg.Chunk{} = chunk, index) do
    %{
      content: chunk.content,
      chunk_index: index,
      start_byte: chunk.start_position,
      end_byte: nil,
      metadata: format_chunk_metadata(chunk)
    }
  end

  defp format_chunk(chunk, index) when is_map(chunk) do
    %{
      content: Map.get(chunk, :text, Map.get(chunk, "text", "")),
      chunk_index: index,
      start_byte: Map.get(chunk, :start_position, Map.get(chunk, "start_position")),
      end_byte: nil,
      metadata: %{}
    }
  end

  defp format_chunk(text, index) when is_binary(text) do
    %{
      content: text,
      chunk_index: index,
      start_byte: nil,
      end_byte: nil,
      metadata: %{}
    }
  end

  defp format_chunk_metadata(%Kreuzberg.Chunk{} = chunk) do
    %{}
    |> maybe_put(:token_count, chunk.token_count)
    |> maybe_put(:confidence, chunk.confidence)
    |> maybe_put_metadata(chunk.metadata)
  end

  defp maybe_put(map, _key, nil), do: map
  defp maybe_put(map, key, value), do: Map.put(map, key, value)

  defp maybe_put_metadata(map, nil), do: map
  defp maybe_put_metadata(map, metadata) when is_map(metadata), do: Map.merge(map, metadata)
  defp maybe_put_metadata(map, _), do: map

  defp extract_metadata(result) do
    base = %{
      content_type: result.mime_type,
      detected_languages: result.detected_languages
    }

    # Kreuzberg.ExtractionResult.metadata is always a Kreuzberg.Metadata struct
    Map.merge(base, metadata_to_map(result.metadata))
  end

  defp metadata_to_map(%Kreuzberg.Metadata{} = meta) do
    meta
    |> Map.from_struct()
    |> Enum.reject(fn {_k, v} -> is_nil(v) end)
    |> Enum.map(fn {k, v} -> {Atom.to_string(k), v} end)
    |> Map.new()
  end

  defp stringify_keys(map) do
    map
    |> Enum.map(fn
      {k, v} when is_atom(k) -> {Atom.to_string(k), v}
      {k, v} -> {k, v}
    end)
    |> Map.new()
  end
end
