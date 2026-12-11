defmodule Cinegraph.Wombie do
  @moduledoc """
  Read-only, cached Wombie screening coverage. TMDb release dates never imply coverage.
  Successful responses expire after five minutes; failures are cached briefly to
  protect both sites. Partial GraphQL responses are unavailable, never empty.
  """
  @fields "tmdbId title posterUrl releaseDate hasLocalScreenings localCoverage { id name slug countryCode countryName } wombieUrl wombieCityUrls { citySlug cityName url }"
  @limit 100

  @city_fields "id name slug countryCode countryName"

  def cities, do: cached(:cities_v2, fn -> city_pages(0, []) end)

  # Never turn a truncated or repeated directory page into complete coverage.
  defp city_pages(offset, acc) when offset < 10_000 do
    with {:ok, %{"citiesWithMovies" => rows}} when is_list(rows) <-
           request(
             "query($offset: Int!) { citiesWithMovies(limit: 100, offset: $offset) { #{@city_fields} } }",
             %{"offset" => offset}
           ),
         true <- Enum.all?(rows, &valid_city?/1),
         cities = Enum.map(rows, &normalize_city/1),
         true <- length(Enum.uniq_by(acc ++ cities, & &1.id)) == length(acc) + length(cities) do
      if length(rows) < @limit,
        do: {:ok, Enum.sort_by(acc ++ cities, &{&1.country_name, &1.name, &1.id})},
        else: city_pages(offset + @limit, acc ++ cities)
    else
      _ -> {:error, :unavailable}
    end
  end

  defp city_pages(_, _), do: {:error, :unavailable}

  def countries(cities) do
    cities
    |> Enum.map(&%{code: &1.country_code, name: &1.country_name})
    |> Enum.uniq_by(& &1.code)
    |> Enum.sort_by(& &1.name)
  end

  def selection(cities, country, slug) do
    city =
      Enum.find(
        cities,
        &(&1.slug == slug and (country in [nil, ""] or &1.country_code == country))
      )

    country = if city, do: city.country_code, else: country || ""
    country = if Enum.any?(cities, &(&1.country_code == country)), do: country, else: ""
    %{country: country, city: city, cities: Enum.filter(cities, &(&1.country_code == country))}
  end

  def movie(tmdb_id) when is_integer(tmdb_id) and tmdb_id > 0 do
    cached({:movie_v2, tmdb_id}, fn ->
      with {:ok, %{"movieByTmdbId" => movie}} <-
             request("query($id: Int!) { movieByTmdbId(tmdbId: $id) { #{@fields} } }", %{
               "id" => tmdb_id
             }) do
        case movie do
          nil -> {:ok, nil}
          %{"tmdbId" => ^tmdb_id} -> normalize_movie(movie)
          _ -> {:error, :unavailable}
        end
      else
        _ -> {:error, :unavailable}
      end
    end)
  end

  def movie(_), do: {:ok, nil}

  def listing(slug, country \\ "") do
    with {:ok, cities} <- cities() do
      selection = selection(cities, country, slug)

      case selection.city do
        nil ->
          {:ok,
           %{cities: cities, country: selection.country, city: nil, movies: [], limited: false}}

        city ->
          with {:ok, result} <- city_movies(city) do
            {:ok, Map.merge(result, %{cities: cities, country: city.country_code, city: city})}
          end
      end
    end
  end

  defp city_movies(city) do
    cached({:city_v2, city.id}, fn ->
      with {:ok, %{"nowShowingMovies" => rows}} when is_list(rows) <-
             request(
               "query($city: ID!) { nowShowingMovies(cityId: $city, limit: 100) { movie { #{@fields} } } }",
               %{"city" => city.id}
             ) do
        normalized =
          Enum.map(rows, fn
            %{"movie" => movie} -> normalize_movie(movie)
            _ -> {:error, :unavailable}
          end)

        if Enum.any?(normalized, &match?({:error, _}, &1)) do
          {:error, :unavailable}
        else
          movies =
            for {:ok, movie} <- normalized,
                movie != nil,
                link = Enum.find(movie.cities, &(&1.slug == city.slug)),
                do: Map.put(movie, :screening_url, link.url)

          {:ok, %{movies: Enum.uniq_by(movies, & &1.tmdb_id), limited: length(rows) >= @limit}}
        end
      else
        _ -> {:error, :unavailable}
      end
    end)
  end

  @doc false
  def normalize_movie(%{"hasLocalScreenings" => false}), do: {:ok, nil}

  def normalize_movie(
        %{
          "tmdbId" => id,
          "title" => title,
          "hasLocalScreenings" => true,
          "localCoverage" => coverage,
          "wombieCityUrls" => links,
          "wombieUrl" => url
        } = movie
      )
      when is_integer(id) and id > 0 and is_binary(title) and is_list(coverage) and is_list(links) do
    if safe_url?(url) and Enum.all?(coverage, &valid_city?/1) and Enum.all?(links, &valid_link?/1) do
      by_slug = Map.new(links, &{&1["citySlug"], &1["url"]})

      cities =
        Enum.map(coverage, fn city ->
          city |> normalize_city() |> Map.put(:url, by_slug[city["slug"]])
        end)

      if Enum.all?(cities, &safe_url?(&1.url)) do
        {:ok,
         %{
           tmdb_id: id,
           title: title,
           poster_url: movie["posterUrl"],
           release_date: movie["releaseDate"],
           url: url,
           cities:
             cities |> Enum.uniq_by(& &1.id) |> Enum.sort_by(&{&1.country_name, &1.name, &1.id})
         }}
      else
        {:error, :unavailable}
      end
    else
      {:error, :unavailable}
    end
  end

  def normalize_movie(_), do: {:error, :unavailable}

  defp normalize_city(city),
    do: %{
      id: city["id"],
      name: city["name"],
      slug: city["slug"],
      country_code: city["countryCode"],
      country_name: city["countryName"]
    }

  def safe_url?(url) when is_binary(url) do
    case URI.parse(url) do
      %URI{scheme: "https", host: "wombie.com", port: 443, userinfo: nil, path: "/" <> _} -> true
      _ -> false
    end
  end

  def safe_url?(_), do: false

  defp valid_link?(%{"citySlug" => slug, "cityName" => name, "url" => url}),
    do: is_binary(slug) and slug != "" and is_binary(name) and name != "" and safe_url?(url)

  defp valid_link?(_), do: false

  defp valid_city?(city) when is_map(city) do
    Enum.all?(["id", "name", "slug", "countryCode", "countryName"], fn key ->
      is_binary(city[key]) and String.trim(city[key]) != ""
    end)
  end

  defp valid_city?(_), do: false

  defp request(query, variables) do
    client = Application.get_env(:cinegraph, :wombie_client, Cinegraph.Wombie.Client)
    client.query(query, variables)
  end

  defp cached(key, fun) do
    case Cachex.fetch(:movies_cache, {__MODULE__, key}, fn ->
           result = fun.()
           ttl = if match?({:ok, _}, result), do: :timer.minutes(5), else: :timer.seconds(20)
           {:commit, result, ttl: ttl}
         end) do
      {:ok, result} -> result
      {:commit, result} -> result
      {:commit, result, _options} -> result
      _ -> {:error, :unavailable}
    end
  rescue
    _ -> {:error, :unavailable}
  end
end
