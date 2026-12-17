# Changelog

## glazelite (development version)

This release closes the gaps that the reverse dependencies of jsonlite
run into: the arguments and functions they use, and the cases where
glazelite gave a different result. jsonlite 2.0.0 is the reference. Two
defaults stay different and documented: `digits = NA` (all digits)
instead of 4, and with `na` left out, missing and non-finite numbers are
`null` instead of strings.

### Changes that can break existing code

- [`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md)
  has jsonlite’s arguments in jsonlite’s order:
  `x, dataframe, matrix, Date, POSIXt, factor, complex, raw, null, na, auto_unbox, digits, pretty, force, ...`.
  Calls that give arguments after `x` by position now mean other
  arguments (the second is `matrix`). `always_decimal`, `UTC`,
  `rownames` and jsonlite’s other options are taken by name from `...`,
  and names jsonlite does not know are ignored, as in jsonlite; 0.3.0
  stopped with “unused argument”.
- `fromJSON(txt, simplifyVector, simplifyDataFrame, simplifyMatrix, flatten, ...)`:
  the fifth argument is now `flatten`; `nestedDataFrame` and
  `bigint_as_char` are taken by name. When anything is simplified, an
  unknown argument is an error, as in jsonlite.
- [`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md)
  tries its text as JSON before it tries it as a file name, so
  `fromJSON("1")` is `1L` even where a file `1` exists. A string
  starting with `http://` or `https://` that is not JSON is downloaded,
  as in jsonlite.
- `na = "null"` (given explicitly) writes `null` fields in the records
  of a data frame, as jsonlite does; 0.3.0 left them out. Without `na`,
  missing fields are still left out.
- Repeated names in a list give unique keys (`a`, `a.1`) and unnamed
  elements of a partly named list are keyed by their position, as in
  jsonlite. 0.3.0 wrote the names as they were.
- Character row names that are all digits are not written unless
  `rownames = TRUE`, as in jsonlite.
