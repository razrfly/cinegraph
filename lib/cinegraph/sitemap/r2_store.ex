defmodule Cinegraph.Sitemap.R2Store do
  @moduledoc "R2 origin access. Compare the current index ETag at publication time."
  @behaviour Cinegraph.Sitemap.Store
  alias ExAws.S3

  defp bucket, do: Application.fetch_env!(:cinegraph, :r2) |> Keyword.fetch!(:bucket)

  @impl true
  def get(name) do
    with {:ok, %{body: body, headers: headers}} <-
           request(S3.get_object(bucket(), "sitemaps/" <> name)) do
      case Enum.find_value(headers, fn {k, v} -> if String.downcase(k) == "etag", do: v end) do
        nil -> {:error, :missing_etag}
        etag -> {:ok, body, etag}
      end
    end
  end

  @impl true
  def put(name, body, expected) do
    type = if String.ends_with?(name, ".gz"), do: "application/gzip", else: "application/xml"
    op = S3.put_object(bucket(), "sitemaps/" <> name, body, content_type: type)

    condition =
      if expected == :new, do: %{"if-none-match" => "*"}, else: %{"if-match" => expected}

    with {:ok, _} <- request(%{op | headers: Map.merge(op.headers, condition)}), do: :ok
  end

  defp request(op) do
    with {:ok, config} <- Cinegraph.R2Config.aws_config() do
      overrides = Application.get_env(:cinegraph, :sitemap_http_options, %{})

      case ExAws.request(op, Map.merge(config, overrides)) do
        {:error, {:http_error, 404, _}} -> {:error, :not_found}
        {:error, {:http_error, 412, _}} -> {:error, :conflict}
        {:error, _} -> {:error, :storage_unavailable}
        result -> result
      end
    end
  end
end
