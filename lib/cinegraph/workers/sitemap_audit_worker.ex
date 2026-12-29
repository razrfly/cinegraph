defmodule Cinegraph.Workers.SitemapAuditWorker do
  @moduledoc "Check the public sitemap through the CDN after the nightly publication window."
  use Oban.Worker, queue: :maintenance, max_attempts: 2, priority: 3
  alias Cinegraph.Sitemap.{Publisher, Store, R2Store}
  require Logger

  @host "https://cinegraph.org"

  @impl true
  def perform(_) do
    if Store.adapter() == R2Store do
      case check(&fetch/1, System.system_time(:second)) do
        :ok ->
          :ok

        {:error, reason} = error ->
          Logger.error("Public sitemap audit failed: #{inspect(reason)}")
          error
      end
    else
      :ok
    end
  end

  def check(fetch, now) do
    with {:ok, index, _} <- fetch.("sitemap.xml"),
         {time, _} <- Publisher.metadata(index),
         true <- (now - time) in 0..100_800 do
      Publisher.verify(index, @host, fetch)
    else
      nil -> {:error, :missing_metadata}
      false -> {:error, :stale_index}
      error -> error
    end
  end

  defp fetch(name) do
    case HTTPoison.get(@host <> "/" <> name, [{"Accept-Encoding", "identity"}],
           recv_timeout: 15_000
         ) do
      {:ok, %{status_code: 200, body: body}} -> {:ok, body, nil}
      {:ok, %{status_code: status}} -> {:error, {name, status}}
      {:error, _} -> {:error, {name, :unreachable}}
    end
  end
end
