defmodule CinegraphWeb.CinemaComponents do
  @moduledoc "Subtle, coverage-backed country and city selection."
  use Phoenix.Component
  alias Cinegraph.Wombie
  alias CinegraphWeb.Helpers.WombieLinks

  attr :id, :string, required: true
  attr :cities, :list, required: true
  attr :country, :string, default: ""
  attr :city, :string, default: ""
  attr :event, :string, default: "change_location"
  attr :target, :any, default: nil

  def location_selector(assigns) do
    assigns =
      assign(assigns, :selection, Wombie.selection(assigns.cities, assigns.country, assigns.city))

    assigns = assign(assigns, :countries, Wombie.countries(assigns.cities))

    ~H"""
    <form
      id={@id}
      phx-change={@event}
      phx-target={@target}
      class="flex flex-col gap-4 sm:flex-row sm:gap-5"
    >
      <div class="min-w-0 w-full sm:w-52">
        <label
          for={@id <> "-country"}
          class="block mb-2 text-base sm:text-sm text-mist-600 dark:text-mist-400"
        >
          Country
        </label>
        <select
          id={@id <> "-country"}
          name="country"
          class="w-full rounded-md border-mist-950/15 bg-transparent text-base sm:text-sm dark:border-white/20 dark:bg-mist-950 dark:text-white"
        >
          <option value="" selected={@selection.country == ""}>Choose a country</option>
          <option
            :for={country <- @countries}
            value={country.code}
            selected={country.code == @selection.country}
          >
            {country.name}
          </option>
        </select>
      </div>
      <div class="min-w-0 w-full sm:w-52">
        <label
          for={@id <> "-city"}
          class="block mb-2 text-base sm:text-sm text-mist-600 dark:text-mist-400"
        >
          City
        </label>
        <select
          id={@id <> "-city"}
          name="city"
          disabled={@selection.country == ""}
          class="w-full rounded-md border-mist-950/15 bg-transparent text-base sm:text-sm disabled:opacity-50 dark:border-white/20 dark:bg-mist-950 dark:text-white"
        >
          <option value="" selected={is_nil(@selection.city)}>Choose a city</option>
          <option
            :for={city <- @selection.cities}
            value={city.slug}
            selected={@selection.city && city.id == @selection.city.id}
          >
            {city.name}
          </option>
        </select>
      </div>
    </form>
    """
  end

  attr :coverage, :any, required: true
  attr :country, :string, default: ""
  attr :city, :string, default: ""
  attr :target, :any, default: nil

  def at_the_cinema(assigns) do
    cities =
      case assigns.coverage do
        {:ok, %{cities: cities}} -> cities
        _ -> []
      end

    assigns =
      assigns
      |> assign(:cities, cities)
      |> assign(:selection, Wombie.selection(cities, assigns.country, assigns.city))

    ~H"""
    <section
      :if={@cities != []}
      id="at-the-cinema"
      aria-label="At the cinema"
      class="mx-auto w-full max-w-2xl px-6 md:max-w-3xl lg:max-w-7xl lg:px-10"
    >
      <div class="flex flex-col gap-6 border-b border-mist-950/10 py-8 lg:flex-row lg:items-center lg:gap-10 dark:border-white/10">
        <h2 class="shrink-0 font-display italic text-[30px] tracking-tight text-mist-950 dark:text-white">
          At the cinema
        </h2>
        <.location_selector
          id="movie-screening"
          cities={@cities}
          country={@country}
          city={@city}
          target={@target}
        />
        <div class="min-w-0 text-base sm:text-sm text-mist-950 dark:text-white">
          <a
            :if={@selection.city}
            href={WombieLinks.coverage_url(@selection.city.url, "movie_show")}
            class="inline-block py-2 underline decoration-mist-950/25 underline-offset-8 hover:decoration-current dark:decoration-white/30"
          >
            See screenings in {@selection.city.name} <span aria-hidden="true">↗</span>
          </a>
          <p class="text-base sm:text-[13px] text-mist-600 dark:text-mist-400">
            Screening listings on Wombie
          </p>
        </div>
      </div>
    </section>
    """
  end
end
