defmodule Cinegraph.Wombie.Client do
  @moduledoc false

  def query(query, variables) do
    body = Jason.encode!(%{query: query, variables: variables})

    request =
      Finch.build(
        :post,
        "https://wombie.com/api/graphql",
        [{"content-type", "application/json"}],
        body
      )

    with {:ok, %Finch.Response{status: 200, body: body}} <-
           Finch.request(request, Cinegraph.Finch, receive_timeout: 4_000),
         {:ok, response} <- Jason.decode(body) do
      decode(response)
    else
      _ -> {:error, :unavailable}
    end
  end

  @doc false
  def decode(%{"errors" => errors}) when errors != [], do: {:error, :unavailable}
  def decode(%{"data" => data}) when is_map(data), do: {:ok, data}
  def decode(_), do: {:error, :unavailable}
end
