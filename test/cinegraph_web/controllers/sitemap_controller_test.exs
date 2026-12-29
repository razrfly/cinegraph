defmodule CinegraphWeb.SitemapControllerTest do
  use CinegraphWeb.ConnCase, async: false
  alias Cinegraph.Sitemap.{Publisher, Validation, R2Store, LocalStore}
  @host "https://cinegraph.org"

  defmodule Origin do
    # Keep objects independent of the publishing and serving processes.
    @behaviour ExAws.Request.HttpClient
    @impl true
    def request(
          method,
          "https://test-account.r2.cloudflarestorage.com/cinegraph-test/sitemaps/" <> key,
          data,
          headers,
          _
        ) do
      headers = Map.new(headers, fn {k, v} -> {String.downcase(k), v} end)
      true = String.starts_with?(headers["authorization"], "AWS4-HMAC-SHA256")

      Agent.get_and_update(__MODULE__, fn state ->
        current = Map.get(state, key)

        case method do
          :get ->
            if current do
              {body, tag} = current
              {{:ok, %{status_code: 200, body: body, headers: [{"ETag", tag}]}}, state}
            else
              {{:ok, %{status_code: 404, body: "", headers: []}}, state}
            end

          :put ->
            cond do
              state[:fail] == :all or (state[:fail] == :index and key == "sitemap.xml") ->
                {{:ok, %{status_code: 500, body: "", headers: []}}, state}

              (current == nil and headers["if-none-match"] == "*") or
                  (current != nil and headers["if-match"] == elem(current, 1)) ->
                tag = ~s("#{Ecto.UUID.generate()}")

                {{:ok, %{status_code: 200, body: "", headers: []}},
                 Map.put(state, key, {data, tag})}

              true ->
                {{:ok, %{status_code: 412, body: "", headers: []}}, state}
            end
        end
      end)
    end
  end

  @moduletag :tmp_dir
  setup %{tmp_dir: dir} do
    for {key, value} <- [
          sitemap_store: R2Store,
          sitemap_http_options: %{http_client: Origin, retries: [max_attempts: 1]},
          sitemap_dir: dir
        ] do
      old = Application.fetch_env(:cinegraph, key)
      Application.put_env(:cinegraph, key, value)

      on_exit(fn ->
        case old do
          :error -> Application.delete_env(:cinegraph, key)
          {:ok, v} -> Application.put_env(:cinegraph, key, v)
        end
      end)
    end

    start_supervised!(%{id: Origin, start: {Agent, :start_link, [fn -> %{} end, [name: Origin]]}})
    :ok
  end

  defp publish(n) do
    Publisher.publish(@host, fn ->
      Stream.map(1..n, &%Sitemapper.URL{loc: "#{@host}/movies/movie-#{&1}"})
    end)
  end

  defp index do
    conn = build_conn() |> put_req_header("accept", "application/xml") |> get("/sitemap.xml")
    assert ["application/xml"] = get_resp_header(conn, "content-type")
    response(conn, 200)
  end

  @tag timeout: 120_000
  test "a fresh reader can fetch the full multi-shard snapshot with no local files" do
    assert :ok = publish(50_001)
    xml = Task.async(fn -> index() end) |> Task.await()
    assert [_, _] = Validation.shards!(xml, @host)

    assert :ok =
             Publisher.verify(xml, @host, fn name ->
               conn = get(build_conn(), "/" <> name)
               assert ["application/gzip"] = get_resp_header(conn, "content-type")
               assert [] = get_resp_header(conn, "content-encoding")
               {:ok, response(conn, 200), nil}
             end)
  end

  test "worker publishes actual database streams to disk and omits the homepage redirect" do
    Application.put_env(:cinegraph, :sitemap_store, LocalStore)
    assert :ok = Cinegraph.Workers.SitemapWorker.perform(%Oban.Job{args: %{}})
    xml = index()
    assert {_, count} = Publisher.metadata(xml)
    assert count == Cinegraph.Sitemap.url_count().total
    [name | _] = Validation.shards!(xml, @host)
    body = get(build_conn(), "/" <> name) |> response(200) |> :zlib.gunzip()
    assert body =~ "<loc>https://cinegraph.org/movies</loc>"
    refute body =~ "<loc>https://cinegraph.org</loc>"
  end

  test "failed upload, transaction rollback and abrupt coverage drop leave current index alone" do
    assert :ok = publish(10)
    old = index()
    assert {:error, :coverage_drop} = publish(2)

    assert {:error, :aborted} =
             Publisher.publish(@host, fn -> Cinegraph.Repo.rollback(:aborted) end)

    Agent.update(Origin, &Map.put(&1, :fail, :all))
    assert {:error, :storage_unavailable} = publish(11)
    assert index() == old
  end

  test "stale writes fail and previous generations remain usable for rollback" do
    assert :ok = publish(5)
    {:ok, first, tag} = R2Store.get("sitemap.xml")
    [name] = Validation.shards!(first, @host)
    version = String.slice(name, 8, 32)
    assert :ok = publish(6)
    assert {:error, :conflict} = R2Store.put("sitemap.xml", first, tag)
    refute index() == first
    assert :ok = Publisher.restore(version)
    assert index() == first
  end

  test "rejects arbitrary objects, missing shards, and alternate production hosts" do
    assert response(get(build_conn(), "/sitemap.xml"), 503) == ""

    for path <- [
          "/sitemap-any.xml",
          "/sitemap-..%2Fsecret.xml.gz",
          "/sitemap-#{String.duplicate("a", 32)}-00001.xml.gz"
        ] do
      assert response(get(build_conn(), path), 404) == ""
    end

    assert {:error, :invalid_production_host} = Publisher.publish("http://other", fn -> [] end)

    assert {:error, :invalid_sitemap_url} =
             Publisher.publish(@host, fn -> [%Sitemapper.URL{loc: "https://other/movies"}] end)
  end

  test "public audit detects missed jobs and corrupt shards" do
    alias Cinegraph.Workers.SitemapAuditWorker
    assert :ok = publish(2)
    now = System.system_time(:second)
    assert :ok = SitemapAuditWorker.check(&R2Store.get/1, now)
    assert {:error, :stale_index} = SitemapAuditWorker.check(&R2Store.get/1, now + 101_000)

    assert {:error, :invalid_snapshot} =
             SitemapAuditWorker.check(
               fn
                 "sitemap.xml" -> R2Store.get("sitemap.xml")
                 _ -> {:ok, "corrupt", nil}
               end,
               now
             )
  end

  test "a failed final index write leaves all old shard links valid" do
    assert :ok = publish(4)
    previous = index()
    Agent.update(Origin, &Map.put(&1, :fail, :index))
    assert {:error, :storage_unavailable} = publish(6)
    assert index() == previous
    assert :ok = Publisher.verify(previous, @host, &R2Store.get/1)
  end

  test "directory canonicals are in the initial response for crawlers" do
    for path <- ~w(/movies /people /lists /awards /algorithms /six-degrees) do
      body = get(build_conn(), path) |> html_response(200)
      assert body =~ ~s|rel="canonical" href="#{@host}#{path}"|
    end
  end

  test "reserved slugs and empty names cannot leak into published URLs" do
    for {name, slug} <- [
          {"Sitemap test", "sitemap-test-1135"},
          {"Legacy", "legacy"},
          {"", "empty-name-test"}
        ] do
      Cinegraph.Repo.insert!(%Cinegraph.Festivals.FestivalOrganization{name: name, slug: slug})
    end

    assert :ok = Cinegraph.Sitemap.generate_and_persist()
    xml = index()

    urls =
      for name <- Validation.shards!(xml, @host) do
        {:ok, body, _} = R2Store.get(name)
        :zlib.gunzip(body)
      end
      |> Enum.join()

    assert urls =~ "/awards/sitemap-test-1135</loc>"
    refute urls =~ "/awards/legacy</loc>"
    refute urls =~ "/awards/empty-name-test</loc>"
  end
end
