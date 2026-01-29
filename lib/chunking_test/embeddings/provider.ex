defmodule ChunkingTest.Embeddings.Provider do
  @moduledoc """
  Behaviour definition for embedding providers.
  """

  alias ChunkingTest.Schemas.EmbeddingConfig

  @type embedding :: [float()]
  @type embedding_result :: %{
          vector: embedding(),
          generation_time_ms: non_neg_integer()
        }

  @doc """
  Generates an embedding for a single text.
  """
  @callback embed(text :: String.t(), config :: EmbeddingConfig.t()) ::
              {:ok, embedding_result()} | {:error, term()}

  @doc """
  Generates embeddings for multiple texts in batch.
  """
  @callback embed_batch(texts :: [String.t()], config :: EmbeddingConfig.t()) ::
              {:ok, [embedding_result()]} | {:error, term()}

  @doc """
  Returns the provider's name.
  """
  @callback name() :: String.t()

  @doc """
  Checks if the provider is available/healthy.
  """
  @callback available?(config :: EmbeddingConfig.t()) :: boolean()

  @optional_callbacks [embed_batch: 2, available?: 1]
end
