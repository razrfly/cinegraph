defmodule CinegraphWeb.BrandPalette do
  @moduledoc """
  The colours the /brand page shows, read from the Tailwind configs when this module compiles, so the page can
  never drift from what the site actually uses. Change a colour in the config, not here.

    * `mist` comes from `assets/tailwind.oatmeal.config.js` (the v2 pages' neutrals).
    * `lamp` comes from `assets/tailwind.config.js` (the dot of the i in the logo).
  """

  @oatmeal Path.expand("../../assets/tailwind.oatmeal.config.js", __DIR__)
  @main Path.expand("../../assets/tailwind.config.js", __DIR__)
  @external_resource @oatmeal
  @external_resource @main

  [_, mist_block] = Regex.run(~r/mist:\s*\{(.*?)\}/s, File.read!(@oatmeal))

  @mist Regex.scan(~r/(\d+):\s*"([^"]+)"/, mist_block)
        |> Enum.map(fn [_, step, value] -> {String.to_integer(step), value} end)

  [_, lamp, lamp_light] =
    Regex.run(~r/lamp:\s*\{\s*DEFAULT:\s*"([^"]+)",\s*light:\s*"([^"]+)"/, File.read!(@main))

  @lamp lamp
  @lamp_light lamp_light

  # What each step does on the site, counted from the class names in lib/cinegraph_web (2026-12-03).
  @roles %{
    50 => "Cards, light buttons",
    100 => "The page",
    300 => "Text on dark",
    400 => "Muted text on dark",
    500 => "Labels",
    700 => "Secondary text",
    800 => "Raised, on dark",
    900 => "Cards on dark",
    950 => "Ink, buttons, the dark page"
  }

  @doc "The mist neutrals, lightest first: `%{step, value, role, dark?}`."
  def mist do
    Enum.map(@mist, fn {step, value} ->
      %{step: step, value: value, role: @roles[step], dark?: step >= 600}
    end)
  end

  @doc "The lamp: the one colour in the logo, on light and on dark."
  def lamp, do: %{light_bg: @lamp, dark_bg: @lamp_light}
end
