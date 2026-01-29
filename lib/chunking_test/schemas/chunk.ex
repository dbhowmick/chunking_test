defmodule ChunkingTest.Schemas.Chunk do
  @moduledoc """
  Schema for document chunks with BM25 index support.
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias ChunkingTest.Schemas.{Document, ChunkingConfig, Embedding}

  @type t :: %__MODULE__{
          id: binary() | nil,
          content: String.t() | nil,
          chunk_index: integer() | nil,
          start_byte: integer() | nil,
          end_byte: integer() | nil,
          char_count: integer() | nil,
          word_count: integer() | nil,
          metadata: map(),
          document_id: binary() | nil,
          document: Document.t() | Ecto.Association.NotLoaded.t() | nil,
          chunking_config_id: binary() | nil,
          chunking_config: ChunkingConfig.t() | Ecto.Association.NotLoaded.t() | nil,
          embeddings: [Embedding.t()] | Ecto.Association.NotLoaded.t(),
          inserted_at: DateTime.t() | nil,
          updated_at: DateTime.t() | nil
        }

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "chunks" do
    field(:content, :string)
    field(:chunk_index, :integer)
    field(:start_byte, :integer)
    field(:end_byte, :integer)
    field(:char_count, :integer)
    field(:word_count, :integer)
    field(:metadata, :map, default: %{})

    belongs_to(:document, Document)
    belongs_to(:chunking_config, ChunkingConfig)
    has_many(:embeddings, Embedding)

    timestamps()
  end

  @required_fields ~w(content chunk_index document_id chunking_config_id)a
  @optional_fields ~w(start_byte end_byte char_count word_count metadata)a

  def changeset(chunk, attrs) do
    chunk
    |> cast(attrs, @required_fields ++ @optional_fields)
    |> validate_required(@required_fields)
    |> validate_number(:chunk_index, greater_than_or_equal_to: 0)
    |> foreign_key_constraint(:document_id)
    |> foreign_key_constraint(:chunking_config_id)
    |> unique_constraint([:document_id, :chunking_config_id, :chunk_index])
    |> compute_counts()
  end

  defp compute_counts(changeset) do
    case get_change(changeset, :content) do
      nil ->
        changeset

      content ->
        changeset
        |> put_change(:char_count, String.length(content))
        |> put_change(:word_count, content |> String.split(~r/\s+/, trim: true) |> length())
    end
  end
end
