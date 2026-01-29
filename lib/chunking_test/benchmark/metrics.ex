defmodule ChunkingTest.Benchmark.Metrics do
  @moduledoc """
  Information retrieval metrics for evaluating search quality.

  Implements Precision@K, Recall@K, NDCG@K, and MRR.
  """

  @doc """
  Computes Precision@K.

  Precision = (# of relevant documents in top K) / K
  """
  @spec precision_at_k([binary()], MapSet.t(), non_neg_integer()) :: float()
  def precision_at_k(retrieved_ids, relevant_ids, k) do
    top_k = Enum.take(retrieved_ids, k)
    relevant_count = Enum.count(top_k, &MapSet.member?(relevant_ids, &1))
    relevant_count / k
  end

  @doc """
  Computes Recall@K.

  Recall = (# of relevant documents in top K) / (total # of relevant documents)
  """
  @spec recall_at_k([binary()], MapSet.t(), non_neg_integer()) :: float()
  def recall_at_k(retrieved_ids, relevant_ids, k) do
    total_relevant = MapSet.size(relevant_ids)

    if total_relevant == 0 do
      0.0
    else
      top_k = Enum.take(retrieved_ids, k)
      relevant_count = Enum.count(top_k, &MapSet.member?(relevant_ids, &1))
      relevant_count / total_relevant
    end
  end

  @doc """
  Computes Normalized Discounted Cumulative Gain (NDCG) at K.

  NDCG = DCG@K / IDCG@K

  Where DCG@K = sum(relevance_i / log2(i + 1)) for i = 1 to K
  IDCG@K is the ideal DCG (perfectly sorted by relevance)
  """
  @spec ndcg_at_k([binary()], %{binary() => float()}, non_neg_integer()) :: float()
  def ndcg_at_k(retrieved_ids, relevance_scores, k) do
    top_k = Enum.take(retrieved_ids, k)

    dcg = compute_dcg(top_k, relevance_scores)
    idcg = compute_idcg(relevance_scores, k)

    if idcg == 0.0 do
      0.0
    else
      dcg / idcg
    end
  end

  @doc """
  Computes Mean Reciprocal Rank (MRR).

  MRR = 1 / rank of first relevant document

  If no relevant document is found, returns 0.
  """
  @spec mrr([binary()], MapSet.t()) :: float()
  def mrr(retrieved_ids, relevant_ids) do
    case Enum.find_index(retrieved_ids, &MapSet.member?(relevant_ids, &1)) do
      nil -> 0.0
      index -> 1.0 / (index + 1)
    end
  end

  @doc """
  Computes Mean Average Precision (MAP).

  MAP = mean of Average Precision across all queries
  AP = sum(Precision@k * rel(k)) / total_relevant

  Where rel(k) = 1 if document at rank k is relevant, 0 otherwise
  """
  @spec average_precision([binary()], MapSet.t()) :: float()
  def average_precision(retrieved_ids, relevant_ids) do
    total_relevant = MapSet.size(relevant_ids)

    if total_relevant == 0 do
      0.0
    else
      {sum_precision, _} =
        retrieved_ids
        |> Enum.with_index(1)
        |> Enum.reduce({0.0, 0}, fn {doc_id, rank}, {sum, rel_count} ->
          if MapSet.member?(relevant_ids, doc_id) do
            new_rel_count = rel_count + 1
            precision_at_rank = new_rel_count / rank
            {sum + precision_at_rank, new_rel_count}
          else
            {sum, rel_count}
          end
        end)

      sum_precision / total_relevant
    end
  end

  @doc """
  Computes all metrics for a single query at multiple K values.
  """
  @spec compute_all(
          retrieved_ids :: [binary()],
          relevant_ids :: MapSet.t(),
          relevance_scores :: %{binary() => float()},
          k_values :: [non_neg_integer()]
        ) :: map()
  def compute_all(retrieved_ids, relevant_ids, relevance_scores, k_values \\ [1, 3, 5, 10]) do
    precision =
      for k <- k_values, into: %{}, do: {k, precision_at_k(retrieved_ids, relevant_ids, k)}

    recall = for k <- k_values, into: %{}, do: {k, recall_at_k(retrieved_ids, relevant_ids, k)}
    ndcg = for k <- k_values, into: %{}, do: {k, ndcg_at_k(retrieved_ids, relevance_scores, k)}

    %{
      precision_at_k: precision,
      recall_at_k: recall,
      ndcg_at_k: ndcg,
      mrr: mrr(retrieved_ids, relevant_ids),
      map: average_precision(retrieved_ids, relevant_ids)
    }
  end

  @doc """
  Computes latency statistics from a list of latency measurements.
  """
  @spec latency_stats([number()]) :: map()
  def latency_stats([]), do: %{avg: 0.0, p50: 0.0, p95: 0.0, p99: 0.0, min: 0.0, max: 0.0}

  def latency_stats(latencies) do
    sorted = Enum.sort(latencies)
    count = length(sorted)

    %{
      avg: Enum.sum(latencies) / count,
      p50: percentile(sorted, 50),
      p95: percentile(sorted, 95),
      p99: percentile(sorted, 99),
      min: List.first(sorted),
      max: List.last(sorted)
    }
  end

  # Private functions

  defp compute_dcg(ranked_ids, relevance_scores) do
    ranked_ids
    |> Enum.with_index(1)
    |> Enum.reduce(0.0, fn {doc_id, rank}, acc ->
      relevance = Map.get(relevance_scores, doc_id, 0.0)
      gain = relevance / :math.log2(rank + 1)
      acc + gain
    end)
  end

  defp compute_idcg(relevance_scores, k) do
    relevance_scores
    |> Map.values()
    |> Enum.sort(:desc)
    |> Enum.take(k)
    |> Enum.with_index(1)
    |> Enum.reduce(0.0, fn {relevance, rank}, acc ->
      gain = relevance / :math.log2(rank + 1)
      acc + gain
    end)
  end

  defp percentile(sorted_list, p) do
    count = length(sorted_list)
    index = (p / 100.0 * (count - 1)) |> Float.round() |> trunc()
    Enum.at(sorted_list, index)
  end
end
