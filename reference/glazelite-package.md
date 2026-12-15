# glazelite: Fast JSON, Plus TOML and YAML, with the Glaze C++ Library

glazelite brings the header-only C++ library
[Glaze](https://github.com/stephenberry/glaze) by Stephen Berry to R.
Its focus is JSON, for which it offers a subset of the 'jsonlite'
interface. TOML and YAML are the first of the other formats that Glaze
supports:

## Details

- [`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md)
  and
  [`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md)
  convert between R objects and JSON text.

- [`write_json()`](https://ninohardt.github.io/glazelite/reference/write_json.md)
  and
  [`read_json()`](https://ninohardt.github.io/glazelite/reference/read_json.md)
  work directly on files. Writing is incremental, so a document may be
  larger than a single R string.

- [`stream_out()`](https://ninohardt.github.io/glazelite/reference/stream_out.md)
  and
  [`stream_in()`](https://ninohardt.github.io/glazelite/reference/stream_in.md)
  write and read newline-delimited JSON (NDJSON) in batches.

- [`prettify()`](https://ninohardt.github.io/glazelite/reference/prettify.md),
  [`minify()`](https://ninohardt.github.io/glazelite/reference/prettify.md)
  and
  [`validate()`](https://ninohardt.github.io/glazelite/reference/prettify.md)
  reformat and check JSON text, and
  [`unbox()`](https://ninohardt.github.io/glazelite/reference/unbox.md)
  marks single values that are written as scalars.

- [`fromTOML()`](https://ninohardt.github.io/glazelite/reference/fromTOML.md),
  [`toTOML()`](https://ninohardt.github.io/glazelite/reference/toTOML.md),
  [`fromYAML()`](https://ninohardt.github.io/glazelite/reference/fromYAML.md)
  and
  [`toYAML()`](https://ninohardt.github.io/glazelite/reference/toYAML.md)
  read and write TOML and YAML text with the same rules, and
  [`readTOML()`](https://ninohardt.github.io/glazelite/reference/fromTOML.md),
  [`writeTOML()`](https://ninohardt.github.io/glazelite/reference/toTOML.md),
  [`readYAML()`](https://ninohardt.github.io/glazelite/reference/fromYAML.md)
  and
  [`writeYAML()`](https://ninohardt.github.io/glazelite/reference/toYAML.md)
  work on files.

## Credits

glazelite builds its direct-to-R JSON reader and writer on the number
formatting, number parsing, UTF-8 validation, escape and JSON formatting
routines of Glaze, which is bundled with the package under the MIT
license. Glaze in turn includes code from the 'fast_float', 'zmij' and
'xxh64' projects. See the file `COPYRIGHTS` in the installed package for
details.

## Systems where glazelite cannot run

Glaze needs a C++23 compiler and a C++ standard library with the C++20
concepts. Where the package is built without them, it installs but
cannot read or write JSON, TOML or YAML; see
[`glazelite_available()`](https://ninohardt.github.io/glazelite/reference/glazelite_available.md).

## See also

Useful links:

- <https://ninohardt.github.io/glazelite/>

- <https://github.com/ninohardt/glazelite>

- Report bugs at <https://github.com/ninohardt/glazelite/issues>

## Author

**Maintainer**: Nino Hardt <me@ninohardt.com>
([ORCID](https://orcid.org/0000-0001-5215-6216)) \[copyright holder\]

Other contributors:

- Stephen Berry (Author of the bundled 'Glaze' library) \[contributor,
  copyright holder\]

- Daniel Lemire (Author of 'fast_float', bundled with 'Glaze')
  \[contributor, copyright holder\]

- João Paulo Magalhaes (Author of 'fast_float', bundled with 'Glaze')
  \[contributor, copyright holder\]

- The fast_float authors ('fast_float', bundled with 'Glaze')
  \[copyright holder\]

- Victor Zverovich (Author of 'zmij', ported in the bundled 'Glaze'
  headers) \[contributor, copyright holder\]

- Daniel Kirchner (Author of the 'xxh64' implementation bundled with
  'Glaze') \[contributor, copyright holder\]
