# Parse a JSON file with Glaze

Reads the file into native memory and parses it directly without loading
it as an R string, so files larger than R's 2 GB string limit can be
read as long as the file and the parsed R object fit in memory. Use
[`stream_in()`](https://ninohardt.github.io/glazelite/reference/stream_in.md)
with a `handler` to process large NDJSON files page by page.

## Usage

``` r
read_json(path, simplifyVector = FALSE, ...)
```

## Arguments

- path:

  Input file path, or a URL starting with `http://`, `https://`,
  `ftp://`, `ftps://` or `file://`, which is read with
  [`base::url()`](https://rdrr.io/r/base/connections.html), as jsonlite
  reads it with [`file()`](https://rdrr.io/r/base/connections.html).

- simplifyVector:

  Simplify arrays of scalar values to atomic vectors.

- ...:

  Further arguments of
  [`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md),
  such as `simplifyDataFrame`, `simplifyMatrix`, `flatten`,
  `bigint_as_char` and `nestedDataFrame`.

## Value

An R object: a named list for a JSON object; a list, atomic vector,
matrix, array or data frame for a JSON array; a length-one vector for a
JSON scalar; and `NULL` for JSON `null`.

## Details

As in jsonlite, `read_json()` returns nested lists unless
`simplifyVector = TRUE`, and `simplifyDataFrame` and `simplifyMatrix`
default to `simplifyVector`. A file that starts with a UTF-8 byte-order
mark gives a warning and is read without it, and a compressed file
(gzip, bzip2 or xz) is decompressed, as in jsonlite.

## See also

[`write_json()`](https://ninohardt.github.io/glazelite/reference/write_json.md)
to write a JSON file,
[`stream_in()`](https://ninohardt.github.io/glazelite/reference/stream_in.md)
for newline-delimited JSON.

## Examples

``` r
path <- tempfile(fileext = ".json")
write_json(list(id = 1L, values = c(1.5, 2.5)), path, auto_unbox = TRUE)
read_json(path)
#> $id
#> [1] 1
#> 
#> $values
#> $values[[1]]
#> [1] 1.5
#> 
#> $values[[2]]
#> [1] 2.5
#> 
#> 
read_json(path, simplifyVector = TRUE)
#> $id
#> [1] 1
#> 
#> $values
#> [1] 1.5 2.5
#> 
unlink(path)
```
