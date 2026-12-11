defmodule Cinegraph.WombieTest do
  use ExUnit.Case, async: false
  alias Cinegraph.Wombie

  defmodule Client do
    def query(query, variables), do: Agent.get(__MODULE__, & &1.(query, variables))
  end

  setup do
    old = Application.get_env(:cinegraph, :wombie_client)
    Application.put_env(:cinegraph, :wombie_client, Client)

    start_supervised!(%{
      id: Client,
      start:
        {Agent, :start_link, [fn -> fn _, _ -> {:error, :unavailable} end end, [name: Client]]}
    })

    Cachex.clear(:movies_cache)

    on_exit(fn ->
      if old,
        do: Application.put_env(:cinegraph, :wombie_client, old),
        else: Application.delete_env(:cinegraph, :wombie_client)

      Cachex.clear(:movies_cache)
    end)

    :ok
  end

  defp cities,
    do: [
      %{
        "id" => "12",
        "name" => "Warsaw",
        "slug" => "warsaw",
        "countryCode" => "PL",
        "countryName" => "Poland"
      }
    ]

  defp movie do
    %{
      "tmdbId" => 208,
      "title" => "Gremlins",
      "hasLocalScreenings" => true,
      "localCoverage" => cities(),
      "wombieUrl" => "https://wombie.com/movies/gremlins-208",
      "wombieCityUrls" => [
        %{
          "citySlug" => "warsaw",
          "cityName" => "Warsaw",
          "url" => "https://wombie.com/in/warsaw/movies/gremlins-208"
        }
      ]
    }
  end

  defp respond(fun), do: Agent.update(Client, fn _ -> fun end)

  test "uses movie-local coverage and canonical URLs independently of release date" do
    assert {:ok, result} = Wombie.normalize_movie(movie())

    assert [%{name: "Warsaw", url: "https://wombie.com/in/warsaw/movies/gremlins-208"}] =
             result.cities

    assert {:ok, nil} = Wombie.normalize_movie(%{"hasLocalScreenings" => false})
  end

  test "rejects unsafe partner destinations" do
    for url <- [
          "http://wombie.com/movies/208",
          "https://wombie.com.evil.test/x",
          "https://evil@wombie.com/x",
          "javascript:alert(1)",
          "//wombie.com/x"
        ] do
      refute Wombie.safe_url?(url)

      assert {:error, :unavailable} =
               Wombie.normalize_movie(Map.put(movie(), "wombieUrl", url))

      assert nil == CinegraphWeb.Helpers.WombieLinks.coverage_url(url, "movie_show")
    end
  end

  test "partial GraphQL responses and malformed responses are unavailable" do
    assert {:error, :unavailable} =
             Wombie.Client.decode(%{
               "data" => %{"movieByTmdbId" => nil},
               "errors" => [%{"message" => "timeout"}]
             })

    assert {:error, :unavailable} = Wombie.Client.decode(%{"data" => nil})

    assert {:ok, %{"movieByTmdbId" => nil}} =
             Wombie.Client.decode(%{"data" => %{"movieByTmdbId" => nil}})
  end

  test "unknown movie is not confused with a request failure and lookup is cached" do
    respond(fn query, _ ->
      if String.contains?(query, "citiesWithMovies"),
        do: {:ok, %{"citiesWithMovies" => cities()}},
        else: {:ok, %{"movieByTmdbId" => nil}}
    end)

    assert {:ok, nil} = Wombie.movie(208)
    respond(fn _, _ -> {:error, :unavailable} end)
    assert {:ok, nil} = Wombie.movie(208)
    assert {:error, :unavailable} = Wombie.movie(999)
  end

  test "a selected city filters links; no selection does not guess the user's location" do
    respond(fn query, vars ->
      if String.contains?(query, "citiesWithMovies") do
        {:ok, %{"citiesWithMovies" => cities()}}
      else
        assert vars == %{"city" => "12"}
        {:ok, %{"nowShowingMovies" => [%{"movie" => movie()}]}}
      end
    end)

    assert {:ok, %{city: nil, movies: []}} = Wombie.listing("")
    assert {:ok, %{city: nil, movies: []}} = Wombie.listing("unknown")

    assert {:ok, %{movies: [%{screening_url: url}], city: %{slug: "warsaw"}}} =
             Wombie.listing("warsaw")

    assert url == "https://wombie.com/in/warsaw/movies/gremlins-208"
  end

  test "movie lookup rejects a mismatched TMDb identity" do
    respond(fn query, _ ->
      if String.contains?(query, "citiesWithMovies"),
        do: {:ok, %{"citiesWithMovies" => cities()}},
        else: {:ok, %{"movieByTmdbId" => movie()}}
    end)

    assert {:error, :unavailable} = Wombie.movie(999)
  end

  test "preserves destination query parameters while adding referral attribution" do
    url =
      CinegraphWeb.Helpers.WombieLinks.coverage_url(
        "https://wombie.com/movies/gremlins-208?lang=pl",
        "movie_show"
      )

    assert URI.decode_query(URI.parse(url).query) == %{
             "lang" => "pl",
             "utm_source" => "cinegraph",
             "utm_medium" => "referral",
             "utm_campaign" => "movie_show"
           }
  end

  test "movie coverage includes foreign cities even when the directory is unavailable" do
    prague = %{
      "id" => "50",
      "name" => "Prague",
      "slug" => "prague",
      "countryCode" => "CZ",
      "countryName" => "Czech Republic"
    }

    film =
      movie()
      |> Map.put("localCoverage", cities() ++ [prague])
      |> Map.update!(
        "wombieCityUrls",
        &(&1 ++
            [
              %{
                "citySlug" => "prague",
                "cityName" => "Prague",
                "url" => "https://wombie.com/in/prague/movies/gremlins-208"
              }
            ])
      )

    respond(fn query, _ ->
      refute query =~ "citiesWithMovies"
      assert query =~ "localCoverage"
      {:ok, %{"movieByTmdbId" => film}}
    end)

    assert {:ok, result} = Wombie.movie(208)
    assert Enum.map(result.cities, & &1.country_code) == ["CZ", "PL"]
    assert %{country: "CZ", city: nil} = Wombie.selection(result.cities, "CZ", "warsaw")

    assert %{country: "CZ", city: %{slug: "prague"}} =
             Wombie.selection(result.cities, "", "prague")
  end

  test "directory reads past 100 cities and caches the complete result" do
    respond(fn query, %{"offset" => offset} ->
      assert query =~ "offset: $offset"

      rows =
        for id <- (offset + 1)..min(offset + 100, 101),
            do: %{
              "id" => "#{id}",
              "name" => "City #{id}",
              "slug" => "city-#{id}",
              "countryCode" => "CZ",
              "countryName" => "Czech Republic"
            }

      {:ok, %{"citiesWithMovies" => rows}}
    end)

    assert {:ok, cities} = Wombie.cities()
    assert length(cities) == 101
    respond(fn _, _ -> {:error, :unavailable} end)
    assert {:ok, ^cities} = Wombie.cities()
  end

  test "failed later directory page never becomes a partial success" do
    respond(fn _, %{"offset" => offset} ->
      if offset == 0 do
        {:ok,
         %{
           "citiesWithMovies" =>
             for(
               id <- 1..100,
               do: %{
                 "id" => "#{id}",
                 "name" => "City #{id}",
                 "slug" => "city-#{id}",
                 "countryCode" => "PL",
                 "countryName" => "Poland"
               }
             )
         }}
      else
        {:error, :unavailable}
      end
    end)

    assert {:error, :unavailable} = Wombie.cities()
  end
end
