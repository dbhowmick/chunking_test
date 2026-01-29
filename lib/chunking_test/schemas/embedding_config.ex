defmodule ChunkingTest.Schemas.EmbeddingConfig do
  @moduledoc """
  Schema for embedding model configurations (Ollama, OpenAI, etc).
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias ChunkingTest.Schemas.Embedding

  @type t :: %__MODULE__{
          id: binary() | nil,
          name: String.t() | nil,
          description: String.t() | nil,
          provider: String.t(),
          model: String.t() | nil,
          dimensions: integer() | nil,
          base_url: String.t() | nil,
          options: map(),
          is_preset: boolean(),
          embeddings: [Embedding.t()] | Ecto.Association.NotLoaded.t(),
          inserted_at: DateTime.t() | nil,
          updated_at: DateTime.t() | nil
        }

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  @providers ~w(ollama openai)

  schema "embedding_configs" do
    field(:name, :string)
    field(:description, :string)
    field(:provider, :string, default: "ollama")
    field(:model, :string)
    field(:dimensions, :integer)
    field(:base_url, :string)
    field(:options, :map, default: %{})
    field(:is_preset, :boolean, default: false)

    has_many(:embeddings, Embedding)

    timestamps()
  end

  @required_fields ~w(name provider model dimensions)a
  @optional_fields ~w(description base_url options is_preset)a

  def changeset(config, attrs) do
    config
    |> cast(attrs, @required_fields ++ @optional_fields)
    |> validate_required(@required_fields)
    |> validate_inclusion(:provider, @providers)
    |> validate_number(:dimensions, greater_than: 0)
    |> unique_constraint(:name)
    |> set_default_base_url()
  end

  defp set_default_base_url(changeset) do
    case {get_field(changeset, :base_url), get_field(changeset, :provider)} do
      {nil, "ollama"} ->
        put_change(changeset, :base_url, "http://localhost:11434")

      {nil, "openai"} ->
        put_change(changeset, :base_url, "https://api.openai.com/v1")

      _ ->
        changeset
    end
  end
end
