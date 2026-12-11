defmodule CinegraphWeb.CinemaComponentsTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
  alias CinegraphWeb.CinemaComponents

  test "only shows the cinema section for confirmed city coverage" do
    for state <- [:loading, {:error, :unavailable}, {:ok, nil}, {:ok, %{cities: []}}] do
      refute render_component(&CinemaComponents.at_the_cinema/1, coverage: state) =~
               "At the cinema"
    end
  end

  test "selectors expose all covered countries and every city in the selected country" do
    cities =
      for id <- 1..5,
          do: %{
            id: "#{id}",
            name: "City #{id}",
            slug: "city-#{id}",
            country_code: "CZ",
            country_name: "Czech Republic",
            url: "https://wombie.com/in/city-#{id}/movies/test-1"
          }

    cities =
      cities ++
        [
          %{
            id: "6",
            name: "Warsaw",
            slug: "warsaw",
            country_code: "PL",
            country_name: "Poland",
            url: "https://wombie.com/in/warsaw/movies/test-1"
          }
        ]

    html =
      render_component(&CinemaComponents.at_the_cinema/1,
        coverage: {:ok, %{cities: cities}},
        country: "CZ",
        city: "city-5"
      )

    assert html =~ "At the cinema"
    assert html =~ "Screening listings on Wombie"
    assert html =~ "Czech Republic"
    assert html =~ "Poland"
    assert html =~ "City 5"
    assert html =~ "/in/city-5/movies/test-1?"
    refute html =~ "/in/warsaw/movies/test-1?"
  end
end
