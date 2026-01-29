defmodule ChunkingTest.Repo.Migrations.CreateEmbeddings do
  use Ecto.Migration

  def change do
    create table(:embeddings, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :chunk_id, references(:chunks, type: :binary_id, on_delete: :delete_all), null: false
      add :embedding_config_id, references(:embedding_configs, type: :binary_id, on_delete: :restrict), null: false
      # Using 768 dimensions for nomic-embed-text (default model)
      # For other models, you may need to create a separate table or alter this column
      add :vector, :"vector(768)", null: false
      add :generation_time_ms, :integer
      add :metadata, :map, default: %{}

      timestamps()
    end

    create index(:embeddings, [:chunk_id])
    create index(:embeddings, [:embedding_config_id])
    create unique_index(:embeddings, [:chunk_id, :embedding_config_id])

    # StreamingDiskANN index from pgvectorscale for fast approximate nearest neighbor
    # Note: This provides better performance than HNSW for large datasets
    execute """
    CREATE INDEX embeddings_diskann_idx ON embeddings
    USING diskann (vector vector_cosine_ops)
    """,
    "DROP INDEX IF EXISTS embeddings_diskann_idx"
  end
end
