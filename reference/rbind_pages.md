# Combine data frames by rows

Binds a list of data frames, such as the pages that
[`stream_in()`](https://ninohardt.github.io/glazelite/reference/stream_in.md)
gives to a handler, into one data frame, as jsonlite's `rbind_pages()`
does. Unlike [`rbind()`](https://rdrr.io/r/base/cbind.html), the data
frames may have different columns: a column that a data frame lacks is
`NA` in its rows (`NULL` in a list column). Columns are in the order in
which they first occur.

## Usage

``` r
rbind_pages(pages)
```

## Arguments

- pages:

  A list of data frames. `NULL` elements are skipped.

## Value

A data frame. Row names, also those of data frame columns, are kept
where some data frame has row names of its own, as in jsonlite: rows
without one are named `"...<row>"`, and repeated names get `"...<row>"`
appended. Otherwise they are automatic.

## Details

Columns of different types are combined as jsonlite combines them (with
the rules of the 'vctrs' package): logical, integer and double give the
widest of them; factors give a factor with the levels of all; a factor
and a character vector give a character vector; `Date` and `POSIXct`
give `POSIXct`; data frame columns are combined in the same way, and
list columns are joined. Other combinations, such as numbers and
strings, are an error. A column of only `NA` (logical) takes the type of
the others.

## See also

[`stream_in()`](https://ninohardt.github.io/glazelite/reference/stream_in.md).

## Examples

``` r
a <- fromJSON('[{"id": 1, "name": "A"}, {"id": 2, "name": "B"}]')
b <- fromJSON('[{"id": 3, "score": 0.5, "at": {"x": 1}}]')
rbind_pages(list(a, NULL, b))
#>   id name score  x
#> 1  1    A    NA NA
#> 2  2    B    NA NA
#> 3  3 <NA>   0.5  1
```
