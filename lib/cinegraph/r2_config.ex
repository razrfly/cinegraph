defmodule Cinegraph.R2Config do
  @moduledoc "Shared S3-compatible configuration for Cinegraph R2 objects."
  def aws_config do
    cfg = Application.get_env(:cinegraph, :r2, [])

    cond do
      cfg[:account_id] in [nil, ""] ->
        {:error, :not_configured}

      cfg[:access_key_id] in [nil, ""] ->
        {:error, :not_configured}

      cfg[:secret_access_key] in [nil, ""] ->
        {:error, :not_configured}

      true ->
        {:ok,
         %{
           access_key_id: cfg[:access_key_id],
           secret_access_key: cfg[:secret_access_key],
           region: "auto",
           scheme: "https://",
           host: "#{cfg[:account_id]}.r2.cloudflarestorage.com",
           port: 443
         }}
    end
  end
end
