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

source(file.path(getOption("metavoi.root"),"R","prng.R"))
if(!requireNamespace("jsonlite",quietly=TRUE)) stop("Install jsonlite into METAVOI_RLIB")
p <- file.path(getOption("metavoi.root"),"analysis","prng_reference_node.json")
if(!file.exists(p)) stop("First run node analysis/test_prng.js")
ref <- jsonlite::fromJSON(p)
for(seed in c(42,71,1041)) {
  fast <- xo_uniforms_raw(seed,20000)
  stopifnot(identical(fast,xo_scalar(seed,20000)), identical(fast,ref$uniforms[[as.character(seed)]]))
  for(L in c(1,127,256,1000)) stopifnot(identical(xo_uniforms_raw(seed,513,37,L),fast[38:550]))
}
stopifnot(max(abs(xo_normals(42,5000)-ref$normals)) < 2e-14)
cat("PRNG: 60000 uniforms exact; 5000 normals within 2e-14; jump offsets and lengths PASS\n")
t <- system.time({
  for(seed in c(42,142,1142)) xo_normals(seed,50000)
  for(seed in 242+7*(0:17)) xo_normals(seed,100000)
  xo_normals(1041,2000); xo_normals(72,5000); xo_normals(102,4000)
  for(b in 1:500) xo_boot_uniforms(b)
})
cat("All streams generated/cached in",t[["elapsed"]],"seconds (warm cache if present)\n")
