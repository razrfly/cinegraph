defmodule CinegraphWeb.SitemapController do
  use CinegraphWeb, :controller
  alias Cinegraph.Sitemap.Store

  def index(conn, _), do: serve(conn, "sitemap.xml", "application/xml", "public, max-age=300")

  def show(conn, %{"filename" => suffix}) do
    name = "sitemap-" <> suffix

    if Store.shard?(name) do
      serve(conn, name, "application/gzip", "public, max-age=86400, immutable, no-transform")
    else
      send_resp(conn, 404, "")
    end
  end

  defp serve(conn, name, type, cache) do
    case Store.adapter().get(name) do
      {:ok, body, _} ->
        conn
        |> put_resp_content_type(type, nil)
        |> put_resp_header("cache-control", cache)
        |> send_resp(200, body)

      {:error, :not_found} when name != "sitemap.xml" ->
        send_resp(conn, 404, "")

      {:error, _} ->
        conn
        |> put_resp_header("cache-control", "no-store")
        |> put_resp_header("retry-after", "300")
        |> send_resp(503, "")
    end
  end
end
