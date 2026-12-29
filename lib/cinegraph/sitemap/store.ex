defmodule Cinegraph.Sitemap.Store do
  @moduledoc "Versioned sitemap objects. Only the public index may be replaced."
  @callback get(String.t()) :: {:ok, binary(), binary()} | {:error, term()}
  @callback put(String.t(), binary(), :new | binary()) :: :ok | {:error, term()}

  def adapter, do: Application.get_env(:cinegraph, :sitemap_store, Cinegraph.Sitemap.LocalStore)
  def shard?(name), do: Regex.match?(~r/\Asitemap-[0-9a-f]{32}-[0-9]{5}\.xml\.gz\z/, name)
end

defmodule Cinegraph.Sitemap.LocalStore do
  @moduledoc "Development and test storage with atomic file replacement."
  @behaviour Cinegraph.Sitemap.Store
  defp path(name),
    do:
      Path.join(
        Application.get_env(
          :cinegraph,
          :sitemap_dir,
          Path.join(System.tmp_dir!(), "cinegraph-sitemaps")
        ),
        name
      )

  @impl true
  def get(name) do
    case File.read(path(name)) do
      {:ok, body} -> {:ok, body, :crypto.hash(:sha256, body)}
      {:error, :enoent} -> {:error, :not_found}
      error -> error
    end
  end

  @impl true
  def put(name, body, expected) do
    file = path(name)

    :global.trans({file, self()}, fn ->
      case {get(name), expected} do
        {{:error, :not_found}, :new} -> replace(file, body)
        {{:ok, _, ^expected}, _} -> replace(file, body)
        _ -> {:error, :conflict}
      end
    end)
  end

  defp replace(file, body) do
    tmp = file <> "." <> Ecto.UUID.generate()

    with :ok <- File.mkdir_p(Path.dirname(file)),
         :ok <- File.write(tmp, body, [:exclusive]),
         do: File.rename(tmp, file)
  end
end
