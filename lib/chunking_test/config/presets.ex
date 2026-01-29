defmodule ChunkingTest.Config.Presets do
  @moduledoc """
  Predefined configuration presets for chunking and embeddings.
  """

  alias ChunkingTest.Repo
  alias ChunkingTest.Schemas.{ChunkingConfig, EmbeddingConfig}

  @chunking_presets %{
    "precise" => %{
      name: "precise",
      description: "Focused retrieval with smaller chunks",
      strategy: "semantic",
      max_chars: 512,
      overlap: 64,
      options: %{},
      is_preset: true
    },
    "balanced" => %{
      name: "balanced",
      description: "General purpose configuration",
      strategy: "semantic",
      max_chars: 1024,
      overlap: 128,
      options: %{},
      is_preset: true
    },
    "contextual" => %{
      name: "contextual",
      description: "Larger chunks for more context",
      strategy: "semantic",
      max_chars: 2048,
      overlap: 256,
      options: %{},
      is_preset: true
    },
    "fixed_512" => %{
      name: "fixed_512",
      description: "Fixed-size baseline for comparison",
      strategy: "fixed",
      max_chars: 512,
      overlap: 50,
      options: %{},
      is_preset: true
    },
    "fixed_1024" => %{
      name: "fixed_1024",
      description: "Fixed-size medium chunks",
      strategy: "fixed",
      max_chars: 1024,
      overlap: 100,
      options: %{},
      is_preset: true
    }
  }

  @embedding_presets %{
    "ollama_nomic" => %{
      name: "ollama_nomic",
      description: "Nomic Embed Text via Ollama (768 dimensions)",
      provider: "ollama",
      model: "nomic-embed-text",
      dimensions: 768,
      base_url: "http://localhost:11434",
      options: %{},
      is_preset: true
    },
    "ollama_mxbai" => %{
      name: "ollama_mxbai",
      description: "MxBai Embed Large via Ollama (1024 dimensions)",
      provider: "ollama",
      model: "mxbai-embed-large",
      dimensions: 1024,
      base_url: "http://localhost:11434",
      options: %{},
      is_preset: true
    },
    "ollama_all_minilm" => %{
      name: "ollama_all_minilm",
      description: "All MiniLM via Ollama (384 dimensions)",
      provider: "ollama",
      model: "all-minilm",
      dimensions: 384,
      base_url: "http://localhost:11434",
      options: %{},
      is_preset: true
    }
  }

  @doc """
  Returns all chunking preset names.
  """
  @spec chunking_preset_names() :: [String.t()]
  def chunking_preset_names, do: Map.keys(@chunking_presets)

  @doc """
  Returns all embedding preset names.
  """
  @spec embedding_preset_names() :: [String.t()]
  def embedding_preset_names, do: Map.keys(@embedding_presets)

  @doc """
  Gets a chunking preset by name.
  """
  @spec get_chunking_preset(String.t()) :: map() | nil
  def get_chunking_preset(name), do: Map.get(@chunking_presets, name)

  @doc """
  Gets an embedding preset by name.
  """
  @spec get_embedding_preset(String.t()) :: map() | nil
  def get_embedding_preset(name), do: Map.get(@embedding_presets, name)

  @doc """
  Ensures a chunking config exists in the database, creating it if needed.
  Raises if preset doesn't exist.
  """
  @spec ensure_chunking_config!(String.t()) :: ChunkingConfig.t()
  def ensure_chunking_config!(name) do
    case Repo.get_by(ChunkingConfig, name: name) do
      nil ->
        preset = Map.fetch!(@chunking_presets, name)

        {:ok, config} =
          %ChunkingConfig{}
          |> ChunkingConfig.changeset(preset)
          |> Repo.insert()

        config

      existing ->
        existing
    end
  end

  @doc """
  Ensures an embedding config exists in the database, creating it if needed.
  Raises if preset doesn't exist.
  """
  @spec ensure_embedding_config!(String.t()) :: EmbeddingConfig.t()
  def ensure_embedding_config!(name) do
    case Repo.get_by(EmbeddingConfig, name: name) do
      nil ->
        preset = Map.fetch!(@embedding_presets, name)

        {:ok, config} =
          %EmbeddingConfig{}
          |> EmbeddingConfig.changeset(preset)
          |> Repo.insert()

        config

      existing ->
        existing
    end
  end

  @doc """
  Seeds all preset configurations into the database.
  """
  @spec seed_all!() :: :ok
  def seed_all! do
    Enum.each(@chunking_presets, fn {name, _} ->
      ensure_chunking_config!(name)
    end)

    Enum.each(@embedding_presets, fn {name, _} ->
      ensure_embedding_config!(name)
    end)

    :ok
  end

  @doc """
  Lists all chunking presets with their details.
  """
  @spec list_chunking_presets() :: [map()]
  def list_chunking_presets do
    @chunking_presets
    |> Enum.map(fn {name, preset} ->
      Map.put(preset, :name, name)
    end)
    |> Enum.sort_by(& &1.name)
  end

  @doc """
  Lists all embedding presets with their details.
  """
  @spec list_embedding_presets() :: [map()]
  def list_embedding_presets do
    @embedding_presets
    |> Enum.map(fn {name, preset} ->
      Map.put(preset, :name, name)
    end)
    |> Enum.sort_by(& &1.name)
  end
end
