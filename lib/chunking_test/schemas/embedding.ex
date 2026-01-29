defmodule ChunkingTest.Schemas.Embedding do
  @moduledoc """
  Schema for vector embeddings with StreamingDiskANN index support.
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias ChunkingTest.Schemas.{Chunk, EmbeddingConfig}
  alias ChunkingTest.Types.Vector

  # Vector is stored as list of floats after loading from Pgvector
  @type t :: %__MODULE__{
          id: binary() | nil,
          vector: [float()] | nil,
          generation_time_ms: integer() | nil,
          metadata: map(),
          chunk_id: binary() | nil,
          chunk: Chunk.t() | Ecto.Association.NotLoaded.t() | nil,
          embedding_config_id: binary() | nil,
          embedding_config: EmbeddingConfig.t() | Ecto.Association.NotLoaded.t() | nil,
          inserted_at: DateTime.t() | nil,
          updated_at: DateTime.t() | nil
        }

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "embeddings" do
    field(:vector, Vector)
    field(:generation_time_ms, :integer)
    field(:metadata, :map, default: %{})

    belongs_to(:chunk, Chunk)
    belongs_to(:embedding_config, EmbeddingConfig)

    timestamps()
  end

  @required_fields ~w(vector chunk_id embedding_config_id)a
  @optional_fields ~w(generation_time_ms metadata)a

  def changeset(embedding, attrs) do
    embedding
    |> cast(attrs, @required_fields ++ @optional_fields)
    |> validate_required(@required_fields)
    |> foreign_key_constraint(:chunk_id)
    |> foreign_key_constraint(:embedding_config_id)
    |> unique_constraint([:chunk_id, :embedding_config_id])
  end
end
