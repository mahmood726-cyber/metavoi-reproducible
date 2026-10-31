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

check_versions <- function() {
  if(as.character(getRversion())!="4.6.0") stop("Required R 4.6.0; found ",getRversion())
  file <- file.path(getOption("metavoi.root"),"R","pinned_versions.csv")
  pins <- read.csv(file,colClasses="character",stringsAsFactors=FALSE)
  if(!identical(pins$package,c("voi","BCEA","metafor","metadat"))) stop("Invalid pinned version manifest")
  if(!identical(pins$version[1:2],c("1.0.3","2.4.83"))) stop("Required voi/BCEA pins were changed")
  for(p in c(pins$package,"jsonlite")) if(!requireNamespace(p,quietly=TRUE)) stop("Missing package ",p," in lane library; install before validation")
  installed <- vapply(pins$package,function(p) as.character(packageVersion(p)),character(1))
  pin <- pins$version=="TO_PIN"
  if(any(pin)) {
    if(Sys.getenv("METAVOI_PIN_NOW")!="1") stop("metafor/metadat TO_PIN: set METAVOI_PIN_NOW=1 once to record installed versions")
    pins$version[pin] <- installed[pin]
    if(any(installed!=pins$version)) stop("Version mismatch before pinning")
    write.csv(pins,file,row.names=FALSE,quote=FALSE)
  }
  if(any(installed!=pins$version)) stop("Package version mismatch: ",paste(pins$package[installed!=pins$version],collapse=", "))
  invisible(pins)
}
