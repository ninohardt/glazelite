# Parse a JSON file with Glaze

Reads the file into native memory and parses it directly without loading
it as an R string, so files larger than R's 2 GB string limit can be
read as long as the file and the parsed R object fit in memory. Use
[`stream_in()`](https://ninohardt.github.io/glazelite/reference/stream_in.md)
with a `handler` to process large NDJSON files page by page.

## Usage

``` r
read_json(
  path,
  simplifyVector = FALSE,
  simplifyDataFrame = simplifyVector,
  simplifyMatrix = simplifyVector,
  nestedDataFrame = TRUE
)
```

## Arguments

- path:

  Input file path.

- simplifyVector:

  Simplify arrays of scalar values to atomic vectors.

- simplifyDataFrame:

  Simplify arrays of records to data frames. Has no effect unless
  `simplifyVector` is also `TRUE`.

- simplifyMatrix:

  Simplify regular arrays of arrays to matrices and higher-dimensional
  arrays. Has no effect unless `simplifyVector` is also `TRUE`.

- nestedDataFrame:

  In a data frame, whether a field that holds objects becomes a data
  frame column, as in jsonlite, or, if `FALSE`, a list column of named
  lists. Has no effect unless `simplifyDataFrame` is in effect. jsonlite
  has no such argument.

## Value

An R object: a named list for a JSON object; a list, atomic vector,
matrix, array or data frame for a JSON array; a length-one vector for a
JSON scalar; and `NULL` for JSON `null`.

## Details

As in jsonlite, `read_json()` returns nested lists unless
`simplifyVector = TRUE`.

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
