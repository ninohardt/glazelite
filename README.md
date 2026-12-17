# glazelite <img src="man/figures/logo.png" align="right" height="139" alt="glazelite logo" />

<!-- badges: start -->
[![CRAN status](https://www.r-pkg.org/badges/version/glazelite)](https://CRAN.R-project.org/package=glazelite)
[![CRAN downloads](https://cranlogs.r-pkg.org/badges/glazelite)](https://CRAN.R-project.org/package=glazelite)
[![R-CMD-check](https://github.com/ninohardt/glazelite/actions/workflows/R-CMD-check.yaml/badge.svg)](https://github.com/ninohardt/glazelite/actions/workflows/R-CMD-check.yaml)
<!-- badges: end -->

The [Glaze](https://github.com/stephenberry/glaze) C++ library for R: fast
JSON reading and writing first, with growing support for the other formats
that Glaze handles (TOML and YAML so far).

glazelite offers the familiar `toJSON()` / `fromJSON()` interface of
[jsonlite](https://CRAN.R-project.org/package=jsonlite) for the common cases,
combining direct-to-R C++23 serialization and parsing with the number, UTF-8
and formatting primitives of Glaze, a header-only C++23 library by Stephen
Berry.

* **Familiar.** The function names and arguments of jsonlite, and the same
  JSON structure for vectors, arrays and data frames
  (see [A substitute for jsonlite](#a-substitute-for-jsonlite)).
* **Fast.** In the [benchmarks below](#performance), glazelite was 15 to 45
  times faster than jsonlite for numeric vectors and data frames, and 1.3 to
  2.9 times faster than yyjsonr in all seven tasks.
* **Streams to disk.** `write_json()` and `stream_out()` write incrementally,
  so a document can be larger than a single R string, which is limited to 2 GB.
* **Exact numbers.** Doubles are written with full round-trip precision.
* **Strict input.** Truncated documents and trailing content are errors, not
  partial results.
* **TOML and YAML.** From version 0.3.0 on, both are read and written with
  the rules of `fromJSON()` and `toJSON()` (see [Other formats](#other-formats)).

## Installation

glazelite is on CRAN:
<https://CRAN.R-project.org/package=glazelite>.

```r
# released version from CRAN
install.packages("glazelite")

# development version from r-universe (binaries, no compiler needed)
install.packages("glazelite",
  repos = c("https://ninohardt.r-universe.dev", "https://cloud.r-project.org"))

# development version from GitHub (builds from source)
# install.packages("remotes")
remotes::install_github("ninohardt/glazelite")
```

Building from source needs R 4.3.0 or later and a C++23 compiler; upstream
Glaze currently tests with GCC 13+ and Clang 19+.

Where the C++ compiler or standard library is too old for Glaze, the package
installs but cannot read or write, and `glazelite_available()` returns
`FALSE`. This can affect CRAN binaries for Intel Macs and for the previous R
release on Apple silicon. With a recent Xcode and SDK,
try a source installation and check the result in a fresh R session with
`glazelite::glazelite_available()`. On an unavailable build, streaming calls
stop before opening a connection or consuming an iterator.

## Usage

### Convert R objects to JSON and back

```r
library(glazelite)

toJSON(list(id = 1L, tags = c("a", "b"), ok = TRUE), auto_unbox = TRUE)
#> {"id":1,"tags":["a","b"],"ok":true}

df <- data.frame(id = 1:2, name = c("Ada", "Grace"), score = c(9.5, NA))
toJSON(df)
#> [{"id":1,"name":"Ada","score":9.5},{"id":2,"name":"Grace"}]

toJSON(df, dataframe = "columns", pretty = TRUE)
#> {
#>   "id": [1, 2],
#>   "name": ["Ada", "Grace"],
#>   "score": [9.5, null]
#> }

toJSON(array(1:8, c(2, 2, 2)))
#> [[[1,5],[3,7]],[[2,6],[4,8]]]
```

Dates and date-times are written as strings, and `unbox()` marks single
values that should not become arrays:

```r
toJSON(data.frame(day = as.Date("2026-01-31"), n = 3L))
#> [{"day":"2026-01-31","n":3}]

toJSON(list(id = unbox(7L), tags = "a"))
#> {"id":7,"tags":["a"]}

toJSON(pi, digits = 3)
#> [3.142]
```

Arrays of records come back as data frames, arrays of scalars as vectors, and
arrays of arrays as matrices:

```r
fromJSON('[{"id":1,"name":"Ada","score":9.5},{"id":2,"name":"Grace"}]')
#>   id  name score
#> 1  1   Ada   9.5
#> 2  2 Grace    NA

fromJSON("[[1, 2, 3], [4, 5, 6]]")
#>      [,1] [,2] [,3]
#> [1,]    1    2    3
#> [2,]    4    5    6

str(fromJSON('{"id": 1, "tags": ["a", "b"], "nested": {"ok": true, "x": [1.5, null]}}'))
#> List of 3
#>  $ id    : int 1
#>  $ tags  : chr [1:2] "a" "b"
#>  $ nested:List of 2
#>   ..$ ok: logi TRUE
#>   ..$ x : num [1:2] 1.5 NA
```

### Read and write files

```r
path <- tempfile(fileext = ".json")
write_json(df, path)
read_json(path, simplifyVector = TRUE)
#>   id  name score
#> 1  1   Ada   9.5
#> 2  2 Grace    NA
```

`write_json()` writes to a temporary file next to `path` and moves it into
place when it is complete, so a failed write never leaves a damaged file.

### Stream newline-delimited JSON

`stream_out()` writes one record per line from a data frame, a list of
records, or a function that returns one batch at a time and finally `NULL`:

```r
ndjson <- tempfile(fileext = ".ndjson")
i <- 0L
stream_out(function() {
  i <<- i + 1L
  if (i > 3L) return(NULL)
  data.frame(batch = i, value = c(0.5, 1.5))
}, ndjson)

readLines(ndjson, n = 2)
#> [1] "{\"batch\":1,\"value\":0.5}" "{\"batch\":1,\"value\":1.5}"

stream_in(ndjson)
#>   batch value
#> 1     1   0.5
#> 2     1   1.5
#> 3     2   0.5
#> 4     2   1.5
#> 5     3   0.5
#> 6     3   1.5
```

Pass a `handler` to `stream_in()` to process the file page by page without
holding all of it in memory:

```r
total <- 0
stream_in(ndjson, handler = function(page) total <<- total + sum(page$value),
          pagesize = 2)
total
#> [1] 6
```

## Performance

Median milliseconds per call over five runs after one warm-up on Windows
10 x64 with R 4.5.2, GCC 14.2, glazelite 0.2.0, yyjsonr 0.1.22 and jsonlite
2.0.0. Timings vary by machine and workload. Each writer used
`auto_unbox = TRUE`, with `digits = NA` for jsonlite. All readers received
the same JSON text. Packages may simplify nested records differently.

| Task | glazelite | yyjsonr | jsonlite | Gain over yyjsonr | Gain over jsonlite |
|:--|--:|--:|--:|--:|--:|
| Write 1e6 doubles | **49.6** | 84.2 | 962.4 | 1.7x | 19x |
| Write 1000 x 1000 double matrix | **54.8** | 83.1 | 1084.1 | 1.5x | 20x |
| Write data frame, 2e5 rows x 6 | **49.5** | 103.9 | 719.9 | 2.1x | 15x |
| Write nested list, 2e4 records | **18.2** | 23.8 | 6929.9 | 1.3x | 381x |
| Read 1e6 doubles | **34.5** | 48.2 | 1091.7 | 1.4x | 32x |
| Read data frame, 2e5 rows x 6 | **36.8** | 106.0 | 1649.0 | 2.9x | 45x |
| Read nested list, 2e4 records | **7.9** | 16.5 | 366.1 | 2.1x | 46x |

The fastest time in each row is in bold. The gain columns give how many
times faster glazelite was, that is the other package's time divided by
glazelite's.

glazelite was the fastest package in all seven tasks: 1.3 to 2.9 times
faster than [yyjsonr](https://CRAN.R-project.org/package=yyjsonr) and 15 to
381 times faster than jsonlite. The nested records have a number, a string,
an object and an array of strings each; glazelite and jsonlite return them
as a data frame with a data frame column and a list column.

To repeat the comparison, install all three packages and run the following
from the repository root. The script generates the inputs
with a fixed seed and also profiles a wide data frame on supported R builds.

```sh
Rscript tools/benchmark.R 5 glazelite,yyjsonr,jsonlite
```

## A substitute for jsonlite

glazelite uses jsonlite's function names and argument names, so common code
keeps working when `library(jsonlite)` is replaced with `library(glazelite)`.
That covers `toJSON()`, `fromJSON()`, `parse_json()`, `write_json()`,
`read_json()`, `stream_in()`, `stream_out()`, `unbox()`, `prettify()`,
`minify()`, `validate()`, `flatten()`, `rbind_pages()`, `serializeJSON()`,
`unserializeJSON()`, and the base64 and gzjson functions.

The compatibility tests compare vectors, arrays, lists, dates, date-times,
data frame layouts, row names and numeric rounding with jsonlite. When a
data frame has a column named `_row` and its row names are written, the row
names take the place of that column, as in jsonlite; glazelite also warns.

Two defaults differ on purpose:

* Numbers keep full precision: every double is written as the shortest text
  that reads back to the same value. jsonlite rounds to four decimal digits by
  default, so `toJSON(pi)` is `[3.1416]` there and `[3.141592653589793]` here.
  Use `digits = 4` for jsonlite's output.
* Missing and non-finite numbers are written as `null`. jsonlite writes the
  strings `"NA"`, `"NaN"` and `"Inf"`; `na = "string"` does the same here.

yyjsonr, another fast JSON package for R, makes a different trade-off: it has
its own interface (`write_json_str()`, `read_json_str()`, options objects),
and what it writes differs from jsonlite in places. With default options
(jsonlite with `digits = NA`, yyjsonr 0.1.22):

| R object | jsonlite and glazelite | yyjsonr |
|----------|------------------------|---------|
| `c(1.5, 2)` | `[1.5,2]` | `[1.5,2.0]` |
| `array(1:4)` | `[1,2,3,4]` | error |
| `array(1:12, c(2, 3, 2))` | `[[[1,7],[3,9],[5,11]],[[2,8],[4,10],[6,12]]]` | `[[[1,3,5],[2,4,6]],[[7,9,11],[8,10,12]]]` |
| `array(1:16, c(2, 2, 2, 2))` | four nested levels | error: more than three dimensions |
| `array(integer(), c(2, 0, 3))` | `[[],[]]` | `[[[],[]],[[],[]],[[],[]]]` |
| data frame with a 2 x 2 matrix column `m` | `[{"id":1,"m":[1,3]},{"id":2,"m":[2,4]}]` | `[{"id":1,"m":1},{"id":2,"m":2}]` |
| `data.frame(id = 1:2, v = c(NA, 2.5))` | `[{"id":1},{"id":2,"v":2.5}]` | `[{"id":1,"v":null},{"id":2,"v":2.5}]` |

Other differences from jsonlite, when writing:

* With the default `digits = NA`, exponents are written as `1E20` rather than
  `1e+20`. Both are valid JSON for the same number.
* A list with a class of its own is written as a list; jsonlite needs
  `force = TRUE` for it.
* With `force = TRUE`, an integer vector of a class of its own is written as
  its numbers, like a double vector. jsonlite writes `{}` and loses the data
  ([jsonlite issue 479](https://github.com/jeroen/jsonlite/issues/479)).
* `auto_unbox = TRUE` also unboxes date-times written with
  `POSIXt = "mongo"`.
* `stream_out()` uses `auto_unbox = TRUE` unless told otherwise, so a list
  column element of length one is written as a single value.
* Complex numbers with `digits = NA` get 15 significant digits; jsonlite
  stops with an error.

When reading:

* Arrays of mixed types stay lists instead of being coerced to character.
  So do arrays of records with a `null` element, or in which a field holds
  values of different types, where jsonlite returns a data frame.
* Number spelling affects the R type. For example, `1e2` becomes `100L`,
  while `1.0` and `100e-2` become doubles.
* The strings `"NA"`, `"NaN"`, `"Inf"` and `"-Inf"` stay strings. jsonlite
  turns an array of only such strings into missing or infinite values, so a
  country code `"NA"` (Namibia) becomes `NA` there.
* A repeated key keeps its last value; jsonlite keeps both.
* `{"$date": ...}` objects are not turned into date-times.
* Comments are an error, as JSON has no comments; jsonlite skips them.
* `fromJSON()` also reads text connections, which jsonlite rejects.

Two arguments have no counterpart in jsonlite.

`stream_in()` reads a file path as UTF-8, which is what JSON requires, and
does not convert it. For a file in another encoding, name it, as in
`stream_in(path, encoding = "latin1")`; R then converts the text while
reading, which is several times slower.

In a data frame, a field that
holds objects becomes a data frame column with one column for every key, as
in jsonlite. Where the keys are data, such as
`{"id": 1, "score": {"ann": 3}}` in one record and
`{"id": 2, "score": {"bob": 5}}` in the next, that column gets one mostly
empty column per key, and a result of 8000 such records needs about 250 MB.
With `nestedDataFrame = FALSE`, `fromJSON()`, `read_json()` and
`stream_in()` return such a field as a list column of named lists, whose
size grows with the input.

## Large files

`toJSON()` returns one R string and therefore cannot exceed R's string limit.
`write_json()` and `stream_out()` do not have that limit: values are split
and flushed to the file through an output buffer of about 64 KiB, including
pretty-printed output. The R object being written must still fit in memory;
with `stream_out()` a generated batch need not be kept once it is written.

On a Linux development machine, a batch generator wrote an NDJSON file of
2,181,230,740 bytes in 7.86 seconds with a peak process memory of about
64 MiB.

`read_json()` holds the file in native memory while it builds the R result.
For bounded memory with NDJSON, use `stream_in()` with a handler and a
positive whole number for `pagesize`. Embedded NUL bytes are errors.
The final line may end without a newline.

On Windows, glazelite 0.2.0 cannot read a file of 2 GiB or more and stops
with "cannot read JSON file". Version 0.3.0 reads such files; writing them
works in both. From 0.3.0 on, `stream_in()` with a file path and a handler
is also about 15 times faster than in 0.2.0, close to reading the file
whole.

Files above 2 GiB are too large for the package checks. They are tested by
hand before a release:

```sh
Rscript tools/large-files.R
```

## Other formats

From version 0.3.0 on, glazelite also reads and writes TOML and YAML, two
of the other formats that Glaze supports; 0.2.0 reads and writes JSON only.
The aim is that standard R objects can be written and read back unchanged,
as far as each format allows, with the same rules as for JSON. The
discussion is in [issue 1](https://github.com/ninohardt/glazelite/issues/1).

### TOML

```r
fromTOML('
released = 2026-12-14

[[user]]
name = "Ann"
admin = true

[[user]]
name = "Bob"
admin = false
')
#> $released
#> [1] "2026-12-14"
#>
#> $user
#>   name admin
#> 1  Ann  TRUE
#> 2  Bob FALSE
```

`fromTOML()` takes text and `readTOML()` a file. The result is what
`fromJSON()` returns for the same data, with the same arguments. A TOML date
becomes a `Date`, a date with a time a `POSIXct` in UTC, and `inf` and `nan`
become `Inf` and `NaN`. The reader follows TOML 1.1. Of the 720 tests of the
public [toml-test](https://github.com/toml-lang/toml-test) suite it rejects
all 502 invalid documents and reads 214 of the 218 valid ones as expected;
the other 4 contain the character U+0000, which R strings cannot hold, and
are an error. Three more differences come from R's types: an integer outside
R's integer range is a double, a time of day alone is a string, and a date
with a time and no offset is read as UTC.

`toTOML()` gives text and `writeTOML()` writes a file:

```r
config <- list(
  title = "Example",
  released = as.Date("2026-12-14"),
  server = list(host = "localhost", ports = c(8001L, 8002L)),
  user = data.frame(name = c("Ann", "Bob"), admin = c(TRUE, FALSE))
)
toTOML(config)
#> title = "Example"
#> released = 2026-12-14
#>
#> [server]
#> host = "localhost"
#> ports = [8001, 8002]
#>
#> [[user]]
#> name = "Ann"
#> admin = true
#>
#> [[user]]
#> name = "Bob"
#> admin = false

identical(fromTOML(toTOML(config)), config)
#> [1] TRUE
```

An object means for TOML what it means for `toJSON()`: a named list is a
table, a data frame an array of tables, a matrix an array of arrays. TOML
has no place for a plain value after a section, and the argument `layout`
says what happens to a table that a plain value follows. With `"ordered"`,
the default, the members of a list keep their order and such a table is
written with dotted keys (`server.host = "localhost"`), so that the list
is read back as it was. With `"sections"` every table is a section and the
plain values of each table are written first. TOML has no
missing value either: a missing cell of a data frame is left out of its row
and read back as missing, and `NA` or `NULL` anywhere else is an error.
Each of the 214 valid documents of the toml-test suite that `fromTOML()`
reads is written and read back unchanged when it is read as a list
(`simplifyVector = FALSE`). With the default arguments 213 are: in one, a
list of single values is written like a vector and comes back as a vector.

### YAML

```r
fromYAML("
title: Example
answer: yes
expires: 30 days
users:
  - name: Ann
    admin: true
  - name: Bob
    admin: false
")
#> $title
#> [1] "Example"
#>
#> $answer
#> [1] "yes"
#>
#> $expires
#> [1] "30 days"
#>
#> $users
#>   name admin
#> 1  Ann  TRUE
#> 2  Bob FALSE
```

`fromYAML()` takes text and `readYAML()` a file. The result is what
`fromJSON()` returns for the same data, with the same arguments. Plain values
follow YAML 1.2, so `yes`, `no`, `on` and `off` are strings and not logical
values as in YAML 1.1, a key `y` stays `y`, and `1e3` is a number. Dates stay
strings, because YAML 1.2 has no type for them. Anchors and aliases are
resolved. Text that holds several documents is an error, and a key that a
mapping gives more than once keeps its last value, as in `fromJSON()`, with a
warning that names it.

The reader is Glaze's, with changes that Glaze does not have: a value that
starts like a number and goes on, such as `30 days` or `1,000`, is a string
and not a syntax error (a pull request that Glaze has not merged yet); the
content below an anchor that stands alone on its line is read as the value of
that anchor; only the numbers of the YAML 1.2 core schema are numbers, so
`1_000` and `0b11` are strings; a block scalar that ends the text without a
line break gets none; and a flow sequence may hold single pairs, as in
`[a: 1, b: 2]`. Of the 402 tests of the public
[yaml-test-suite](https://github.com/yaml/yaml-test-suite) it rejects all 94
invalid documents and reads 254 of the 256 valid documents that have a JSON
form as expected; the 18 valid streams of several documents are the error
described above. The other two end in a block scalar without a final line
break: the suite expects one at its end, and glazelite, like the yaml package,
adds none. Mappings and sequences can be nested 64 levels deep.

```r
config <- list(
  title = "Example",
  answer = "yes",
  server = list(host = "localhost", ports = c(8001L, 8002L)),
  users = data.frame(name = c("Ann", "Bob"), admin = c(TRUE, FALSE))
)
toYAML(config)
#> title: Example
#> answer: "yes"
#> server:
#>   host: localhost
#>   ports: [8001, 8002]
#> users:
#>   - name: Ann
#>     admin: true
#>   - name: Bob
#>     admin: false

identical(fromYAML(toYAML(config)), config)
#> [1] TRUE
```

`toYAML()` returns text and `writeYAML()` writes a file. An object means for
YAML what it means for `toJSON()`: a named list is a mapping, a data frame a
sequence of mappings, a matrix a sequence of sequences. The layout follows
from the kind of each value: a mapping is a block, a vector is one line, and
any other sequence is a block.

A string is put in quotes wherever some YAML reader could take it for
something else. That includes the words and forms that readers of YAML 1.1,
such as the yaml package and PyYAML, turn into logical values, numbers and
dates: `"yes"`, `"no"`, `"on"`, `"null"`, `"1e3"`, `"2026-12-14"`. A file
written by `writeYAML()` therefore reads the same there as in `fromYAML()`.
`Inf`, `-Inf` and `NaN` are written as `.inf`, `-.inf` and `.nan`, and `NA`
and `NULL` as `null`, also in the rows of a data frame. A `Date` and a
`POSIXct` are written as a date and a time in UTC without quotes, and come
back from `fromYAML()` as strings.

`fromYAML()` reads vectors, matrices, data frames and lists of them back as
they were. What is not kept is what `toJSON()` and `fromJSON()` do not keep
either, and the help page of `toYAML()` lists it. As in `toTOML()`,
`auto_unbox` is `TRUE` by default.

## Credits

glazelite builds its direct-to-R JSON reader and writer on the number
formatting, number parsing, UTF-8 validation, escape and JSON formatting
routines of [Glaze](https://github.com/stephenberry/glaze), a header-only C++
library by Stephen Berry, licensed under the MIT license. Glaze in turn
contains code from [fast_float](https://github.com/fastfloat/fast_float)
(Daniel Lemire, João Paulo Magalhaes and contributors),
[zmij](https://github.com/vitaut/zmij) (Victor Zverovich) and a constexpr
xxh64 implementation (Daniel Kirchner). Copyright holders and licenses are
listed in `inst/COPYRIGHTS`.

The bundled Glaze headers are pinned to commit
`c5ed7ddc249a2c3d15ede60f985adf447aa11ed3` under `inst/include/glaze`. Only
the headers needed for JSON, TOML and YAML are included, and pragmas that
suppress compiler diagnostics are removed to comply with CRAN policy. The
YAML reader carries changes that upstream does not have (one from an upstream
pull request that is not merged, four of glazelite's own); they are
described in `inst/COPYRIGHTS` and kept as patches in `tools/glaze-patches`.
`tools/vendor-glaze.R` reproduces all of this from a Glaze checkout.

## License

MIT. See `LICENSE` and, for the bundled code, `inst/COPYRIGHTS`.
