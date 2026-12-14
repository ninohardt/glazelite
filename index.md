# glazelite

Fast JSON reading and writing for R, built on the
[Glaze](https://github.com/stephenberry/glaze) C++ library.

glazelite offers the familiar
[`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md)
/
[`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md)
interface of [jsonlite](https://CRAN.R-project.org/package=jsonlite) for
the common cases, combining direct-to-R C++23 serialization and parsing
with the number, UTF-8 and formatting primitives of Glaze, a header-only
C++23 library by Stephen Berry.

- **Familiar.** The function names and arguments of jsonlite, and the
  same JSON structure for vectors, arrays and data frames (see [A
  substitute for jsonlite](#a-substitute-for-jsonlite)).
- **Fast.** In the [benchmarks below](#performance), glazelite was 15 to
  45 times faster than jsonlite for numeric vectors and data frames, and
  1.3 to 2.9 times faster than yyjsonr in all seven tasks.
- **Streams to disk.**
  [`write_json()`](https://ninohardt.github.io/glazelite/reference/write_json.md)
  and
  [`stream_out()`](https://ninohardt.github.io/glazelite/reference/stream_out.md)
  write incrementally, so a document can be larger than a single R
  string, which is limited to 2 GB.
- **Exact numbers.** Doubles are written with full round-trip precision.
- **Strict input.** Truncated documents and trailing content are errors,
  not partial results.

## Installation

glazelite is on CRAN: <https://CRAN.R-project.org/package=glazelite>.

``` r

# released version from CRAN
install.packages("glazelite")

# development version from GitHub
# install.packages("remotes")
remotes::install_github("ninohardt/glazelite")
```

Building from source needs R 4.3.0 or later and a C++23 compiler;
upstream Glaze currently tests with GCC 13+ and Clang 19+.

Where the C++ compiler or standard library is too old for Glaze, the
package installs but cannot read or write JSON, and
[`glazelite_available()`](https://ninohardt.github.io/glazelite/reference/glazelite_available.md)
returns `FALSE`. This can affect CRAN binaries for Intel Macs and for
the previous R release on Apple silicon. With a recent Xcode and SDK,
try a source installation and check the result in a fresh R session with
[`glazelite::glazelite_available()`](https://ninohardt.github.io/glazelite/reference/glazelite_available.md).
On an unavailable build, streaming calls stop before opening a
connection or consuming an iterator.

## Usage

### Convert R objects to JSON and back

``` r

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

Dates and date-times are written as strings, and
[`unbox()`](https://ninohardt.github.io/glazelite/reference/unbox.md)
marks single values that should not become arrays:

``` r

toJSON(data.frame(day = as.Date("2026-01-31"), n = 3L))
#> [{"day":"2026-01-31","n":3}]

toJSON(list(id = unbox(7L), tags = "a"))
#> {"id":7,"tags":["a"]}

toJSON(pi, digits = 3)
#> [3.142]
```

Arrays of records come back as data frames, arrays of scalars as
vectors, and arrays of arrays as matrices:

``` r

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

``` r

path <- tempfile(fileext = ".json")
write_json(df, path)
read_json(path, simplifyVector = TRUE)
#>   id  name score
#> 1  1   Ada   9.5
#> 2  2 Grace    NA
```

[`write_json()`](https://ninohardt.github.io/glazelite/reference/write_json.md)
writes to a temporary file next to `path` and moves it into place when
it is complete, so a failed write never leaves a damaged file.

### Stream newline-delimited JSON

[`stream_out()`](https://ninohardt.github.io/glazelite/reference/stream_out.md)
writes one record per line from a data frame, a list of records, or a
function that returns one batch at a time and finally `NULL`:

``` r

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

Pass a `handler` to
[`stream_in()`](https://ninohardt.github.io/glazelite/reference/stream_in.md)
to process the file page by page without holding all of it in memory:

``` r

total <- 0
stream_in(ndjson, handler = function(page) total <<- total + sum(page$value),
          pagesize = 2)
total
#> [1] 6
```

## Performance

Median milliseconds per call over five runs after one warm-up on Windows
10 x64 with R 4.5.2, GCC 14.2, glazelite 0.2.0, yyjsonr 0.1.22 and
jsonlite 2.0.0. Timings vary by machine and workload. Each writer used
`auto_unbox = TRUE`, with `digits = NA` for jsonlite. All readers
received the same JSON text. Packages may simplify nested records
differently.

| Task | glazelite | yyjsonr | jsonlite | Gain over yyjsonr | Gain over jsonlite |
|:---|---:|---:|---:|---:|---:|
| Write 1e6 doubles | **49.6** | 84.2 | 962.4 | 1.7x | 19x |
| Write 1000 x 1000 double matrix | **54.8** | 83.1 | 1084.1 | 1.5x | 20x |
| Write data frame, 2e5 rows x 6 | **49.5** | 103.9 | 719.9 | 2.1x | 15x |
| Write nested list, 2e4 records | **18.2** | 23.8 | 6929.9 | 1.3x | 381x |
| Read 1e6 doubles | **34.5** | 48.2 | 1091.7 | 1.4x | 32x |
| Read data frame, 2e5 rows x 6 | **36.8** | 106.0 | 1649.0 | 2.9x | 45x |
| Read nested list, 2e4 records | **7.9** | 16.5 | 366.1 | 2.1x | 46x |

The fastest time in each row is in bold. The gain columns give how many
times faster glazelite was, that is the other package’s time divided by
glazelite’s.

glazelite was the fastest package in all seven tasks: 1.3 to 2.9 times
faster than [yyjsonr](https://CRAN.R-project.org/package=yyjsonr) and 15
to 381 times faster than jsonlite. The nested records have a number, a
string, an object and an array of strings each; glazelite and jsonlite
return them as a data frame with a data frame column and a list column.

To repeat the comparison, install all three packages and run the
following from the repository root. The script generates the inputs with
a fixed seed and also profiles a wide data frame on supported R builds.

``` sh
Rscript tools/benchmark.R 5 glazelite,yyjsonr,jsonlite
```

## A substitute for jsonlite

glazelite uses jsonlite’s function names and argument names, so common
code keeps working when
[`library(jsonlite)`](https://jeroen.r-universe.dev/jsonlite) is
replaced with
[`library(glazelite)`](https://ninohardt.github.io/glazelite/). That
covers
[`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md),
[`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md),
[`write_json()`](https://ninohardt.github.io/glazelite/reference/write_json.md),
[`read_json()`](https://ninohardt.github.io/glazelite/reference/read_json.md),
[`stream_in()`](https://ninohardt.github.io/glazelite/reference/stream_in.md),
[`stream_out()`](https://ninohardt.github.io/glazelite/reference/stream_out.md),
[`unbox()`](https://ninohardt.github.io/glazelite/reference/unbox.md),
[`prettify()`](https://ninohardt.github.io/glazelite/reference/prettify.md),
[`minify()`](https://ninohardt.github.io/glazelite/reference/prettify.md)
and
[`validate()`](https://ninohardt.github.io/glazelite/reference/prettify.md).

The compatibility tests compare vectors, arrays, lists, dates,
date-times, data frame layouts, row names and numeric rounding with
jsonlite. When a data frame has a column named `_row` and its row names
are written, the row names take the place of that column, as in
jsonlite; glazelite also warns.

Two defaults differ on purpose:

- Numbers keep full precision: every double is written as the shortest
  text that reads back to the same value. jsonlite rounds to four
  decimal digits by default, so `toJSON(pi)` is `[3.1416]` there and
  `[3.141592653589793]` here. Use `digits = 4` for jsonlite’s output.
- Missing and non-finite numbers are written as `null`. jsonlite writes
  the strings `"NA"`, `"NaN"` and `"Inf"`; `na = "string"` does the same
  here.

yyjsonr, another fast JSON package for R, makes a different trade-off:
it has its own interface (`write_json_str()`, `read_json_str()`, options
objects), and what it writes differs from jsonlite in places. With
default options (jsonlite with `digits = NA`, yyjsonr 0.1.22):

| R object | jsonlite and glazelite | yyjsonr |
|----|----|----|
| `c(1.5, 2)` | `[1.5,2]` | `[1.5,2.0]` |
| `array(1:4)` | `[1,2,3,4]` | error |
| `array(1:12, c(2, 3, 2))` | `[[[1,7],[3,9],[5,11]],[[2,8],[4,10],[6,12]]]` | `[[[1,3,5],[2,4,6]],[[7,9,11],[8,10,12]]]` |
| `array(1:16, c(2, 2, 2, 2))` | four nested levels | error: more than three dimensions |
| `array(integer(), c(2, 0, 3))` | `[[],[]]` | `[[[],[]],[[],[]],[[],[]]]` |
| data frame with a 2 x 2 matrix column `m` | `[{"id":1,"m":[1,3]},{"id":2,"m":[2,4]}]` | `[{"id":1,"m":1},{"id":2,"m":2}]` |
| `data.frame(id = 1:2, v = c(NA, 2.5))` | `[{"id":1},{"id":2,"v":2.5}]` | `[{"id":1,"v":null},{"id":2,"v":2.5}]` |

glazelite does not cover all of jsonlite. What is missing or different:

- Complex and raw vectors, and objects of classes other than factors,
  dates and date-times, raise an error instead of being converted.
- With the default `digits = NA`, exponents are written as `1E20` rather
  than `1e+20`. Both are valid JSON for the same number.
- Duplicated names in a list are written as they are; jsonlite makes
  them unique.
- When reading, arrays of mixed types stay lists instead of being
  coerced to character, and so do arrays of records in which a field
  holds scalars of different types, where jsonlite returns a data frame.
  The `flatten` argument is not available.
- Number spelling affects the R type. For example, `1e2` becomes `100L`,
  while `1.0` and `100e-2` become doubles.
- [`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md)
  reads a JSON string or a file path, but not a URL.
- `serializeJSON()`, `rbind_pages()` and the base64 helpers are not
  provided.

Two arguments have no counterpart in jsonlite.

[`stream_in()`](https://ninohardt.github.io/glazelite/reference/stream_in.md)
reads a file path as UTF-8, which is what JSON requires, and does not
convert it. For a file in another encoding, name it, as in
`stream_in(path, encoding = "latin1")`; R then converts the text while
reading, which is several times slower.

In a data frame, a field that holds objects becomes a data frame column
with one column for every key, as in jsonlite. Where the keys are data,
such as `{"id": 1, "score": {"ann": 3}}` in one record and
`{"id": 2, "score": {"bob": 5}}` in the next, that column gets one
mostly empty column per key, and a result of 8000 such records needs
about 250 MB. With `nestedDataFrame = FALSE`,
[`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md),
[`read_json()`](https://ninohardt.github.io/glazelite/reference/read_json.md)
and
[`stream_in()`](https://ninohardt.github.io/glazelite/reference/stream_in.md)
return such a field as a list column of named lists, whose size grows
with the input.

## Large files

[`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md)
returns one R string and therefore cannot exceed R’s string limit.
[`write_json()`](https://ninohardt.github.io/glazelite/reference/write_json.md)
and
[`stream_out()`](https://ninohardt.github.io/glazelite/reference/stream_out.md)
do not have that limit: values are split and flushed to the file through
an output buffer of about 64 KiB, including pretty-printed output. The R
object being written must still fit in memory; with
[`stream_out()`](https://ninohardt.github.io/glazelite/reference/stream_out.md)
a generated batch need not be kept once it is written.

On a Linux development machine, a batch generator wrote an NDJSON file
of 2,181,230,740 bytes in 7.86 seconds with a peak process memory of
about 64 MiB.

[`read_json()`](https://ninohardt.github.io/glazelite/reference/read_json.md)
holds the file in native memory while it builds the R result. For
bounded memory with NDJSON, use
[`stream_in()`](https://ninohardt.github.io/glazelite/reference/stream_in.md)
with a handler and a positive whole number for `pagesize`. Embedded NUL
bytes are errors. The final line may end without a newline.

On Windows, glazelite 0.2.0 cannot read a file of 2 GiB or more and
stops with “cannot read JSON file”. The development version reads such
files; writing them works in both. In the development version
[`stream_in()`](https://ninohardt.github.io/glazelite/reference/stream_in.md)
with a file path and a handler is also about 15 times faster than in
0.2.0, close to reading the file whole.

Files above 2 GiB are too large for the package checks. They are tested
by hand before a release:

``` sh
Rscript tools/large-files.R
```

## Other formats

glazelite reads and writes JSON only. Preliminary work has started on
supporting other formats that Glaze can read and write, beginning with
TOML and YAML. Nothing is implemented yet. The aim is that standard R
objects can be written and read back unchanged, as far as each format
allows, with the same rules as for JSON. The discussion is in [issue
1](https://github.com/ninohardt/glazelite/issues/1).

## Credits

glazelite builds its direct-to-R JSON reader and writer on the number
formatting, number parsing, UTF-8 validation, escape and JSON formatting
routines of [Glaze](https://github.com/stephenberry/glaze), a
header-only C++ library by Stephen Berry, licensed under the MIT
license. Glaze in turn contains code from
[fast_float](https://github.com/fastfloat/fast_float) (Daniel Lemire,
João Paulo Magalhaes and contributors),
[zmij](https://github.com/vitaut/zmij) (Victor Zverovich) and a
constexpr xxh64 implementation (Daniel Kirchner). Copyright holders and
licenses are listed in `inst/COPYRIGHTS`.

The bundled Glaze headers are pinned to commit
`c5ed7ddc249a2c3d15ede60f985adf447aa11ed3` under `inst/include/glaze`.
Only the headers needed for JSON are included, and pragmas that suppress
compiler diagnostics are removed to comply with CRAN policy;
`tools/vendor-glaze.R` reproduces both steps from a Glaze checkout.

## License

MIT. See `LICENSE` and, for the bundled code, `inst/COPYRIGHTS`.
