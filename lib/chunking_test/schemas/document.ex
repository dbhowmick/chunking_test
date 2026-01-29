defmodule ChunkingTest.Schemas.Document do
  @moduledoc """
  Schema for storing source documents with extracted text.
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias ChunkingTest.Schemas.Chunk

  @type t :: %__MODULE__{
          id: binary() | nil,
          filename: String.t() | nil,
          file_path: String.t() | nil,
          file_type: String.t() | nil,
          file_size: integer() | nil,
          content_hash: String.t() | nil,
          extracted_text: String.t() | nil,
          metadata: map(),
          extraction_status: String.t(),
          extraction_error: String.t() | nil,
          chunks: [Chunk.t()] | Ecto.Association.NotLoaded.t(),
          inserted_at: DateTime.t() | nil,
          updated_at: DateTime.t() | nil
        }

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  @extraction_statuses ~w(pending processing completed failed)

  schema "documents" do
    field(:filename, :string)
    field(:file_path, :string)
    field(:file_type, :string)
    field(:file_size, :integer)
    field(:content_hash, :string)
    field(:extracted_text, :string)
    field(:metadata, :map, default: %{})
    field(:extraction_status, :string, default: "pending")
    field(:extraction_error, :string)

    has_many(:chunks, Chunk)

    timestamps()
  end

  @required_fields ~w(filename file_path file_type)a
  @optional_fields ~w(file_size content_hash extracted_text metadata extraction_status extraction_error)a

  def changeset(document, attrs) do
    document
    |> cast(attrs, @required_fields ++ @optional_fields)
    |> validate_required(@required_fields)
    |> validate_inclusion(:extraction_status, @extraction_statuses)
  end

  def extraction_completed_changeset(document, text, metadata \\ %{}) do
    document
    |> change(%{
      extracted_text: text,
      metadata: metadata,
      extraction_status: "completed"
    })
  end

  def extraction_failed_changeset(document, error) do
    document
    |> change(%{
      extraction_status: "failed",
      extraction_error: error
    })
  end
end
