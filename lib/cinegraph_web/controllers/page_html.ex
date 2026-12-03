defmodule CinegraphWeb.PageHTML do
  @moduledoc """
  This module contains pages rendered by PageController.

  See the `page_html` directory for all templates available.
  """
  use CinegraphWeb, :html

  embed_templates "page_html/*"

  @doc "A section heading on /brand: eyebrow, serif-italic title and an optional line beneath."
  attr :kicker, :string, required: true
  attr :title, :string, required: true
  slot :inner_block

  def brand_heading(assigns) do
    ~H"""
    <div class="max-w-2xl">
      <div class="text-[11px] font-semibold uppercase tracking-[.1em] text-mist-500 dark:text-mist-400">
        {@kicker}
      </div>
      <h2 class="mt-2 font-display text-[32px] italic leading-[1.1] tracking-[-.01em] text-mist-950 sm:text-[40px] dark:text-white">
        {@title}
      </h2>
      <p
        :if={@inner_block != []}
        class="mt-3 text-[15px] leading-[1.6] text-mist-700 dark:text-mist-300"
      >
        {render_slot(@inner_block)}
      </p>
    </div>
    """
  end
end
