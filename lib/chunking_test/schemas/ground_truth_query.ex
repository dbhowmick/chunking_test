defmodule ChunkingTest.Schemas.GroundTruthQuery do
  @moduledoc """
  Schema for ground truth evaluation queries.
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias ChunkingTest.Schemas.GroundTruthRelevance

  @type t :: %__MODULE__{
          id: binary() | nil,
          query_text: String.t() | nil,
          description: String.t() | nil,
          category: String.t() | nil,
          difficulty: String.t() | nil,
          metadata: map(),
          relevances: [GroundTruthRelevance.t()] | Ecto.Association.NotLoaded.t(),
          inserted_at: DateTime.t() | nil,
          updated_at: DateTime.t() | nil
        }

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  @difficulties ~w(easy medium hard)

  schema "ground_truth_queries" do
    field(:query_text, :string)
    field(:description, :string)
    field(:category, :string)
    field(:difficulty, :string)
    field(:metadata, :map, default: %{})

    has_many(:relevances, GroundTruthRelevance, foreign_key: :query_id)

    timestamps()
  end

  @required_fields ~w(query_text)a
  @optional_fields ~w(description category difficulty metadata)a

  def changeset(query, attrs) do
    query
    |> cast(attrs, @required_fields ++ @optional_fields)
    |> validate_required(@required_fields)
    |> validate_inclusion(:difficulty, @difficulties)
  end
end
