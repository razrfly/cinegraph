defmodule Cinegraph.Sitemap do
  @moduledoc """
  Generates XML sitemaps for the Cinegraph website.
  Uses Sitemapper to generate sitemaps for movies, people, lists, and awards.

  ## URL Types
  - Static pages (/movies, /people, /lists, /awards)
  - Movies (/movies/:slug)
  - People (/people/:slug)
  - Lists (/lists/:slug)
  - Awards (/awards/:slug)

  ## Usage
  The sitemap is generated daily by an Oban worker and published to R2 in production.
  The public index is /sitemap.xml.
  """

  alias Cinegraph.Repo
  alias Cinegraph.Movies.Movie
  alias Cinegraph.Movies.Person
  alias Cinegraph.Lists.ListSlugs
  alias Cinegraph.Festivals.FestivalOrganization
  import Ecto.Query

  @site_url "https://cinegraph.org"

  @doc """
  Generates and persists a sitemap for the website.
  Uses Repo.transaction with :infinity timeout for long-running sitemap generation.

  ## Options
  * `:host` - Override host for URL generation

  Returns :ok on success or {:error, reason} on failure.
  """
  def generate_and_persist(opts \\ []) do
    host = get_base_url(opts)
    Cinegraph.Sitemap.Publisher.publish(host, fn -> stream_urls(opts) end)
  end

  @doc """
  Creates a stream of all URLs for the sitemap.
  Combines static pages, movies, people, lists, and awards.
  """
  def stream_urls(opts \\ []) do
    [
      static_urls(opts),
      movie_urls(opts),
      person_urls(opts),
      list_urls(opts),
      award_urls(opts)
    ]
    |> Enum.reduce(Stream.concat([]), fn stream, acc ->
      Stream.concat(acc, stream)
    end)
  end

  @doc """
  Returns count of URLs that would be included in sitemap.
  Useful for monitoring and statistics.
  """
  def url_count do
    movies = Repo.aggregate(eligible(Movie), :count)
    people = Repo.aggregate(eligible(Person), :count)
    lists = length(list_slugs())
    awards = Repo.aggregate(eligible(FestivalOrganization), :count)
    static = length(static_urls([]))

    %{
      static: static,
      movies: movies,
      people: people,
      lists: lists,
      awards: awards,
      total: static + movies + people + lists + awards
    }
  end

  # Keep the query for coverage reporting identical to the streamed snapshot.
  # Numeric movie/person segments resolve as IDs and /legacy is a separate route.
  defp eligible(schema) do
    label = if schema == Movie, do: :title, else: :name

    query =
      from row in schema,
        where: fragment("btrim(?) <> ''", field(row, ^label)),
        where: fragment("? ~ '^[A-Za-z0-9_~-][A-Za-z0-9._~-]*$'", row.slug),
        where: row.slug != "legacy"

    case schema do
      Movie ->
        from row in query,
          where: row.slug != "discover" and fragment("? !~ '^[-]{0,1}[0-9]+$'", row.slug)

      Person ->
        from row in query, where: fragment("? !~ '^[-]{0,1}[0-9]+$'", row.slug)

      FestivalOrganization ->
        query
    end
  end

  defp static_urls(opts) do
    for path <- ~w(/movies /algorithms /people /lists /awards /six-degrees) do
      %Sitemapper.URL{loc: get_base_url(opts) <> path}
    end
  end

  # Returns a stream of all movies with slugs
  defp movie_urls(opts) do
    base_url = get_base_url(opts)

    from(m in eligible(Movie),
      select: %{
        slug: m.slug,
        updated_at: m.updated_at,
        release_date: m.release_date
      }
    )
    |> Repo.stream()
    |> Stream.map(fn movie ->
      lastmod = to_date(movie.updated_at)
      priority = calculate_movie_priority(movie.release_date)
      changefreq = calculate_movie_changefreq(movie.release_date)

      %Sitemapper.URL{
        loc: "#{base_url}/movies/#{movie.slug}",
        changefreq: changefreq,
        priority: priority,
        lastmod: lastmod
      }
    end)
  end

  # Returns a stream of all people with slugs
  defp person_urls(opts) do
    base_url = get_base_url(opts)

    from(p in eligible(Person),
      select: %{
        slug: p.slug,
        updated_at: p.updated_at,
        popularity: p.popularity
      }
    )
    |> Repo.stream()
    |> Stream.map(fn person ->
      lastmod = to_date(person.updated_at)
      priority = calculate_person_priority(person.popularity)

      %Sitemapper.URL{
        loc: "#{base_url}/people/#{person.slug}",
        changefreq: :weekly,
        priority: priority,
        lastmod: lastmod
      }
    end)
  end

  defp list_slugs do
    ListSlugs.all_slugs()
    |> Enum.filter(&(&1 != "legacy" and Regex.match?(~r/\A[A-Za-z0-9_~-][A-Za-z0-9._~-]*\z/, &1)))
    |> Enum.uniq()
  end

  defp list_urls(opts) do
    base_url = get_base_url(opts)

    list_slugs()
    |> Stream.map(fn slug ->
      %Sitemapper.URL{
        loc: "#{base_url}/lists/#{slug}",
        changefreq: :weekly,
        priority: 0.8
      }
    end)
  end

  # Returns a stream of all awards/festival organizations
  defp award_urls(opts) do
    base_url = get_base_url(opts)

    from(f in eligible(FestivalOrganization),
      select: %{
        slug: f.slug,
        updated_at: f.updated_at
      }
    )
    |> Repo.stream()
    |> Stream.map(fn festival ->
      lastmod = to_date(festival.updated_at)

      %Sitemapper.URL{
        loc: "#{base_url}/awards/#{festival.slug}",
        changefreq: :weekly,
        priority: 0.8,
        lastmod: lastmod
      }
    end)
  end

  # Calculate priority for movies based on recency
  defp calculate_movie_priority(release_date) do
    if release_date do
      days_since_release = Date.diff(Date.utc_today(), release_date)

      cond do
        # Recent releases get highest priority
        days_since_release <= 90 -> 0.9
        days_since_release <= 365 -> 0.8
        days_since_release <= 365 * 3 -> 0.7
        days_since_release <= 365 * 10 -> 0.6
        true -> 0.5
      end
    else
      0.5
    end
  end

  # Calculate changefreq for movies based on release date
  defp calculate_movie_changefreq(release_date) do
    if release_date do
      days_since_release = Date.diff(Date.utc_today(), release_date)

      cond do
        # New releases - might get more data
        days_since_release <= 30 -> :daily
        days_since_release <= 90 -> :weekly
        # Older movies - rarely change
        true -> :monthly
      end
    else
      :monthly
    end
  end

  # Calculate priority for people based on popularity
  defp calculate_person_priority(nil), do: 0.5

  defp calculate_person_priority(popularity) do
    cond do
      popularity >= 50 -> 0.9
      popularity >= 20 -> 0.8
      popularity >= 10 -> 0.7
      popularity >= 5 -> 0.6
      true -> 0.5
    end
  end

  # Convert various datetime types to Date
  defp to_date(nil), do: nil
  defp to_date(%NaiveDateTime{} = naive_dt), do: NaiveDateTime.to_date(naive_dt)
  defp to_date(%DateTime{} = dt), do: DateTime.to_date(dt)
  defp to_date(%Date{} = date), do: date

  # Get the base URL
  defp get_base_url(opts) do
    Keyword.get(opts, :host, @site_url)
  end
end
