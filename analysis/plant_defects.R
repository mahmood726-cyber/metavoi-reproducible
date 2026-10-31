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

source(file.path(getOption("metavoi.root"),"R","compare.R"))
source(file.path(getOption("metavoi.root"),"R","versions.R"))
check_versions()
args <- commandArgs(trailingOnly=TRUE)
if(!length(args)) args <- file.path(getOption("metavoi.root"),"captured","original_summary.json")
root <- getOption("metavoi.root")
base <- compare_captures(args,label="plant_baseline")
cap <- jsonlite::fromJSON(args[1],simplifyVector=FALSE)
# Merge captures without changing the original files.
if(length(args)>1) for(f in args[-1]) cap$runs <- c(cap$runs,jsonlite::fromJSON(f,simplifyVector=FALSE)$runs)
ids <- vapply(cap$runs,function(x)x$id,character(1))
stopifnot(all(c("E_bcg","G100","G000") %in% ids))
for(defect in c("evsi","missing","grade")) {
  mutated <- cap
  if(defect=="evsi") {
    i <- match("E_bcg",ids); curve <- mutated$runs[[i]]$plots[['chart-evsi']]$traces[[1]]
    j <- match(100,unlist(curve$x)); stopifnot(!is.na(j),curve$y[[j]]!=0)
    mutated$runs[[i]]$plots[['chart-evsi']]$traces[[1]]$y[[j]] <- curve$y[[j]]*(1+1e-8)
  } else if(defect=="missing") mutated$runs <- mutated$runs[ids!="G100"] else {
    i <- match("G000",ids); old <- mutated$runs[[i]]$report_json$results$decision$gradeCertainty
    mutated$runs[[i]]$report_json$results$decision$gradeCertainty <- if(old=="HIGH") "LOW" else "HIGH"
  }
  path <- file.path(root,"captured",paste0("planted_",defect,".json"))
  jsonlite::write_json(mutated,path,auto_unbox=TRUE,digits=NA,null="null")
  checks <- compare_captures(path,label=paste0("planted_",defect))
  target_id <- switch(defect,evsi="E_bcg",missing="G100",grade="G000")
  target_q <- switch(defect,evsi="EVSI.population",missing="capture.present",grade="GRADE")
  target <- checks$run_id==target_id & checks$quantity==target_q
  before <- base[base$run_id==target_id & base$quantity==target_q,]
  after <- checks[target,]
  if(defect=="evsi") { before <- before[before$index==4,]; after <- after[after$index==4,] }
  # A generally failing original page is NOT evidence that a planted defect was detected.
  stopifnot(nrow(before)>0,all(before$pass),nrow(after)>0,any(!after$pass),any(!checks$pass))
  cat(sprintf("PLANTED %s: FAIL detected; %d failing checks; target %d/%d failed\n",defect,sum(!checks$pass),sum(!after$pass),nrow(after)))
}
