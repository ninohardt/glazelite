# Read newline-delimited JSON in pages

Each non-empty line is parsed as one JSON record. Supply a `handler` to
process the input page by page without collecting all of it in memory.
Records are simplified as the elements of one JSON array would be by
[`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md);
with a `handler`, each page is simplified on its own.

## Usage

``` r
stream_in(con, handler = NULL, pagesize = 500L, verbose = FALSE, ...)
```

## Arguments

- con:

  An input path or an R connection. A path may name a file compressed
  with gzip, bzip2 or xz, which is decompressed while reading. A
  connection that is not yet open is opened for reading and closed again
  on exit.

- handler:

  Optional function called for each page. When absent, pages are
  collected and returned.

- pagesize:

  Positive whole number of lines read per page when a `handler` is
  given, up to `.Machine$integer.max`.

- verbose:

  Accepted for compatibility with jsonlite and ignored.

- ...:

  Options for the records, by name, as in jsonlite: `simplifyVector`
  (default `TRUE`), `simplifyDataFrame` and `simplifyMatrix` (default
  `simplifyVector`) and `flatten` (default `FALSE`), which mean what
  they mean for
  [`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md);
  and two of glazelite: `nestedDataFrame` (default `TRUE`, see
  [`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md))
  and `encoding`, the encoding of the file when `con` is a path:
  `"UTF-8"` (the default) or a name that
  [`iconv()`](https://rdrr.io/r/base/iconv.html) knows, such as
  `"latin1"` or `"UTF-16LE"`. For a connection, give the encoding when
  the connection is created, as in `file(path, encoding = "latin1")`.
  Any other argument is an error, as in jsonlite.

## Value

Without a `handler`, the collected records: a data frame when all
records are objects that can form one (see
[`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md))
and `simplifyDataFrame = TRUE`, otherwise a list or vector with one
element per record. With a `handler`, `NULL`, invisibly.

## Details

JSON text is UTF-8, and a file path is read as UTF-8 without converting
it. For a file in another encoding, name the encoding in `encoding`; R
then converts the text while reading, which is several times slower.
That conversion passes through the encoding of the R session. In a
session that is not UTF-8, a character that the session's encoding lacks
is therefore an error.

## See also

[`stream_out()`](https://ninohardt.github.io/glazelite/reference/stream_out.md)
to write newline-delimited JSON,
[`rbind_pages()`](https://ninohardt.github.io/glazelite/reference/rbind_pages.md)
to combine pages.

## Examples

``` r
path <- tempfile(fileext = ".ndjson")
stream_out(data.frame(id = 1:5, value = c(0.5, 1.5, 2.5, 3.5, 4.5)), path)

stream_in(path)
#>   id value
#> 1  1   0.5
#> 2  2   1.5
#> 3  3   2.5
#> 4  4   3.5
#> 5  5   4.5

# Process two records at a time instead of collecting them
total <- 0
stream_in(path, handler = function(page) total <<- total + sum(page$value),
          pagesize = 2)
total
#> [1] 12.5

# Collect the pages and combine them
pages <- list()
stream_in(path, handler = function(page) pages[[length(pages) + 1]] <<- page,
          pagesize = 2)
rbind_pages(pages)
#>   id value
#> 1  1   0.5
#> 2  2   1.5
#> 3  3   2.5
#> 4  4   3.5
#> 5  5   4.5
unlink(path)
```
