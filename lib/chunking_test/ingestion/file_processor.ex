defmodule ChunkingTest.Ingestion.FileProcessor do
  @moduledoc """
  Handles file reading, type detection, and hash computation.
  """

  @type file_info :: %{
          filename: String.t(),
          file_path: String.t(),
          file_type: String.t(),
          file_size: non_neg_integer(),
          content_hash: String.t()
        }

  @supported_extensions ~w(.pdf .doc .docx .xls .xlsx .ppt .pptx .odt .ods .odp
                           .txt .md .markdown .rst .html .htm .xml .json .yaml .yml
                           .ex .exs .erl .hrl .py .rb .js .ts .jsx .tsx .go .rs .c .h
                           .cpp .hpp .java .kt .swift .scala .clj .hs .ml .fs .r .sql)

  @doc """
  Processes a file and returns its metadata.
  """
  @spec process(String.t()) :: {:ok, file_info()} | {:error, term()}
  def process(file_path) do
    with {:ok, stat} <- File.stat(file_path),
         {:ok, content} <- File.read(file_path) do
      {:ok,
       %{
         filename: Path.basename(file_path),
         file_path: Path.expand(file_path),
         file_type: detect_type(file_path),
         file_size: stat.size,
         content_hash: compute_hash(content)
       }}
    end
  end

  @doc """
  Detects file type from extension.
  """
  @spec detect_type(String.t()) :: String.t()
  def detect_type(file_path) do
    ext = file_path |> Path.extname() |> String.downcase()

    cond do
      ext in ~w(.pdf) -> "pdf"
      ext in ~w(.doc .docx) -> "word"
      ext in ~w(.xls .xlsx) -> "excel"
      ext in ~w(.ppt .pptx) -> "powerpoint"
      ext in ~w(.odt .ods .odp) -> "opendocument"
      ext in ~w(.txt) -> "text"
      ext in ~w(.md .markdown) -> "markdown"
      ext in ~w(.rst) -> "restructuredtext"
      ext in ~w(.html .htm) -> "html"
      ext in ~w(.xml) -> "xml"
      ext in ~w(.json) -> "json"
      ext in ~w(.yaml .yml) -> "yaml"
      ext in ~w(.ex .exs) -> "elixir"
      ext in ~w(.erl .hrl) -> "erlang"
      ext in ~w(.py) -> "python"
      ext in ~w(.rb) -> "ruby"
      ext in ~w(.js .jsx) -> "javascript"
      ext in ~w(.ts .tsx) -> "typescript"
      ext in ~w(.go) -> "go"
      ext in ~w(.rs) -> "rust"
      ext in ~w(.c .h) -> "c"
      ext in ~w(.cpp .hpp) -> "cpp"
      ext in ~w(.java) -> "java"
      ext in ~w(.kt) -> "kotlin"
      ext in ~w(.swift) -> "swift"
      ext in ~w(.scala) -> "scala"
      ext in ~w(.clj) -> "clojure"
      ext in ~w(.hs) -> "haskell"
      ext in ~w(.ml) -> "ocaml"
      ext in ~w(.fs) -> "fsharp"
      ext in ~w(.r) -> "r"
      ext in ~w(.sql) -> "sql"
      true -> "unknown"
    end
  end

  @doc """
  Checks if a file extension is supported.
  """
  @spec supported?(String.t()) :: boolean()
  def supported?(file_path) do
    ext = file_path |> Path.extname() |> String.downcase()
    ext in @supported_extensions
  end

  @doc """
  Computes SHA256 hash of content.
  """
  @spec compute_hash(binary()) :: String.t()
  def compute_hash(content) do
    :crypto.hash(:sha256, content)
    |> Base.encode16(case: :lower)
  end

  @doc """
  Lists all supported files in a directory recursively.
  """
  @spec list_files(String.t()) :: {:ok, [String.t()]} | {:error, term()}
  def list_files(dir_path) do
    case File.ls(dir_path) do
      {:ok, files} ->
        files =
          files
          |> Enum.map(&Path.join(dir_path, &1))
          |> Enum.flat_map(fn path ->
            cond do
              File.dir?(path) ->
                case list_files(path) do
                  {:ok, nested} -> nested
                  {:error, _} -> []
                end

              supported?(path) ->
                [path]

              true ->
                []
            end
          end)

        {:ok, files}

      error ->
        error
    end
  end
end
