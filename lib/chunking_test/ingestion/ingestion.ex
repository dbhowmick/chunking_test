defmodule ChunkingTest.Ingestion do
  @moduledoc """
  Main coordinator for document ingestion pipeline.

  Handles file processing, text extraction, chunking (via Kreuzberg), and storage.
  """

  require Logger

  import Ecto.Query

  alias ChunkingTest.Repo
  alias ChunkingTest.Schemas.{Document, Chunk, ChunkingConfig}
  alias ChunkingTest.Ingestion.{FileProcessor, Chunker}
  alias ChunkingTest.Config.Presets

  @doc """
  Ingests a single document file.

  Uses Kreuzberg for both extraction and chunking in a single pass for efficiency.

  ## Options
    * `:chunking_config` - Name of chunking config preset or ChunkingConfig struct
    * `:skip_if_exists` - Skip if document with same hash exists (default: true)

  ## Examples

      {:ok, document} = ChunkingTest.Ingestion.ingest("path/to/doc.pdf")
      {:ok, document} = ChunkingTest.Ingestion.ingest("path/to/doc.pdf", chunking_config: "balanced")
  """
  @spec ingest(String.t(), keyword()) :: {:ok, Document.t()} | {:error, term()}
  def ingest(file_path, opts \\ []) do
    Logger.info("Starting ingestion for file: #{file_path}")
    chunking_config = resolve_chunking_config(opts[:chunking_config])
    skip_if_exists = Keyword.get(opts, :skip_if_exists, true)

    Logger.debug("Using chunking config: #{chunking_config.name} (max_chars: #{chunking_config.max_chars}, overlap: #{chunking_config.overlap})")

    result =
      with {:ok, file_info} <- FileProcessor.process(file_path),
           {:ok, document} <- maybe_create_document(file_info, skip_if_exists),
           {:ok, document} <- extract_and_chunk(document, chunking_config) do
        {:ok, Repo.preload(document, :chunks)}
      end

    case result do
      {:ok, doc} ->
        chunk_count = length(doc.chunks)
        Logger.info("Successfully ingested #{file_path} -> document_id: #{doc.id}, chunks: #{chunk_count}")
        {:ok, doc}

      {:error, reason} ->
        Logger.error("Failed to ingest #{file_path}: #{inspect(reason)}")
        {:error, reason}
    end
  end

  @doc """
  Ingests multiple documents in batch.

  ## Options
    * `:chunking_config` - Name of chunking config preset or ChunkingConfig struct
    * `:skip_if_exists` - Skip if document with same hash exists (default: true)
    * `:on_error` - How to handle errors: `:skip` (default), `:halt`, or `:collect`

  Returns a list of results when on_error is :skip or :collect.
  """
  @spec ingest_batch([String.t()], keyword()) ::
          {:ok, [Document.t()]} | {:error, term()} | {:partial, [Document.t()], [term()]}
  def ingest_batch(file_paths, opts \\ []) do
    total = length(file_paths)
    Logger.info("Starting batch ingestion of #{total} files")
    on_error = Keyword.get(opts, :on_error, :skip)

    results =
      file_paths
      |> Enum.with_index(1)
      |> Enum.map(fn {path, idx} ->
        Logger.debug("Processing file #{idx}/#{total}: #{path}")

        case ingest(path, opts) do
          {:ok, doc} -> {:ok, doc}
          {:error, reason} -> {:error, {path, reason}}
        end
      end)

    case on_error do
      :skip ->
        docs = for {:ok, doc} <- results, do: doc
        errors = for {:error, _} <- results, do: 1
        Logger.info("Batch ingestion complete: #{length(docs)} succeeded, #{length(errors)} skipped")
        {:ok, docs}

      :collect ->
        docs = for {:ok, doc} <- results, do: doc
        errors = for {:error, err} <- results, do: err

        if Enum.empty?(errors) do
          Logger.info("Batch ingestion complete: all #{length(docs)} files succeeded")
          {:ok, docs}
        else
          Logger.warning("Batch ingestion partial: #{length(docs)} succeeded, #{length(errors)} failed")
          {:partial, docs, errors}
        end

      :halt ->
        Enum.reduce_while(results, {:ok, []}, fn
          {:ok, doc}, {:ok, docs} -> {:cont, {:ok, docs ++ [doc]}}
          {:error, reason}, _acc -> {:halt, {:error, reason}}
        end)
    end
  end

  @doc """
  Ingests all supported files from a directory.
  """
  @spec ingest_directory(String.t(), keyword()) ::
          {:ok, [Document.t()]} | {:error, term()} | {:partial, [Document.t()], [term()]}
  def ingest_directory(dir_path, opts \\ []) do
    Logger.info("Scanning directory for files: #{dir_path}")

    case FileProcessor.list_files(dir_path) do
      {:ok, files} ->
        Logger.info("Found #{length(files)} supported files in #{dir_path}")
        ingest_batch(files, opts)

      {:error, reason} ->
        Logger.error("Failed to list files in #{dir_path}: #{inspect(reason)}")
        {:error, reason}
    end
  end

  @doc """
  Re-chunks an existing document with a different configuration.

  Uses Kreuzberg to re-chunk the document from the original file.
  """
  @spec rechunk(Document.t() | binary(), keyword()) :: {:ok, Document.t()} | {:error, term()}
  def rechunk(document_or_id, opts \\ [])

  def rechunk(%Document{} = document, opts) do
    chunking_config = resolve_chunking_config(opts[:chunking_config])
    Logger.info("Re-chunking document #{document.id} with config: #{chunking_config.name}")

    # Delete existing chunks for this config
    {deleted, _} =
      from(c in Chunk,
        where: c.document_id == ^document.id and c.chunking_config_id == ^chunking_config.id
      )
      |> Repo.delete_all()

    Logger.debug("Deleted #{deleted} existing chunks for config #{chunking_config.name}")

    # Re-chunk from the original file
    case Chunker.chunk_file(document.file_path, chunking_config) do
      {:ok, chunks, _text, _metadata} ->
        insert_chunks(document, chunking_config, chunks)
        Logger.info("Re-chunked document #{document.id}: created #{length(chunks)} chunks")
        {:ok, Repo.preload(document, :chunks, force: true)}

      {:error, reason} ->
        Logger.error("Failed to re-chunk document #{document.id}: #{inspect(reason)}")
        {:error, {:chunking_failed, reason}}
    end
  end

  def rechunk(document_id, opts) when is_binary(document_id) do
    case Repo.get(Document, document_id) do
      nil ->
        Logger.warning("Document not found for rechunk: #{document_id}")
        {:error, :not_found}

      document ->
        rechunk(document, opts)
    end
  end

  # Private functions

  defp resolve_chunking_config(nil) do
    get_or_create_default_config()
  end

  defp resolve_chunking_config(name) when is_binary(name) do
    case Repo.get_by(ChunkingConfig, name: name) do
      nil ->
        Logger.debug("Chunking config '#{name}' not in DB, creating from preset")
        Presets.ensure_chunking_config!(name)

      config ->
        config
    end
  end

  defp resolve_chunking_config(%ChunkingConfig{} = config), do: config

  defp get_or_create_default_config do
    case Repo.get_by(ChunkingConfig, name: "balanced") do
      nil ->
        Logger.debug("Default chunking config 'balanced' not found, creating from preset")
        Presets.ensure_chunking_config!("balanced")

      config ->
        config
    end
  end

  defp maybe_create_document(file_info, true = _skip_if_exists) do
    case Repo.get_by(Document, content_hash: file_info.content_hash) do
      nil ->
        create_document(file_info)

      existing ->
        Logger.debug("Document already exists with hash #{file_info.content_hash}, skipping creation")
        {:ok, existing}
    end
  end

  defp maybe_create_document(file_info, false = _skip_if_exists) do
    create_document(file_info)
  end

  defp create_document(file_info) do
    Logger.debug("Creating new document record for: #{file_info.filename}")

    %Document{}
    |> Document.changeset(file_info)
    |> Repo.insert()
  end

  defp extract_and_chunk(%Document{extraction_status: "completed"} = doc, chunking_config) do
    Logger.debug("Document #{doc.id} already extracted, checking for existing chunks")

    # Check if chunks already exist for this config
    existing_chunks =
      from(c in Chunk,
        where: c.document_id == ^doc.id and c.chunking_config_id == ^chunking_config.id
      )
      |> Repo.exists?()

    if existing_chunks do
      Logger.debug("Chunks already exist for document #{doc.id} with config #{chunking_config.name}")
      {:ok, doc}
    else
      Logger.debug("No chunks for config #{chunking_config.name}, chunking document #{doc.id}")

      # Re-chunk from file since we don't have chunks for this config
      case Chunker.chunk_file(doc.file_path, chunking_config) do
        {:ok, chunks, _text, _metadata} ->
          insert_chunks(doc, chunking_config, chunks)
          {:ok, doc}

        {:error, reason} ->
          {:error, {:chunking_failed, reason}}
      end
    end
  end

  defp extract_and_chunk(%Document{} = document, chunking_config) do
    Logger.debug("Starting extraction and chunking for document #{document.id}")

    # Update status to processing
    document =
      document
      |> Document.changeset(%{extraction_status: "processing"})
      |> Repo.update!()

    # Use Kreuzberg to extract and chunk in one pass
    case Chunker.chunk_file(document.file_path, chunking_config) do
      {:ok, chunks, extracted_text, metadata} ->
        text_length = String.length(extracted_text)
        Logger.debug("Extraction complete for #{document.id}: #{text_length} chars, #{length(chunks)} chunks")

        # Update document with extracted text
        document =
          document
          |> Document.extraction_completed_changeset(extracted_text, metadata)
          |> Repo.update!()

        # Insert chunks
        insert_chunks(document, chunking_config, chunks)
        {:ok, document}

      {:error, reason} ->
        Logger.error("Extraction failed for document #{document.id}: #{inspect(reason)}")
        error_msg = inspect(reason)

        document
        |> Document.extraction_failed_changeset(error_msg)
        |> Repo.update()

        {:error, {:extraction_failed, reason}}
    end
  end

  defp insert_chunks(_document, _config, []) do
    Logger.debug("No chunks to insert")
    :ok
  end

  defp insert_chunks(document, chunking_config, chunks) do
    Logger.debug("Inserting #{length(chunks)} chunks for document #{document.id}")

    chunk_records =
      chunks
      |> Enum.map(fn chunk ->
        %{
          document_id: document.id,
          chunking_config_id: chunking_config.id,
          content: chunk.content,
          chunk_index: chunk.chunk_index,
          start_byte: chunk.start_byte,
          end_byte: chunk.end_byte,
          char_count: String.length(chunk.content),
          word_count: chunk.content |> String.split(~r/\s+/, trim: true) |> length(),
          metadata: chunk.metadata,
          inserted_at: {:placeholder, :now},
          updated_at: {:placeholder, :now}
        }
      end)

    now = NaiveDateTime.utc_now() |> NaiveDateTime.truncate(:second)

    {count, _} =
      Repo.insert_all(Chunk, chunk_records, placeholders: %{now: now})

    Logger.debug("Inserted #{count} chunk records")
    :ok
  end
end
