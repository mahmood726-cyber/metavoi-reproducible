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

source(file.path(getOption("metavoi.root"),"R","versions.R"))
source(file.path(getOption("metavoi.root"),"R","compare.R"))
status <- tryCatch({
  check_versions()
  args <- commandArgs(trailingOnly=TRUE)
  if(!length(args)) args <- file.path(getOption("metavoi.root"),"captured","original_summary.json")
  result <- compare_captures(args)
  if(all(result$pass)) 0L else 1L
},error=function(e) { message("VALIDATION REFUSED: ",conditionMessage(e)); 1L })
quit(save="no",status=status)
