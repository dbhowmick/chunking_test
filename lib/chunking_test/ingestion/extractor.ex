defmodule ChunkingTest.Ingestion.Extractor do
  @moduledoc """
  Wrapper around Kreuzberg for text extraction from documents.
  """

  @doc """
  Extracts text from a file using Kreuzberg.
  """
  @spec extract_file(String.t()) :: {:ok, String.t(), map()} | {:error, term()}
  def extract_file(file_path) do
    case Kreuzberg.extract_file(file_path) do
      {:ok, result} ->
        metadata = extract_metadata(result)
        {:ok, result.content, metadata}

      {:error, reason} ->
        {:error, reason}
    end
  end

  @doc """
  Extracts text from binary content with specified MIME type.
  """
  @spec extract(binary(), String.t(), keyword()) :: {:ok, String.t(), map()} | {:error, term()}
  def extract(content, mime_type, opts \\ []) do
    config = build_config(opts)

    case Kreuzberg.extract(content, mime_type, config) do
      {:ok, result} ->
        metadata = extract_metadata(result)
        {:ok, result.content, metadata}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp build_config(opts) do
    if Keyword.keyword?(opts) and not Enum.empty?(opts) do
      opts
    else
      nil
    end
  end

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
end
