defmodule ChunkingTest.Schemas.ChunkingConfig do
  @moduledoc """
  Schema for chunking strategy configurations.
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias ChunkingTest.Schemas.Chunk

  @type t :: %__MODULE__{
          id: binary() | nil,
          name: String.t() | nil,
          description: String.t() | nil,
          strategy: String.t(),
          max_chars: integer(),
          overlap: integer(),
          options: map(),
          is_preset: boolean(),
          chunks: [Chunk.t()] | Ecto.Association.NotLoaded.t(),
          inserted_at: DateTime.t() | nil,
          updated_at: DateTime.t() | nil
        }

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  @strategies ~w(semantic fixed)

  schema "chunking_configs" do
    field(:name, :string)
    field(:description, :string)
    field(:strategy, :string, default: "semantic")
    field(:max_chars, :integer, default: 1024)
    field(:overlap, :integer, default: 128)
    field(:options, :map, default: %{})
    field(:is_preset, :boolean, default: false)

    has_many(:chunks, Chunk)

    timestamps()
  end

  @required_fields ~w(name strategy max_chars overlap)a
  @optional_fields ~w(description options is_preset)a

  def changeset(config, attrs) do
    config
    |> cast(attrs, @required_fields ++ @optional_fields)
    |> validate_required(@required_fields)
    |> validate_inclusion(:strategy, @strategies)
    |> validate_number(:max_chars, greater_than: 0)
    |> validate_number(:overlap, greater_than_or_equal_to: 0)
    |> validate_overlap_less_than_max_chars()
    |> unique_constraint(:name)
  end

  defp validate_overlap_less_than_max_chars(changeset) do
    max_chars = get_field(changeset, :max_chars)
    overlap = get_field(changeset, :overlap)

    if max_chars && overlap && overlap >= max_chars do
      add_error(changeset, :overlap, "must be less than max_chars")
    else
      changeset
    end
  end
end
