defmodule ChunkingTest.Types.Vector do
  @moduledoc """
  Custom Ecto type for pgvector vectors.

  This type handles the conversion between Elixir lists of floats
  and PostgreSQL vector type used by pgvector extension.
  """

  use Ecto.Type

  @impl true
  def type, do: :vector

  @impl true
  def cast(vector) when is_list(vector) do
    if Enum.all?(vector, &is_number/1) do
      {:ok, Enum.map(vector, &(&1 / 1))}
    else
      :error
    end
  end

  def cast(%Pgvector{} = vector), do: {:ok, vector}
  def cast(_), do: :error

  @impl true
  def load(%Pgvector{} = vector) do
    {:ok, Pgvector.to_list(vector)}
  end

  def load(nil), do: {:ok, nil}
  def load(_), do: :error

  @impl true
  def dump(vector) when is_list(vector) do
    {:ok, Pgvector.new(vector)}
  end

  def dump(%Pgvector{} = vector), do: {:ok, vector}
  def dump(nil), do: {:ok, nil}
  def dump(_), do: :error

  @impl true
  def embed_as(_format), do: :self

  @impl true
  def equal?(a, b), do: a == b
end
