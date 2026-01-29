import Config

config :chunking_test, ChunkingTest.Repo,
  database: "chunking_dev",
  username: "admin",
  password: "admin",
  hostname: "localhost",
  port: 6432,
  show_sensitive_data_on_connection_error: true,
  pool_size: 10
