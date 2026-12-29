defmodule Cinegraph.Sitemap.Publisher do
  @moduledoc """
  Generate a snapshot, then publish immutable objects outside the DB transaction.
  The conditional index PUT is the only step that changes the active generation.
  """
  alias Cinegraph.Repo
  alias Cinegraph.Sitemap.{Store, Validation, R2Store}
  require Logger

  @index "sitemap.xml"
  @host "https://cinegraph.org"

  def publish(host, urls) do
    store = Store.adapter()
    version = Base.encode16(:crypto.strong_rand_bytes(16), case: :lower)

    with :ok <- check_host(store, host),
         {:ok, previous, etag} <- current(store),
         {:ok, files} <- generate(host, version, urls),
         {:ok, index} <- stage(files, host, version, previous, store),
         :ok <- activate(store, index, etag) do
      Logger.info("Published sitemap generation #{version}")
      :ok
    end
  rescue
    error -> {:error, error}
  end

  defp check_host(R2Store, host) when host != @host, do: {:error, :invalid_production_host}
  defp check_host(_, _), do: :ok

  defp current(store) do
    case store.get(@index) do
      {:error, :not_found} -> {:ok, "", :new}
      result -> result
    end
  end

  defp generate(host, version, urls) do
    # Retain only compressed files in memory, never the full URL collection.
    Repo.transaction(
      fn ->
        urls.()
        |> Stream.map(fn url ->
          unless String.starts_with?(url.loc, host <> "/") and byte_size(url.loc) < 2048 and
                   not String.contains?(url.loc, ["?", "#", " ", "\n", "\r", "\t"]) do
            Repo.rollback(:invalid_sitemap_url)
          end

          url
        end)
        |> Sitemapper.generate(name: version, sitemap_url: host, gzip: true)
        |> Enum.to_list()
      end,
      timeout: :infinity
    )
  end

  defp stage(files, host, version, previous, store) do
    {{_, gzip}, shards} = List.pop_at(files, -1)
    xml = :zlib.gunzip(gzip)
    names = Validation.shards!(xml, host)
    unless names == Enum.map(shards, &elem(&1, 0)), do: raise("Sitemap index mismatch")
    count = Enum.sum_by(shards, fn {_, bytes} -> Validation.count!(bytes) end)

    with :ok <- check_coverage(previous, count),
         :ok <- upload(store, shards) do
      stamp = System.system_time(:second)

      index =
        String.replace(
          xml,
          "</sitemapindex>",
          "<!-- published=#{stamp} urls=#{count} -->\n</sitemapindex>"
        )

      with :ok <- verified_put(store, "sitemap-#{version}.xml", index, :new), do: {:ok, index}
    end
  end

  defp check_coverage(previous, count) do
    case metadata(previous) do
      {_, old} when count * 5 < old * 4 -> {:error, :coverage_drop}
      _ -> :ok
    end
  end

  def metadata(xml) do
    case Regex.run(~r/<!-- published=(\d+) urls=(\d+) -->/, xml) do
      [_, time, count] -> {String.to_integer(time), String.to_integer(count)}
      _ -> nil
    end
  end

  defp upload(store, shards) do
    Enum.reduce_while(shards, :ok, fn {name, bytes}, :ok ->
      case verified_put(store, name, bytes, :new) do
        :ok -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  defp verified_put(store, name, body, expected) do
    with :ok <- store.put(name, body, expected),
         {:ok, ^body, _} <- store.get(name) do
      :ok
    else
      {:ok, _, _} -> {:error, :readback_mismatch}
      error -> error
    end
  end

  defp activate(store, index, etag), do: verified_put(store, @index, index, etag)

  @doc "Restore a retained generation after checking all referenced shards."
  def restore(version) do
    store = Store.adapter()

    with true <- Regex.match?(~r/\A[0-9a-f]{32}\z/, version),
         {:ok, _, etag} <- current(store),
         {:ok, index, _} <- store.get("sitemap-#{version}.xml"),
         :ok <- verify(index, @host, &store.get/1) do
      activate(store, index, etag)
    else
      false -> {:error, :invalid_version}
      error -> error
    end
  end

  def verify(index, host, fetch) do
    {_, expected} = metadata(index)

    total =
      Validation.shards!(index, host)
      |> Enum.sum_by(fn name ->
        {:ok, gzip, _} = fetch.(name)
        Validation.count!(gzip)
      end)

    if total == expected, do: :ok, else: {:error, :count_mismatch}
  rescue
    _ -> {:error, :invalid_snapshot}
  end
end
