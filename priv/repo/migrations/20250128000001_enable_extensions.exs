defmodule ChunkingTest.Repo.Migrations.EnableExtensions do
  use Ecto.Migration

  def up do
    execute "CREATE EXTENSION IF NOT EXISTS vector"
    execute "CREATE EXTENSION IF NOT EXISTS vectorscale CASCADE"
    execute "CREATE EXTENSION IF NOT EXISTS pg_textsearch"
  end

  def down do
    execute "DROP EXTENSION IF EXISTS pg_textsearch"
    execute "DROP EXTENSION IF EXISTS vectorscale"
    execute "DROP EXTENSION IF EXISTS vector"
  end
end
