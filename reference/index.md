# Package index

## Convert in memory

Between R objects and JSON text.

- [`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md)
  : Convert an R object to JSON text
- [`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md)
  : Parse JSON text with Glaze
- [`unbox()`](https://ninohardt.github.io/glazelite/reference/unbox.md)
  : Mark a value as a JSON scalar

## Read and write files

Whole JSON documents on disk, written incrementally.

- [`write_json()`](https://ninohardt.github.io/glazelite/reference/write_json.md)
  : Write JSON directly to a file
- [`read_json()`](https://ninohardt.github.io/glazelite/reference/read_json.md)
  : Parse a JSON file with Glaze

## Stream newline-delimited JSON

One record per line, in batches.

- [`stream_out()`](https://ninohardt.github.io/glazelite/reference/stream_out.md)
  : Stream batches as newline-delimited JSON
- [`stream_in()`](https://ninohardt.github.io/glazelite/reference/stream_in.md)
  : Read newline-delimited JSON in pages

## Read and write TOML

TOML text and files, with the rules of fromJSON() and toJSON().

- [`fromTOML()`](https://ninohardt.github.io/glazelite/reference/fromTOML.md)
  [`readTOML()`](https://ninohardt.github.io/glazelite/reference/fromTOML.md)
  : Read TOML
- [`toTOML()`](https://ninohardt.github.io/glazelite/reference/toTOML.md)
  [`writeTOML()`](https://ninohardt.github.io/glazelite/reference/toTOML.md)
  : Write TOML

## Read and write YAML

YAML text and files, with the rules of fromJSON() and toJSON().

- [`fromYAML()`](https://ninohardt.github.io/glazelite/reference/fromYAML.md)
  [`readYAML()`](https://ninohardt.github.io/glazelite/reference/fromYAML.md)
  : Read YAML
- [`toYAML()`](https://ninohardt.github.io/glazelite/reference/toYAML.md)
  [`writeYAML()`](https://ninohardt.github.io/glazelite/reference/toYAML.md)
  : Write YAML

## Reformat and check JSON text

- [`prettify()`](https://ninohardt.github.io/glazelite/reference/prettify.md)
  [`minify()`](https://ninohardt.github.io/glazelite/reference/prettify.md)
  [`validate()`](https://ninohardt.github.io/glazelite/reference/prettify.md)
  : Reformat or check JSON text

## Package

- [`glazelite`](https://ninohardt.github.io/glazelite/reference/glazelite-package.md)
  [`glazelite-package`](https://ninohardt.github.io/glazelite/reference/glazelite-package.md)
  : glazelite: Fast JSON, Plus TOML and YAML, with the Glaze C++ Library
- [`glazelite_available()`](https://ninohardt.github.io/glazelite/reference/glazelite_available.md)
  : Is glazelite usable on this system?
