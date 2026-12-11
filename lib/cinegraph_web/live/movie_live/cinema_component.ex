defmodule CinegraphWeb.MovieLive.CinemaComponent do
  @moduledoc "Movie-specific location state, independent of the global city directory."
  use CinegraphWeb, :live_component

  @impl true
  def update(assigns, socket) do
    cities =
      case assigns.coverage do
        {:ok, %{cities: cities}} -> cities
        _ -> []
      end

    selection =
      Cinegraph.Wombie.selection(cities, socket.assigns[:country], socket.assigns[:city])

    {:ok,
     socket
     |> assign(assigns)
     |> assign(
       cities: cities,
       country: selection.country,
       city: if(selection.city, do: selection.city.slug, else: "")
     )}
  end

  @impl true
  def handle_event("change_location", params, socket) do
    country = Map.get(params, "country", "")
    slug = if country == socket.assigns.country, do: Map.get(params, "city", ""), else: ""
    selection = Cinegraph.Wombie.selection(socket.assigns.cities, country, slug)

    {:noreply,
     assign(socket,
       country: selection.country,
       city: if(selection.city, do: selection.city.slug, else: "")
     )}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div>
      <CinegraphWeb.CinemaComponents.at_the_cinema
        coverage={@coverage}
        country={@country}
        city={@city}
        target={@myself}
      />
    </div>
    """
  end
end
