defmodule ChunkingTest.Repo do
  use Ecto.Repo,
    otp_app: :chunking_test,
    adapter: Ecto.Adapters.Postgres

  @doc """
  Dynamically configures the postgrex types to include pgvector support.
  """
  def init(_type, config) do
    {:ok, Keyword.put(config, :types, ChunkingTest.PostgrexTypes)}
  end
end

Postgrex.Types.define(
  ChunkingTest.PostgrexTypes,
  [Pgvector.Extensions.Vector] ++ Ecto.Adapters.Postgres.extensions(),
  []
)
