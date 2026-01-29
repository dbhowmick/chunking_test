defmodule ChunkingTest.Repo.Migrations.CreateChunks do
  use Ecto.Migration

  def change do
    create table(:chunks, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :document_id, references(:documents, type: :binary_id, on_delete: :delete_all), null: false
      add :chunking_config_id, references(:chunking_configs, type: :binary_id, on_delete: :restrict), null: false
      add :content, :text, null: false
      add :chunk_index, :integer, null: false
      add :start_byte, :integer
      add :end_byte, :integer
      add :char_count, :integer
      add :word_count, :integer
      add :metadata, :map, default: %{}

      timestamps()
    end

    create index(:chunks, [:document_id])
    create index(:chunks, [:chunking_config_id])
    create index(:chunks, [:document_id, :chunk_index])
    create unique_index(:chunks, [:document_id, :chunking_config_id, :chunk_index])

    # BM25 index using pg_textsearch
    # Note: This uses the bm25 index type from pg_textsearch extension
    execute """
    CREATE INDEX chunks_bm25_idx ON chunks USING bm25(content)
    WITH (text_config='english', k1=1.2, b=0.75)
    """,
    "DROP INDEX IF EXISTS chunks_bm25_idx"
  end
end
