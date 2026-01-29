import Config

config :chunking_test, ChunkingTest.Repo,
  database: "chunking_dev_test",
  username: "admin",
  password: "admin",
  hostname: "localhost",
  port: 6432,
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: 10
