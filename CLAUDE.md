# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

ChunkingTest is an Elixir library (v0.1.0) intended for testing Kreuzberg's chunking and retrieval capabilities using PostgreSQL. The project is in early-stage development.

## Build & Development Commands

```bash
# Compile the project
mix compile

# Run all tests
mix test

# Run a single test file
mix test test/chunking_test_test.exs

# Run tests with coverage
mix test --cover

# Format code
mix format

# Check formatting without changing files
mix format --check-formatted

# Fetch dependencies
mix deps.get

# Start interactive shell with project loaded
iex -S mix
```

## Architecture

- **Elixir ~> 1.19** with OTP Application pattern
- **ChunkingTest.Application** (`lib/chunking_test/application.ex`): OTP Application entry point using one-for-one supervisor strategy
- **ChunkingTest** (`lib/chunking_test.ex`): Main public API module
- **Testing**: ExUnit with doctests enabled
