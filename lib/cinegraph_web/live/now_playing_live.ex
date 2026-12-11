defmodule CinegraphWeb.NowPlayingLive do
  @moduledoc "City-scoped movie discovery using actual Wombie screening coverage."
  use CinegraphWeb, :live_view
  import Ecto.Query
  alias Cinegraph.Movies.Movie
  alias CinegraphWeb.Helpers.WombieLinks

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     assign(socket,
       page_title: "Now Showing",
       active_nav: "Now Showing",
       movies: [],
       cards: [],
       cities: [],
       city: nil,
       selected_city: "",
       selected_country: "",
       status: :loading,
       limited: false
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    slug = Map.get(params, "city", "")
    country = Map.get(params, "country", "")

    {:noreply,
     socket
     |> assign(
       selected_city: slug,
       selected_country: country,
       status: :loading,
       city: nil,
       cards: [],
       movies: [],
       limited: false
     )
     |> start_async(:screenings, fn -> load_listing(slug, country) end)}
  end

  @impl true
  def handle_event("change_location", params, socket) do
    country = Map.get(params, "country", "")

    city =
      if country == socket.assigns.selected_country, do: Map.get(params, "city", ""), else: ""

    selection = Cinegraph.Wombie.selection(socket.assigns.cities, country, city)

    params = %{
      country: selection.country,
      city: if(selection.city, do: selection.city.slug, else: "")
    }

    {:noreply, push_patch(socket, to: ~p"/now-playing?#{params}")}
  end

  def handle_event("retry", _, socket) do
    slug = socket.assigns.selected_city
    country = socket.assigns.selected_country

    {:noreply,
     socket
     |> assign(:status, :loading)
     |> start_async(:screenings, fn -> load_listing(slug, country) end)}
  end

  @impl true
  def handle_async(:screenings, {:ok, {:ok, result}}, socket) do
    {:noreply,
     assign(socket,
       cities: result.cities,
       city: result.city,
       selected_country: result.country,
       cards: result.cards,
       movies: result.local_movies,
       limited: result.limited,
       status: :ready
     )}
  end

  def handle_async(:screenings, _, socket), do: {:noreply, assign(socket, :status, :unavailable)}

  defp load_listing(slug, country) do
    with {:ok, result} <- Cinegraph.Wombie.listing(slug, country) do
      ids = Enum.map(result.movies, & &1.tmdb_id)

      local =
        if ids == [],
          do: [],
          else:
            Cinegraph.Repo.replica().all(
              from m in Movie, where: m.tmdb_id in ^ids, preload: [:score_cache]
            )

      by_id = Map.new(local, &{&1.tmdb_id, &1})
      cards = Enum.map(result.movies, &build_card(&1, Map.get(by_id, &1.tmdb_id)))
      {:ok, Map.merge(result, %{cards: cards, local_movies: local})}
    end
  end

  defp build_card(coverage, movie) do
    score =
      case movie do
        %{score_cache: %{overall_score: s}} when is_number(s) -> Float.round(s * 1.0, 1)
        _ -> nil
      end

    %{
      id: coverage.tmdb_id,
      title: if(movie, do: movie.title, else: coverage.title),
      year: year(coverage.release_date),
      href:
        if(movie,
          do: "/movies/#{movie.slug || movie.id}",
          else: "/movies/tmdb/#{coverage.tmdb_id}"
        ),
      poster_url: if(movie, do: Movie.poster_url(movie, "w342"), else: coverage.poster_url),
      score: score,
      lens_key: score && :overall,
      score_tooltip: "Cinegraph score",
      wombie_url: WombieLinks.coverage_url(coverage.screening_url, "now_playing")
    }
  end

  defp year(date) when is_binary(date) do
    case Date.from_iso8601(date) do
      {:ok, date} -> date.year
      _ -> nil
    end
  end

  defp year(_), do: nil
end
