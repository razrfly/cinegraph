defmodule Cinegraph.Sitemap.Validation do
  @moduledoc "Check generated XML and limits without building a DOM of the catalog."
  alias Cinegraph.Sitemap.Store

  def shards!(xml, host) do
    count = validate!(xml, ~c"sitemapindex", ~c"sitemap")

    names =
      for [_, url] <- Regex.scan(~r/<loc>([^<]+)<\/loc>/, xml) do
        name = String.replace_prefix(url, host <> "/", "")
        unless Store.shard?(name) and url == host <> "/" <> name, do: raise("Invalid shard URL")
        name
      end

    unless length(Enum.uniq(names)) == count, do: raise("Invalid index entries")
    names
  end

  def count!(gzip) do
    gzip |> :zlib.gunzip() |> validate!(~c"urlset", ~c"url")
  end

  defp validate!(xml, root, entry) do
    if byte_size(xml) > 52_428_800 or String.contains?(xml, "<!DOCTYPE"),
      do: raise("Invalid sitemap payload")

    event = fn
      {:startElement, ~c"http://www.sitemaps.org/schemas/sitemap/0.9", ^root, _, _}, _, nil ->
        {0, 0}

      {:startElement, _, ^entry, _, _}, _, {n, l} ->
        {n + 1, l}

      {:startElement, _, ~c"loc", _, _}, _, {n, l} ->
        {n, l + 1}

      _, _, state ->
        state
    end

    case :xmerl_sax_parser.stream(String.trim_trailing(xml), event_fun: event, event_state: nil) do
      {:ok, {n, n}, ""} when n in 1..50_000 -> n
      _ -> raise "Malformed or empty sitemap"
    end
  end
end
