defmodule ChunkingTest.Repo.Migrations.CreateGroundTruth do
  use Ecto.Migration

  def change do
    # Ground truth queries for evaluation
    create table(:ground_truth_queries, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :query_text, :text, null: false
      add :description, :text
      add :category, :string
      add :difficulty, :string
      add :metadata, :map, default: %{}

      timestamps()
    end

    create index(:ground_truth_queries, [:category])
    create index(:ground_truth_queries, [:difficulty])

    # Relevance judgments linking queries to chunks
    create table(:ground_truth_relevances, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :query_id, references(:ground_truth_queries, type: :binary_id, on_delete: :delete_all), null: false
      add :chunk_id, references(:chunks, type: :binary_id, on_delete: :delete_all), null: false
      add :relevance_score, :float, null: false
      add :relevance_label, :string
      add :notes, :text

      timestamps()
    end

    create index(:ground_truth_relevances, [:query_id])
    create index(:ground_truth_relevances, [:chunk_id])
    create unique_index(:ground_truth_relevances, [:query_id, :chunk_id])
    create index(:ground_truth_relevances, [:relevance_score])
  end
end
