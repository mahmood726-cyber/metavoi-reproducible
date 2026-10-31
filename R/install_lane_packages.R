.libPaths(c(Sys.getenv("METAVOI_RLIB", local({
  files <- Filter(Negate(is.null), lapply(sys.frames(), function(f) f$ofile))
  script <- if(length(files)) tail(files, 1)[[1]] else sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value=TRUE)[1])
  if(is.na(script)) stop("Run with Rscript or source a file by path")
  base <- dirname(normalizePath(script, mustWork=TRUE))
  root <- if(basename(base) %in% c("R", "analysis")) dirname(base) else base
  options(metavoi.root=root)
  normalizePath(file.path(root, "..", "Rlib"), mustWork=FALSE)
})), .libPaths()))
# END BOOTSTRAP
# Run separately when package installation is authorised.
lib <- Sys.getenv("METAVOI_RLIB", normalizePath(file.path(getOption("metavoi.root"), "..", "Rlib"), mustWork=FALSE))
dir.create(lib, showWarnings=FALSE, recursive=TRUE)
.libPaths(c(lib,.libPaths()))
options(repos = c(CRAN = "https://cloud.r-project.org"))
want <- c(voi = "1.0.3", BCEA = "2.4.83")
for (p in c("voi", "BCEA", "metafor", "metadat")) {
  if (!requireNamespace(p, quietly = TRUE, lib.loc = lib)) install.packages(p, lib = lib, type = "binary")
}
for (p in names(want)) {
  v <- as.character(packageVersion(p, lib.loc = lib))
  if (v != want[[p]]) {
    message(p, " ", v, " installed; fetching pinned ", want[[p]], " from the CRAN archive")
    url <- sprintf("https://cloud.r-project.org/src/contrib/Archive/%s/%s_%s.tar.gz", p, p, want[[p]])
    ok <- tryCatch({ install.packages(url, lib = lib, repos = NULL, type = "source"); TRUE }, error = function(e) FALSE)
    if (!ok) {
      url <- sprintf("https://cloud.r-project.org/src/contrib/%s_%s.tar.gz", p, want[[p]])
      install.packages(url, lib = lib, repos = NULL, type = "source")
    }
  }
}
for (p in c("voi", "BCEA", "metafor", "metadat")) cat(p, as.character(packageVersion(p, lib.loc = lib)), "\n")
