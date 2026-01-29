defmodule ChunkingTest do
  @moduledoc """
  ChunkingTest - A test harness for document chunking and retrieval.

  This library provides tools for:
  - Extracting and chunking documents (PDFs, Office docs, text, markdown, code)
  - Comparing chunking strategies (size, overlap, semantic vs fixed)
  - Comparing search methods (BM25 vs vector vs hybrid)
  - End-to-end RAG pipeline testing with benchmarks

  ## Quick Start

      # Ingest a document
      {:ok, document} = ChunkingTest.ingest("path/to/doc.pdf")

      # Generate embeddings (requires Ollama with nomic-embed-text)
      {:ok, embeddings} = ChunkingTest.generate_embeddings(document.id)

      # Search
      {:ok, results} = ChunkingTest.search("your query", method: :hybrid)

  ## Configuration Presets

  Chunking presets: "precise", "balanced", "contextual", "fixed_512", "fixed_1024"
  Embedding presets: "ollama_nomic", "ollama_mxbai", "ollama_all_minilm"
  """

  alias ChunkingTest.{Ingestion, Embeddings, Search, Benchmark}
  alias ChunkingTest.Schemas.{Document, Embedding}

  # ============================================================================
  # Ingestion
  # ============================================================================

  @doc """
  Ingests a single document file.

  ## Options
    * `:chunking_config` - Name of chunking config preset or ChunkingConfig struct
    * `:skip_if_exists` - Skip if document with same hash exists (default: true)

  ## Examples

      {:ok, document} = ChunkingTest.ingest("path/to/doc.pdf")
      {:ok, document} = ChunkingTest.ingest("path/to/doc.pdf", chunking_config: "precise")
  """
  @spec ingest(String.t(), keyword()) :: {:ok, Document.t()} | {:error, term()}
  defdelegate ingest(file_path, opts \\ []), to: Ingestion

  @doc """
  Ingests multiple documents in batch.

  ## Options
    * `:chunking_config` - Name of chunking config preset or ChunkingConfig struct
    * `:skip_if_exists` - Skip if document with same hash exists (default: true)
    * `:on_error` - How to handle errors: `:skip` (default), `:halt`, or `:collect`

  ## Examples

      {:ok, documents} = ChunkingTest.ingest_batch(["file1.pdf", "file2.docx"])
  """
  @spec ingest_batch([String.t()], keyword()) ::
          {:ok, [Document.t()]} | {:error, term()} | {:partial, [Document.t()], [term()]}
  defdelegate ingest_batch(file_paths, opts \\ []), to: Ingestion

  @doc """
  Ingests all supported files from a directory.

  ## Examples

      {:ok, documents} = ChunkingTest.ingest_directory("path/to/docs/")
  """
  @spec ingest_directory(String.t(), keyword()) ::
          {:ok, [Document.t()]} | {:error, term()} | {:partial, [Document.t()], [term()]}
  defdelegate ingest_directory(dir_path, opts \\ []), to: Ingestion

  @doc """
  Re-chunks an existing document with a different configuration.

  ## Examples

      {:ok, document} = ChunkingTest.rechunk(document_id, chunking_config: "precise")
  """
  @spec rechunk(Document.t() | binary(), keyword()) :: {:ok, Document.t()} | {:error, term()}
  defdelegate rechunk(document_or_id, opts \\ []), to: Ingestion

  # ============================================================================
  # Embeddings
  # ============================================================================

  @doc """
  Generates embeddings for all chunks of a document.

  ## Options
    * `:embedding_config` - Name of embedding config preset or EmbeddingConfig struct
    * `:skip_existing` - Skip chunks that already have embeddings (default: true)
    * `:batch_size` - Number of chunks to process in parallel (default: 10)

  ## Examples

      {:ok, embeddings} = ChunkingTest.generate_embeddings(document_id)
      {:ok, embeddings} = ChunkingTest.generate_embeddings(document, embedding_config: "ollama_mxbai")
  """
  @spec generate_embeddings(Document.t() | binary(), keyword()) ::
          {:ok, [Embedding.t()]} | {:error, term()}
  defdelegate generate_embeddings(document_or_id, opts \\ []), to: Embeddings, as: :generate

  @doc """
  Generates an embedding for a single text (useful for query embedding).

  ## Examples

      {:ok, vector} = ChunkingTest.embed_text("What is machine learning?")
  """
  @spec embed_text(String.t(), keyword()) :: {:ok, [float()]} | {:error, term()}
  defdelegate embed_text(text, opts \\ []), to: Embeddings

  @doc """
  Checks if the embedding provider is available.

  ## Examples

      true = ChunkingTest.provider_available?()
  """
  @spec provider_available?(keyword()) :: boolean()
  defdelegate provider_available?(opts \\ []), to: Embeddings

  # ============================================================================
  # Search
  # ============================================================================

  @doc """
  Searches chunks using the specified method.

  ## Options
    * `:method` - Search method: :bm25, :vector, or :hybrid (default: :hybrid)
    * `:top_k` - Number of results to return (default: 10)
    * `:alpha` - Weight for vector score in hybrid search (0-1, default: 0.5)
    * `:embedding_config` - Embedding config for vector/hybrid search
    * `:document_ids` - Filter to specific documents
    * `:chunking_config_id` - Filter to specific chunking config
    * `:include_documents` - Preload document associations (default: false)

  ## Examples

      {:ok, results} = ChunkingTest.search("machine learning")
      {:ok, results} = ChunkingTest.search("neural networks", method: :bm25)
      {:ok, results} = ChunkingTest.search("deep learning", method: :hybrid, alpha: 0.7)
  """
  @spec search(String.t(), keyword()) :: {:ok, [map()]} | {:error, term()}
  defdelegate search(query, opts \\ []), to: Search

  @doc """
  Performs BM25 search.

  ## Examples

      {:ok, results} = ChunkingTest.bm25("machine learning", top_k: 5)
  """
  @spec bm25(String.t(), keyword()) :: {:ok, [map()]} | {:error, term()}
  defdelegate bm25(query, opts \\ []), to: Search

  @doc """
  Performs vector similarity search.

  ## Examples

      {:ok, results} = ChunkingTest.vector("machine learning", top_k: 5)
  """
  @spec vector(String.t(), keyword()) :: {:ok, [map()]} | {:error, term()}
  defdelegate vector(query, opts \\ []), to: Search

  @doc """
  Performs hybrid search (BM25 + vector).

  ## Examples

      {:ok, results} = ChunkingTest.hybrid("machine learning", alpha: 0.6)
  """
  @spec hybrid(String.t(), keyword()) :: {:ok, [map()]} | {:error, term()}
  defdelegate hybrid(query, opts \\ []), to: Search

  @doc """
  Compares search results across multiple methods.

  ## Examples

      {:ok, comparison} = ChunkingTest.compare_search("machine learning", methods: [:bm25, :vector])
  """
  @spec compare_search(String.t(), keyword()) :: {:ok, map()} | {:error, term()}
  defdelegate compare_search(query, opts \\ []), to: Search, as: :compare

  # ============================================================================
  # Benchmarking
  # ============================================================================

  @doc """
  Runs a benchmark against ground truth queries.

  ## Options
    * `:methods` - Search methods to benchmark (default: [:bm25, :vector, :hybrid])
    * `:k_values` - K values for P@K, R@K, NDCG@K (default: [1, 3, 5, 10])
    * `:top_k` - Number of results to retrieve per query (default: 10)
    * `:embedding_config` - Embedding config for vector/hybrid search
    * `:chunking_config_id` - Filter to specific chunking config
    * `:save_results` - Save benchmark results to database (default: true)
    * `:name` - Name for saved benchmark results

  ## Examples

      {:ok, results} = ChunkingTest.benchmark()
      {:ok, results} = ChunkingTest.benchmark(methods: [:bm25, :hybrid])
  """
  @spec benchmark(keyword()) :: {:ok, [map()]} | {:error, term()}
  defdelegate benchmark(opts \\ []), to: Benchmark, as: :run

  @doc """
  Compares different configurations by running benchmarks.

  ## Examples

      {:ok, results} = ChunkingTest.compare_configs([
        {chunking_config_id_1, embedding_config_id_1},
        {chunking_config_id_2, embedding_config_id_2}
      ])
  """
  @spec compare_configs([{binary(), binary()}], keyword()) :: {:ok, map()} | {:error, term()}
  defdelegate compare_configs(config_pairs, opts \\ []), to: Benchmark

  @doc """
  Creates a ground truth query with relevance judgments.

  ## Examples

      {:ok, query} = ChunkingTest.create_ground_truth(
        "What is machine learning?",
        [
          {chunk_id_1, 1.0, "highly relevant"},
          {chunk_id_2, 0.7, "relevant"}
        ],
        category: "ML basics",
        difficulty: "easy"
      )
  """
  @spec create_ground_truth(String.t(), [{binary(), float(), String.t() | nil}], keyword()) ::
          {:ok, map()} | {:error, term()}
  defdelegate create_ground_truth(query_text, relevances, opts \\ []), to: Benchmark

  @doc """
  Lists all benchmark results.

  ## Options
    * `:search_method` - Filter by method
    * `:limit` - Maximum results
  """
  @spec list_benchmarks(keyword()) :: [map()]
  defdelegate list_benchmarks(opts \\ []), to: Benchmark

  @doc """
  Generates a summary report comparing benchmark results.
  """
  @spec generate_report([binary()]) :: map()
  defdelegate generate_report(benchmark_ids), to: Benchmark

  # ============================================================================
  # Configuration
  # ============================================================================

  @doc """
  Seeds all preset configurations into the database.

  ## Examples

      :ok = ChunkingTest.seed_presets!()
  """
  @spec seed_presets!() :: :ok
  defdelegate seed_presets!(), to: ChunkingTest.Config.Presets, as: :seed_all!

  @doc """
  Lists all chunking presets.
  """
  @spec list_chunking_presets() :: [map()]
  defdelegate list_chunking_presets(), to: ChunkingTest.Config.Presets

  @doc """
  Lists all embedding presets.
  """
  @spec list_embedding_presets() :: [map()]
  defdelegate list_embedding_presets(), to: ChunkingTest.Config.Presets
end
