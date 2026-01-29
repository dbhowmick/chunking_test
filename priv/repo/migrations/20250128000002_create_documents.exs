defmodule ChunkingTest.Repo.Migrations.CreateDocuments do
  use Ecto.Migration

  def change do
    create table(:documents, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :filename, :string, null: false
      add :file_path, :string, null: false
      add :file_type, :string, null: false
      add :file_size, :bigint
      add :content_hash, :string
      add :extracted_text, :text
      add :metadata, :map, default: %{}
      add :extraction_status, :string, default: "pending"
      add :extraction_error, :text

      timestamps()
    end

    create index(:documents, [:filename])
    create index(:documents, [:file_type])
    create index(:documents, [:content_hash])
    create index(:documents, [:extraction_status])
  end
end
