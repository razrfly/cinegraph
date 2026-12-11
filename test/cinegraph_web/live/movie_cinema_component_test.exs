defmodule CinegraphWeb.MovieCinemaComponentTest do
  use CinegraphWeb.ConnCase, async: true
  import Phoenix.LiveViewTest

  defmodule Harness do
    use CinegraphWeb, :live_view

    def mount(_, _, socket) do
      cities =
        for {id, name, slug, code, country} <- [
              {"1", "Warsaw", "warsaw", "PL", "Poland"},
              {"2", "Prague", "prague", "CZ", "Czech Republic"}
            ],
            do: %{
              id: id,
              name: name,
              slug: slug,
              country_code: code,
              country_name: country,
              url: "https://wombie.com/in/#{slug}/movies/test-1"
            }

      {:ok, assign(socket, coverage: {:ok, %{cities: cities}})}
    end

    def render(assigns) do
      ~H"""
      <.live_component
        module={CinegraphWeb.MovieLive.CinemaComponent}
        id="test-cinema"
        coverage={@coverage}
      />
      """
    end
  end

  test "movie selections reach international links and clear stale destinations", %{conn: conn} do
    {:ok, view, _} = live_isolated(conn, Harness)
    assert has_element?(view, "#movie-screening-city[disabled]")
    refute has_element?(view, "#at-the-cinema a")
    view |> element("#movie-screening") |> render_change(%{"country" => "PL"})
    view |> element("#movie-screening") |> render_change(%{"country" => "PL", "city" => "warsaw"})
    assert has_element?(view, "a[href^='https://wombie.com/in/warsaw/']")
    view |> element("#movie-screening") |> render_change(%{"country" => "CZ", "city" => "warsaw"})
    refute has_element?(view, "#at-the-cinema a")
    assert has_element?(view, "#movie-screening-city option[value='prague']")
    refute has_element?(view, "#movie-screening-city option[value='warsaw']")
    view |> element("#movie-screening") |> render_change(%{"country" => "CZ", "city" => "prague"})

    assert has_element?(
             view,
             "a[href^='https://wombie.com/in/prague/']",
             "See screenings in Prague"
           )
  end
end
