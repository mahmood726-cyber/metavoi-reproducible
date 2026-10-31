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

source(file.path(getOption("metavoi.root"),"R","oracle.R"))
stopifnot(js_round(.5)==1,js_round(-.5)==0,js_fixed(.125,2)=="0.13",js_fixed(-.125,2)=="-0.13",js_fixed(2.55,1)=="2.5")
stopifnot(discount_factor(.035,2.5)==1+1/1.035)
for(probe in list(c("se","0","SE must be a positive number."),c("tau2","-0.1","tau2 must be non-negative."),c("theta","","Pooled effect (theta) is required."))) {
  x <- example_inputs("bcg"); x[[probe[1]]] <- probe[2]
  stopifnot(oracle_run(x)$error==probe[3])
}
stopifnot(oracle_run(list(studydata="-.5, .04, A"),"study")$error=="Need at least 2 studies with valid yi, vi values.")
x <- example_inputs("bcg"); x$population <- "1e6"; stopifnot(parse_oracle_inputs(x,"summary")$population==1e6)
t <- system.time(o <- oracle_run(example_inputs("bcg")))
stopifnot(length(o$draws)==50000,nrow(o$curve)==18,length(o$bootstrap$distribution)==500,
  sum(vapply(o$density,function(x)length(x$x),integer(1)))==202,all(is.finite(o$curve$evsi)),all(o$curve$evsi>=0))
cat("Base-R oracle smoke checks PASS; elapsed",t[["elapsed"]],"seconds\n")
