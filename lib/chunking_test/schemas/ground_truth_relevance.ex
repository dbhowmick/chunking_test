defmodule ChunkingTest.Schemas.GroundTruthRelevance do
  @moduledoc """
  Schema for relevance judgments linking queries to chunks.
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias ChunkingTest.Schemas.{GroundTruthQuery, Chunk}

  @type t :: %__MODULE__{
          id: binary() | nil,
          relevance_score: float() | nil,
          relevance_label: String.t() | nil,
          notes: String.t() | nil,
          query_id: binary() | nil,
          query: GroundTruthQuery.t() | Ecto.Association.NotLoaded.t() | nil,
          chunk_id: binary() | nil,
          chunk: Chunk.t() | Ecto.Association.NotLoaded.t() | nil,
          inserted_at: DateTime.t() | nil,
          updated_at: DateTime.t() | nil
        }

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  @relevance_labels ~w(not_relevant marginally_relevant relevant highly_relevant)

  schema "ground_truth_relevances" do
    field(:relevance_score, :float)
    field(:relevance_label, :string)
    field(:notes, :string)

    belongs_to(:query, GroundTruthQuery)
    belongs_to(:chunk, Chunk)

    timestamps()
  end

  @required_fields ~w(relevance_score query_id chunk_id)a
  @optional_fields ~w(relevance_label notes)a

  def changeset(relevance, attrs) do
    relevance
    |> cast(attrs, @required_fields ++ @optional_fields)
    |> validate_required(@required_fields)
    |> validate_number(:relevance_score, greater_than_or_equal_to: 0, less_than_or_equal_to: 1)
    |> validate_inclusion(:relevance_label, @relevance_labels)
    |> foreign_key_constraint(:query_id)
    |> foreign_key_constraint(:chunk_id)
    |> unique_constraint([:query_id, :chunk_id])
  end

  @doc """
  Maps a relevance score to a label.
  """
  def score_to_label(score) when score < 0.25, do: "not_relevant"
  def score_to_label(score) when score < 0.5, do: "marginally_relevant"
  def score_to_label(score) when score < 0.75, do: "relevant"
  def score_to_label(_score), do: "highly_relevant"
end
