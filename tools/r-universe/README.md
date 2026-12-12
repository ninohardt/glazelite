# Testing an Intel Mac binary

The adjacent `packages.json` is a registry for a separate
`ninohardt.r-universe.dev` repository. If that registry already exists, merge
the entry into the existing array. Follow the
[R-universe setup guide](https://docs.r-universe.dev/publish/set-up.html)
to connect the registry. This file alone does not publish a binary.

The package's own CI has no Intel Mac job: on GitHub's Intel runners the
R setup fails before the package is built. A binary from R-universe is
therefore untested until someone installs it. Verify the package on an
Intel Mac with the oldest supported macOS and matching R version before
advertising it.

From the matching source checkout, run the following in a fresh R session.
It installs only the binary from this registry into a temporary library.

```r
stopifnot(Sys.info()[["sysname"]] == "Darwin", R.version$arch == "x86_64")
lib <- tempfile()
dir.create(lib)
.libPaths(c(lib, .libPaths()))
install.packages("glazelite", lib = lib, type = "binary",
                 repos = "https://ninohardt.r-universe.dev")
library(glazelite, lib.loc = lib)
stopifnot(glazelite_available(),
          as.character(packageVersion("glazelite")) ==
            read.dcf("DESCRIPTION")[1, "Version"])
Sys.setenv(GLAZELITE_REQUIRE_BACKEND = "true")
setwd("tests")
for (script in list.files(pattern = "[.]R$")) source(script, local = new.env())
```

Record the platform, R version, source commit, binary build log and test
results in the local ledger. The registry tracks the default branch.