- A field `_row` in records becomes the row names of the data frame, so
  a data frame with row names comes back unchanged from
  [`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md)
  and
  [`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md).
  [`fromTOML()`](https://ninohardt.github.io/glazelite/reference/fromTOML.md)
  and
  [`fromYAML()`](https://ninohardt.github.io/glazelite/reference/fromYAML.md)
  keep it as a column.
- `simplifyDataFrame = TRUE` gives data frames also when
  `simplifyVector = FALSE`, as in jsonlite (also in
  [`read_json()`](https://ninohardt.github.io/glazelite/reference/read_json.md),
  [`parse_json()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md),
  [`fromTOML()`](https://ninohardt.github.io/glazelite/reference/fromTOML.md)
  and
  [`fromYAML()`](https://ninohardt.github.io/glazelite/reference/fromYAML.md)).
- `digits = I(n)` and `use_signif = TRUE` give up to 17 significant
  digits in JSON, as in jsonlite; 0.3.0 stopped at 15. TOML and YAML
  keep 15.
- [`stream_out()`](https://ninohardt.github.io/glazelite/reference/stream_out.md)
  writes to the console when `con` is left out, as in jsonlite.

### New

- [`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md)
  reads a character vector (joined with line breaks, as DT and
  [`system2()`](https://rdrr.io/r/base/system2.html) output need), a
  connection, a URL, and gzip, bzip2 or xz files; a UTF-8 byte-order
  mark at the start of a file or string gives jsonlite’s warning instead
  of an error. New `flatten` and `bigint_as_char` arguments.
  [`read_json()`](https://ninohardt.github.io/glazelite/reference/read_json.md)
  reads URLs too.
- Numbers beyond the range of a double read as `Inf`, `-Inf` or 0, as in
  jsonlite; 0.3.0 rejected the document.
  [`validate()`](https://ninohardt.github.io/glazelite/reference/prettify.md),
  [`minify()`](https://ninohardt.github.io/glazelite/reference/prettify.md)
  and
  [`prettify()`](https://ninohardt.github.io/glazelite/reference/prettify.md)
  accept them too.
- New
  [`parse_json()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md),
  [`flatten()`](https://ninohardt.github.io/glazelite/reference/flatten.md)
  and
  [`rbind_pages()`](https://ninohardt.github.io/glazelite/reference/rbind_pages.md),
  as in jsonlite.
- [`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md)
  writes complex numbers (`complex = "string"` or `"list"`), raw vectors
  (`raw = "base64"`, `"hex"`, `"mongo"`, `"int"` or `"js"`), functions
  (`fun`), pairlists, `hms` (`hms`), `blob`, data.table’s `ITime`, vctrs
  vectors and, with `force = TRUE`, S4 objects, environments and other
  classes, as jsonlite does. With `force = TRUE`, an integer vector of
  another class is written as its numbers; jsonlite writes
  [`{}`](https://rdrr.io/r/base/Paren.html) and loses the data, as for
  [`summary()`](https://rdrr.io/r/base/summary.html) of a character
  vector from R 4.6 (jsonlite issue 479). New options
  `matrix = "columnmajor"`, `keep_vec_names`, `json_verbatim`,
  `time_format`, `use_signif` and `no_dots`.
  [`stream_out()`](https://ninohardt.github.io/glazelite/reference/stream_out.md)
  gains `prefix`.
- [`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md)
  writes list matrices and arrays, and data frame columns of more than
  two dimensions, as jsonlite does; 0.3.0 stopped with “unsupported
  array type”. Dates, factors written as labels and date-times written
  as text are written flat even when they have dimensions, as in
  jsonlite.
- New
  [`serializeJSON()`](https://ninohardt.github.io/glazelite/reference/serializeJSON.md)
  and
  [`unserializeJSON()`](https://ninohardt.github.io/glazelite/reference/serializeJSON.md),
  [`base64_enc()`](https://ninohardt.github.io/glazelite/reference/base64_enc.md),
  [`base64_dec()`](https://ninohardt.github.io/glazelite/reference/base64_enc.md),
  [`base64url_enc()`](https://ninohardt.github.io/glazelite/reference/base64_enc.md),
  [`base64url_dec()`](https://ninohardt.github.io/glazelite/reference/base64_enc.md),
  [`as_gzjson_raw()`](https://ninohardt.github.io/glazelite/reference/as_gzjson_raw.md),
  [`as_gzjson_b64()`](https://ninohardt.github.io/glazelite/reference/as_gzjson_raw.md),
  [`parse_gzjson_raw()`](https://ninohardt.github.io/glazelite/reference/as_gzjson_raw.md)
  and
  [`parse_gzjson_b64()`](https://ninohardt.github.io/glazelite/reference/as_gzjson_raw.md),
  as in jsonlite.
  [`serializeJSON()`](https://ninohardt.github.io/glazelite/reference/serializeJSON.md)
  writes the same text as jsonlite, and each package reads the other’s.
  [`serializeJSON()`](https://ninohardt.github.io/glazelite/reference/serializeJSON.md)
  and the base64 functions also work where
  [`glazelite_available()`](https://ninohardt.github.io/glazelite/reference/glazelite_available.md)
  is `FALSE`.

### Other changes

- [`stream_out()`](https://ninohardt.github.io/glazelite/reference/stream_out.md)
  to a connection writes each page from its own rows, as jsonlite does.
  0.3.0 formatted the date-times of the whole data frame for every page,
  so 50,000 rows with a date-time column took 43 seconds.

- Numbers rounded with `digits` have the same text on every platform. An
  exact tie goes to the even digit, as in
  [`round()`](https://rdrr.io/r/base/Round.html) and
  [`signif()`](https://rdrr.io/r/base/Round.html): `2.5` with
  `digits = I(1)` is `2`. On Windows on arm64, 0.3.0 gave `3`, because
  the printf of that system rounds ties away from zero; jsonlite still
  does so there. Windows builds no longer use printf for these numbers.

- The package compiles with Apple clang 16 (Xcode 16.0 to 16.2). That
  compiler crashed on one line of the bundled Glaze headers, so
  installing from source failed there, for 0.2.0 and 0.3.0 as well.
  CRAN’s binary packages were not affected.

- Warnings and messages from R code that the writers call (a
  `time_format`, [`format()`](https://rdrr.io/r/base/format.html) and
  [`as.character()`](https://rdrr.io/r/base/character.html) methods)
  reach the caller’s handlers, so
  [`suppressWarnings()`](https://rdrr.io/r/base/warning.html) and
  `options(warn = 2)` work for them, and their errors keep their
  message.

- Names that are equal but in different encodings give unique keys
  (`"café"`, `"café.1"`), as in jsonlite.

- `always_decimal` does not apply to dates and date-times written as
  numbers, as in jsonlite.

- [`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md),
  [`write_json()`](https://ninohardt.github.io/glazelite/reference/write_json.md),
  [`stream_out()`](https://ninohardt.github.io/glazelite/reference/stream_out.md),
  [`toTOML()`](https://ninohardt.github.io/glazelite/reference/toTOML.md)
  and
  [`toYAML()`](https://ninohardt.github.io/glazelite/reference/toYAML.md)
  write time series as jsonlite does: a `ts` as its values and an `mts`
  as its matrix. Objects whose class names `matrix` or `array`
  explicitly are written like any matrix or array. 0.3.0 stopped with
  “unsupported R class”.

- The same functions write `bit64::integer64` vectors as exact integers,
  also beyond 2^53, as jsonlite does. A missing value follows `na`, as
  for other numbers; `digits` and `always_decimal` do not apply. Reading
  such numbers still gives doubles.

## glazelite 0.3.0

CRAN release: 2026-12-16

### Fixed

- On Windows,
  [`read_json()`](https://ninohardt.github.io/glazelite/reference/read_json.md),
  [`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md)
  with a file path and
  [`stream_in()`](https://ninohardt.github.io/glazelite/reference/stream_in.md)
  with a file path can read files of 2 GiB and more. 0.2.0 stopped there
  with the error “cannot read JSON file”, because it asked for the whole
  file in one read, which Windows refuses above 2^31 - 1 bytes. Files
  are now read in pieces of 64 MiB. Writing was not affected.
- Numbers are written with a decimal point whatever the locale. With a
  `digits` argument, some numbers got the decimal separator of the
  session’s locale for numbers (`LC_NUMERIC`): those of 2^31 or more,
  those of 0.00001 or less, and all of them with `digits = I(n)` or
  `digits` of 10 or more. Under a locale with a decimal comma that gave
  `1,23e-07`, which is two numbers in JSON. R starts with the “C” locale
  for numbers, so only sessions in which
  [`Sys.setlocale()`](https://rdrr.io/r/base/locales.html) or a loaded
  library had changed it were affected. Without `digits`, numbers were
  always written correctly.
- [`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md)
  leaves a cell of a data frame out of its record when it is a factor
  level that is `NA` (made with
  [`addNA()`](https://rdrr.io/r/base/factor.html)), as it does for any
  other missing value and as jsonlite does. 0.2.0 wrote it as `null`.
  With `factor = "integer"` the level’s number is written, as before.
- [`stream_in()`](https://ninohardt.github.io/glazelite/reference/stream_in.md)
  with a `handler` names a record by its number in the input also when
  it reads a connection or a compressed file. 0.2.0 counted the records
  of each page from 1.

### TOML and YAML

- New:
  [`fromTOML()`](https://ninohardt.github.io/glazelite/reference/fromTOML.md)
  reads TOML text and
  [`readTOML()`](https://ninohardt.github.io/glazelite/reference/fromTOML.md)
  reads a TOML file. A document gives the R object that
  [`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md)
  gives for the same data, with the same arguments. Dates become `Date`,
  dates with a time become `POSIXct` in UTC, and `inf` and `nan` become
  `Inf` and `NaN`. The reader follows TOML 1.1. It is tested against the
  public `toml-test` suite, which `tools/toml-test.R` runs by hand: all
  invalid documents are rejected, and all valid ones are read as
  expected except those with the character U+0000, which R strings
  cannot hold.
- New:
  [`toTOML()`](https://ninohardt.github.io/glazelite/reference/toTOML.md)
  writes an R object as TOML text and
  [`writeTOML()`](https://ninohardt.github.io/glazelite/reference/toTOML.md)
  writes it to a file. A named list is a table, a data frame an array of
  tables, and the other rules are those of
  [`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md).
  `Date` and `POSIXct` are written as TOML dates and times, `Inf` and
  `NaN` as `inf` and `nan`. With `layout = "ordered"`, the default, the
  members of a list keep their order: a table is written as a section
  (`[name]`) where no plain value follows it, and with dotted keys where
  one does, and a list of vectors, matrices, data frames and dates is
  read back by
  [`fromTOML()`](https://ninohardt.github.io/glazelite/reference/fromTOML.md)
  as it was. With `layout = "sections"` every table is a section and the
  plain values of each table are written before its sections. `NA` and
  `NULL` are left out of the row of a data frame and are an error
  anywhere else, because TOML has no missing value. Unlike in
  [`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md),
  `auto_unbox` is `TRUE` by default.
- New:
  [`fromYAML()`](https://ninohardt.github.io/glazelite/reference/fromYAML.md)
  reads YAML text and
  [`readYAML()`](https://ninohardt.github.io/glazelite/reference/fromYAML.md)
  reads a YAML file. A document gives the R object that
  [`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md)
  gives for the same data, with the same arguments, so a sequence of
  mappings is a data frame. Plain values follow YAML 1.2: `yes`, `no`,
  `on` and `off` are strings, and dates stay strings. Anchors and
  aliases are resolved. Text with several documents is an error. A key
  that a mapping gives more than once keeps its last value, as in
  [`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md),
  and gives a warning. The reader is the one of ‘Glaze’, with changes
  that upstream does not have: a value such as `30 days` or `1,000` is
  read as a string instead of being an error (an upstream pull request
  that is not merged yet); the content below an anchor that stands alone
  on its line is read as the value of that anchor; only the numbers of
  the YAML 1.2 core schema are numbers, so `1_000` and `0b11` are
  strings; a block scalar that ends the text without a line break gets
  none; and a flow sequence may hold single pairs, as in `[a: 1, b: 2]`.
  It is tested against the public `yaml-test-suite`, which
  `tools/yaml-test.R` runs by hand: all 94 invalid documents are
  rejected, 254 of the 256 valid documents that have a JSON form are
  read as expected (the other two end in a block scalar without a final
  line break, where the suite expects one and glazelite, like the ‘yaml’
  package, adds none), and every document that is read is written by
  [`toYAML()`](https://ninohardt.github.io/glazelite/reference/toYAML.md)
  and read back the same.
- New:
  [`toYAML()`](https://ninohardt.github.io/glazelite/reference/toYAML.md)
  writes an R object as YAML text and
  [`writeYAML()`](https://ninohardt.github.io/glazelite/reference/toYAML.md)
  writes it to a file, with the rules of
  [`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md):
  a named list is a mapping, a data frame a sequence of mappings, a
  matrix a sequence of sequences. A mapping is written as a block, a
  vector on one line (`[1, 2, 3]`) and any other sequence as a block. A
  string is in quotes wherever a YAML reader could take it for something
  else, also a reader of YAML 1.1 such as the ‘yaml’ package or
  ‘PyYAML’: `"yes"`, `"no"`, `"null"`, `"1e3"`, `"2026-12-14"`. `Inf`
  and `NaN` are written as `.inf` and `.nan`, `NA` and `NULL` as `null`,
  and a `Date` or a `POSIXct` as a date or a time without quotes.
  [`fromYAML()`](https://ninohardt.github.io/glazelite/reference/fromYAML.md)
  reads vectors, matrices, data frames and lists of them back as they
  were; dates and times come back as strings, because YAML 1.2 has no
  type for them. Unlike in
  [`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md),
  `auto_unbox` is `TRUE` by default.

### Faster

- [`stream_in()`](https://ninohardt.github.io/glazelite/reference/stream_in.md)
  with a file path and a `handler` is about 15 times faster. The pages
  are now read from the file and split into lines in C++. 0.2.0 read
  them through an R connection that converted the text from UTF-8, which
  took nearly all of the time. A file of 286 MB with 2.1 million records
  takes 1.1 seconds instead of 17.5.

### Changed

- Reading a path page by page now behaves like reading it whole. An
  error names the record by its number in the file and not within the
  page; invalid UTF-8 gives “invalid JSON in record …” instead of an
  error from the connection; and on Windows a Ctrl-Z byte no longer ends
  the input without an error. In an R session that is not UTF-8, 0.2.0
  stopped with “invalid input found on input connection” at the first
  character that the session’s encoding lacks; such files are now read.
- [`stream_in()`](https://ninohardt.github.io/glazelite/reference/stream_in.md)
  has a new argument, `encoding`, for a file path that is not UTF-8,
  such as `encoding = "latin1"`. R converts such a file while reading
  it. For a connection, the encoding is given when the connection is
  created.
- [`stream_in()`](https://ninohardt.github.io/glazelite/reference/stream_in.md)
  reports a `handler` that is not a function as such.

### Tests

- `tools/large-files.R` writes and reads files above 2 GiB and checks
  that every value comes back unchanged. It is run by hand before a
  release and is not part of the package checks, which cannot hold files
  of that size.

## glazelite 0.2.0

CRAN release: 2026-12-14

### Faster

- Reading is 2 to 5 times faster than in 0.1.2.
  [`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md),
  [`read_json()`](https://ninohardt.github.io/glazelite/reference/read_json.md)
  and
  [`stream_in()`](https://ninohardt.github.io/glazelite/reference/stream_in.md)
  now parse in a single pass straight into R vectors, data frames and
  lists, without building an intermediate document.
  [`stream_in()`](https://ninohardt.github.io/glazelite/reference/stream_in.md)
  on a file path without a `handler` reads the file directly in C++
  instead of going through
  [`readLines()`](https://rdrr.io/r/base/readLines.html).
- Writing is 1.5 to 4 times faster. Numbers, strings, factors and data
  frame rows are written through specialised paths into one buffer.

### Systems with an old C++ compiler or standard library

- The package now installs where the C++ standard library lacks the
  C++20 concepts that Glaze needs, instead of failing to compile. This
  is the case for CRAN’s binary packages for Intel Macs, which are built
  with the macOS 11 SDK. Such a build has no JSON reader or writer: the
  functions stop with an error that says so, and a message is shown when
  the package is attached.
- The same holds where the compiler rejects the option with which R
  selects C++23, as on CRAN’s machine for R-oldrel on Apple silicon. A
  `configure` script detects this and builds the package as C++17.
- New
  [`glazelite_available()`](https://ninohardt.github.io/glazelite/reference/glazelite_available.md)
  reports whether the package can read and write JSON on the current
  system.

### Fixed

- Streaming functions check backend availability before opening
  connections, reading input or calling iterators. Both reject
  fractional page sizes.

- NDJSON connections, compressed inputs and handlers reject embedded
  NULs. A final record without a line ending is still accepted.

- When a data frame has a column named `_row` and its row names are
  written, the row names now take the place of that column, as in
  jsonlite, and a warning is given. 0.1.2 wrote the key `_row` twice.
  Rename the column or set `rownames = FALSE` to keep it.

- Data frame parsing limits speculative allocation to the initial
  columns and shares a 32 MiB reservation budget across them. A short
  first record no longer causes excessive preallocation for fields
  discovered later.

- Control characters below U+0020 in strings, names and factor levels
  are written as `\u00XX` escapes. 0.1.2 wrote some of them unescaped,
  dropped others, or failed with an “embedded nul” error.

- Strings with `"bytes"` encoding are rejected cleanly via C++
  exceptions in both the reader and writer, so a failed
  [`write_json()`](https://ninohardt.github.io/glazelite/reference/write_json.md)
  or
  [`stream_out()`](https://ninohardt.github.io/glazelite/reference/stream_out.md)
  always closes and removes its temporary file.

- [`read_json()`](https://ninohardt.github.io/glazelite/reference/read_json.md)
  rejects truncated files that 0.1.2 accepted, such as a file containing
  only `[`.

### Changed

- Records whose fields hold arrays or objects are now read as a data
  frame, as in jsonlite:
  [`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md),
  [`read_json()`](https://ninohardt.github.io/glazelite/reference/read_json.md)
  and
  [`stream_in()`](https://ninohardt.github.io/glazelite/reference/stream_in.md)
  return a list column for a field that holds arrays and a data frame
  column for a field that holds objects. 0.1.2 returned a list of
  records for such input, and `simplifyDataFrame = FALSE` still does. A
  data frame with list or data frame columns that
  [`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md)
  wrote is read back as it was. Records in which a field holds scalars
  of different types stay a list, as before.
- [`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md),
  [`read_json()`](https://ninohardt.github.io/glazelite/reference/read_json.md)
  and
  [`stream_in()`](https://ninohardt.github.io/glazelite/reference/stream_in.md)
  have a new argument, `nestedDataFrame`. With the default `TRUE`, a
  field that holds objects becomes a data frame column with one column
  per key. With `FALSE` it becomes a list column of named lists. That is
  the better form for objects whose keys are data, such as a map from
  identifiers to values, where the data frame column has one mostly
  empty column per identifier and can be far larger than the JSON text.
- Documents nested up to 1000 levels deep are read; the limit was 256.
  [`prettify()`](https://ninohardt.github.io/glazelite/reference/prettify.md)
  still supports 256 levels and reports an error beyond that.
- [`read_json()`](https://ninohardt.github.io/glazelite/reference/read_json.md)
  reads the whole file into memory before parsing. A single value, such
  as a long string, is no longer limited to 1 MiB.
- When one record of an array of records repeats a key, the result can
  differ from 0.1.2: the column may get a different type, or the records
  are returned as a list instead of a data frame. In a single object the
  last value still wins.
- The package title and description no longer put JSON in single quotes,
  as requested by CRAN.

### Tests

- `tests/regression.R` compares the reader and the writer with results
  recorded from 0.1.2, and `tests/robustness.R` checks properties that
  must hold for any input, including damaged documents.

## glazelite 0.1.2

CRAN release: 2026-12-12

First release on CRAN.

### Closer to jsonlite

- [`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md)
  writes `Date` objects and date-times (`POSIXct`, `POSIXlt`), with the
  `Date`, `POSIXt` and `UTC` arguments of jsonlite.
- New
  [`unbox()`](https://ninohardt.github.io/glazelite/reference/unbox.md)
  marks single values that should be written as scalars.
- `digits` rounds numbers as jsonlite does: a number gives decimal
  digits and `I(n)` significant digits. The default, `NA`, still keeps
  full precision.
- `NULL` is written as [`{}`](https://rdrr.io/r/base/Paren.html) by
  default (`null = "null"` writes `null`), list elements without a name
  are keyed by their position, and character row names of data frames
  are written as `_row` (see `rownames`).
- `pretty` also accepts the number of spaces to indent by.
- [`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md),
  [`read_json()`](https://ninohardt.github.io/glazelite/reference/read_json.md)
  and
  [`stream_in()`](https://ninohardt.github.io/glazelite/reference/stream_in.md)
  gain `simplifyMatrix`: regular arrays of arrays become matrices and
  higher-dimensional arrays, so `fromJSON(toJSON(x))` returns a matrix
  or array `x` unchanged.
- [`read_json()`](https://ninohardt.github.io/glazelite/reference/read_json.md)
  returns nested lists unless `simplifyVector = TRUE`, as in jsonlite.
  `simplifyDataFrame` and `simplifyMatrix` default to `simplifyVector`.
- New
  [`prettify()`](https://ninohardt.github.io/glazelite/reference/prettify.md),
  [`minify()`](https://ninohardt.github.io/glazelite/reference/prettify.md)
  and
  [`validate()`](https://ninohardt.github.io/glazelite/reference/prettify.md).
- [`stream_out()`](https://ninohardt.github.io/glazelite/reference/stream_out.md)
  and
  [`stream_in()`](https://ninohardt.github.io/glazelite/reference/stream_in.md)
  take `con`, a file path or a connection, and accept `verbose`.
  [`stream_out()`](https://ninohardt.github.io/glazelite/reference/stream_out.md)
  can write to connections such as
  [`gzfile()`](https://rdrr.io/r/base/connections.html). The argument
  was called `path` before.
- [`write_json()`](https://ninohardt.github.io/glazelite/reference/write_json.md)
  and
  [`stream_out()`](https://ninohardt.github.io/glazelite/reference/stream_out.md)
  pass their options on to
  [`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md)
  through `...`.
- [`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md)
  returns an object of class `c("glazelite_json", "json")` that prints
  as plain JSON text.

### Reading

- [`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md),
  [`read_json()`](https://ninohardt.github.io/glazelite/reference/read_json.md)
  and
  [`stream_in()`](https://ninohardt.github.io/glazelite/reference/stream_in.md)
  simplify arrays to vectors, matrices and data frames in C++ while
  converting the parsed document, which makes reading several times
  faster than before.
- Simplification follows the JSON structure: an array of arrays of
  records is a list of data frames, integer arrays containing `null`
  stay integer, and `[{}, {}]` is a data frame with two rows and no
  columns.
- Truncated documents, input with content after the document, and empty
  input are rejected instead of returning a partial result.
- [`stream_in()`](https://ninohardt.github.io/glazelite/reference/stream_in.md)
  without a `handler` reads all lines and parses them together;
  `pagesize` applies to pages passed to a `handler`. A connection that
  is not yet open is opened once, instead of re-reading its first page
  indefinitely.

### Writing

- Data frames with matrix columns or data-frame columns are written one
  row at a time as nested arrays or records instead of using only their
  first column, and data frames whose columns differ in length are
  rejected.
- An empty named list is written as
  [`{}`](https://rdrr.io/r/base/Paren.html).
- File paths are tilde-expanded.
- Interrupting a long write no longer leaves the output file open;
  errors and interrupts are raised only after the native writer has
  released its resources.

### Package

- All exported functions document their return value and have runnable
  examples.
- Bundle only the Glaze headers needed for JSON, and credit the authors
  of the third-party code contained in Glaze (see `inst/COPYRIGHTS`).
- The package has a logo and a website at
  <https://ninohardt.github.io/glazelite/>.

## glazelite 0.1.1

- Write one-dimensional and higher-dimensional atomic arrays in their
  existing dimension order, preserving singleton and empty dimensions
  without copying.
- Preserve length-one values wrapped in
  [`I()`](https://rdrr.io/r/base/AsIs.html) when `auto_unbox = TRUE`.
- Add `factor = "integer"` and `always_decimal` to the JSON and NDJSON
  writers.
- Add buffered `pretty` output to
  [`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md)
  and
  [`write_json()`](https://ninohardt.github.io/glazelite/reference/write_json.md).
- Accept `digits = NA` for full round-trip precision and reject
  unsupported rounding requests explicitly.
- Add regression checks for Stan-compatible shapes, types, and file
  streaming.
