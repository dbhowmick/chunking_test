defmodule ChunkingTest.Embeddings.Providers.Ollama do
  @moduledoc """
  Ollama embedding provider using HTTP API.
  """

  require Logger

  @behaviour ChunkingTest.Embeddings.Provider

  alias ChunkingTest.Schemas.EmbeddingConfig

  @default_base_url "http://localhost:11434"
  @default_timeout 30_000

  @impl true
  def name, do: "ollama"

  @impl true
  def embed(text, %EmbeddingConfig{} = config) do
    start_time = System.monotonic_time(:millisecond)

    base_url = config.base_url || @default_base_url
    url = "#{base_url}/api/embeddings"

    body = %{
      model: config.model,
      prompt: text
    }

    Logger.debug("Ollama embed request: model=#{config.model}, text_length=#{String.length(text)}")

    case make_request(url, body, config) do
      {:ok, %{"embedding" => embedding}} ->
        elapsed = System.monotonic_time(:millisecond) - start_time
        Logger.debug("Ollama embed success: #{length(embedding)} dims in #{elapsed}ms")

        {:ok,
         %{
           vector: embedding,
           generation_time_ms: elapsed
         }}

      {:error, reason} ->
        elapsed = System.monotonic_time(:millisecond) - start_time
        Logger.error("Ollama embed failed after #{elapsed}ms: #{inspect(reason)}")
        {:error, reason}
    end
  end

  @impl true
  def embed_batch(texts, %EmbeddingConfig{} = config) do
    # Ollama doesn't have native batch support, so we parallelize requests
    concurrency = get_option(config, :batch_concurrency, 4)
    batch_size = length(texts)

    Logger.debug("Ollama batch embed: #{batch_size} texts with concurrency=#{concurrency}")
    start_time = System.monotonic_time(:millisecond)

    results =
      texts
      |> Task.async_stream(
        fn text -> embed(text, config) end,
        max_concurrency: concurrency,
        timeout: get_option(config, :timeout, @default_timeout) * 2
      )
      |> Enum.map(fn
        {:ok, result} -> result
        {:exit, reason} -> {:error, {:task_failed, reason}}
      end)

    elapsed = System.monotonic_time(:millisecond) - start_time
    errors = for {:error, reason} <- results, do: reason

    if Enum.empty?(errors) do
      embeddings = for {:ok, emb} <- results, do: emb
      Logger.debug("Ollama batch embed complete: #{batch_size} embeddings in #{elapsed}ms (#{Float.round(elapsed / batch_size, 1)}ms/text)")
      {:ok, embeddings}
    else
      Logger.error("Ollama batch embed failed: #{length(errors)}/#{batch_size} failed after #{elapsed}ms")
      {:error, {:batch_failed, errors}}
    end
  end

  @impl true
  def available?(%EmbeddingConfig{} = config) do
    base_url = config.base_url || @default_base_url
    url = "#{base_url}/api/tags"

    Logger.debug("Checking Ollama availability at #{base_url}")

    case Req.get(url, receive_timeout: 5_000) do
      {:ok, %{status: 200}} ->
        Logger.debug("Ollama is available at #{base_url}")
        true

      {:ok, %{status: status}} ->
        Logger.warning("Ollama returned status #{status} at #{base_url}")
        false

      {:error, reason} ->
        Logger.warning("Ollama not available at #{base_url}: #{inspect(reason)}")
        false
    end
  end

  @doc """
  Lists available models from Ollama.
  """
  @spec list_models(String.t()) :: {:ok, [map()]} | {:error, term()}
  def list_models(base_url \\ @default_base_url) do
    url = "#{base_url}/api/tags"

    Logger.debug("Listing Ollama models from #{base_url}")

    case Req.get(url) do
      {:ok, %{status: 200, body: %{"models" => models}}} ->
        Logger.debug("Found #{length(models)} Ollama models")
        {:ok, models}

      {:ok, %{status: status, body: body}} ->
        Logger.error("Failed to list Ollama models: HTTP #{status}")
        {:error, {:http_error, status, body}}

      {:error, reason} ->
        Logger.error("Failed to list Ollama models: #{inspect(reason)}")
        {:error, reason}
    end
  end

  @doc """
  Pulls a model if not already available.
  """
  @spec pull_model(String.t(), String.t()) :: :ok | {:error, term()}
  def pull_model(model, base_url \\ @default_base_url) do
    url = "#{base_url}/api/pull"
    body = %{name: model, stream: false}

    Logger.info("Pulling Ollama model: #{model}")

    case Req.post(url, json: body, receive_timeout: 600_000) do
      {:ok, %{status: 200}} ->
        Logger.info("Successfully pulled Ollama model: #{model}")
        :ok

      {:ok, %{status: status, body: response_body}} ->
        Logger.error("Failed to pull Ollama model #{model}: HTTP #{status}")
        {:error, {:http_error, status, response_body}}

      {:error, reason} ->
        Logger.error("Failed to pull Ollama model #{model}: #{inspect(reason)}")
        {:error, reason}
    end
  end

  defp make_request(url, body, config) do
    timeout = get_option(config, :timeout, @default_timeout)

    case Req.post(url, json: body, receive_timeout: timeout) do
      {:ok, %{status: 200, body: body}} ->
        {:ok, body}

      {:ok, %{status: status, body: body}} ->
        {:error, {:http_error, status, body}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp get_option(%EmbeddingConfig{options: nil}, _key, default), do: default

  defp get_option(%EmbeddingConfig{options: opts}, key, default) do
    string_key = to_string(key)
    Map.get(opts, key, Map.get(opts, string_key, default))
  end
end
