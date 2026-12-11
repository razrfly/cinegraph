defmodule CinegraphWeb.NowPlayingLiveTest do
  use CinegraphWeb.ConnCase, async: false
  import Phoenix.LiveViewTest

  defmodule Client do
    def query(query, _variables) do
      if String.contains?(query, "citiesWithMovies") do
        {:ok,
         %{
           "citiesWithMovies" => [
             %{
               "id" => "12",
               "name" => "Warsaw",
               "slug" => "warsaw",
               "countryCode" => "PL",
               "countryName" => "Poland"
             },
             %{
               "id" => "50",
               "name" => "Prague",
               "slug" => "prague",
               "countryCode" => "CZ",
               "countryName" => "Czech Republic"
             }
           ]
         }}
      else
        Agent.get(__MODULE__, & &1)
      end
    end
  end

  setup do
    old = Application.get_env(:cinegraph, :wombie_client)
    Application.put_env(:cinegraph, :wombie_client, Client)

    start_supervised!(%{
      id: Client,
      start: {Agent, :start_link, [fn -> {:ok, %{"nowShowingMovies" => []}} end, [name: Client]]}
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

  test "asks for a city and changes it through URL state", %{conn: conn} do
    {:ok, view, _} = live(conn, "/now-playing")
    assert render_async(view) =~ "Choose a country and city to see films"
    view |> element("#screening") |> render_change(%{"country" => "PL"})
    assert_patch(view, "/now-playing?country=PL&city=")
    render_async(view)
    view |> element("#screening") |> render_change(%{"country" => "PL", "city" => "warsaw"})
    assert_patch(view, "/now-playing?country=PL&city=warsaw")
    assert render_async(view) =~ "No screening listings found in Warsaw"
    assert has_element?(view, "h2", "Warsaw")
  end

  test "outage is not presented as no screenings", %{conn: conn} do
    Agent.update(Client, fn _ -> {:error, :unavailable} end)
    {:ok, view, _} = live(conn, "/now-playing?city=warsaw")
    html = render_async(view)
    assert html =~ "temporarily unavailable"
    refute html =~ "No screening listings found"
  end

  test "covered repertory film has separate movie and canonical screening links", %{conn: conn} do
    Agent.update(Client, fn _ ->
      {:ok,
       %{
         "nowShowingMovies" => [
           %{
             "movie" => %{
               "tmdbId" => 208,
               "title" => "Gremlins",
               "releaseDate" => "1984-06-08",
               "posterUrl" => nil,
               "hasLocalScreenings" => true,
               "localCoverage" => [
                 %{
                   "id" => "12",
                   "name" => "Warsaw",
                   "slug" => "warsaw",
                   "countryCode" => "PL",
                   "countryName" => "Poland"
                 }
               ],
               "wombieUrl" => "https://wombie.com/movies/gremlins-208",
               "wombieCityUrls" => [
                 %{
                   "citySlug" => "warsaw",
                   "cityName" => "Warsaw",
                   "url" => "https://wombie.com/in/warsaw/movies/gremlins-208"
                 }
               ]
             }
           }
         ]
       }}
    end)

    {:ok, view, _} = live(conn, "/now-playing?city=warsaw")
    html = render_async(view)
    assert html =~ "Gremlins"
    assert has_element?(view, "a[href='/movies/tmdb/208']")

    assert has_element?(
             view,
             "a[href^='https://wombie.com/in/warsaw/movies/gremlins-208?']",
             "See screenings"
           )

    refute html =~ "Showtimes on Wombie"
  end

  test "changing country clears the previous city and filters choices", %{conn: conn} do
    {:ok, view, _} = live(conn, "/now-playing?city=warsaw")
    render_async(view)
    assert has_element?(view, "#screening-country option[selected][value='PL']")
    view |> element("#screening") |> render_change(%{"country" => "CZ", "city" => "warsaw"})
    assert_patch(view, "/now-playing?country=CZ&city=")
    render_async(view)
    assert has_element?(view, "#screening-city option[value='prague']")
    refute has_element?(view, "#screening-city option[value='warsaw']")
    refute has_element?(view, "h2", "Warsaw")
    view |> element("#screening") |> render_change(%{"country" => "CZ", "city" => "prague"})
    assert_patch(view, "/now-playing?country=CZ&city=prague")
    assert render_async(view) =~ "In Prague, Czech Republic"
  end
end
