import Config

config :chunking_test,
  ecto_repos: [ChunkingTest.Repo]

# Embeddings configuration
config :chunking_test, :embeddings,
  default_provider: :ollama,
  ollama: [
    base_url: "http://localhost:11434",
    default_model: "nomic-embed-text",
    timeout: 30_000,
    batch_concurrency: 4
  ]

# Chunking configuration
config :chunking_test, :chunking, default_preset: "balanced"

config :rustler_precompiled, :force_build, kreuzberg: true

import_config "#{config_env()}.exs"
