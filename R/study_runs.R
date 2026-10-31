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
write_study_runs <- function() {
  for(p in c("metafor","metadat","jsonlite")) need_package(p)
  env <- new.env(); data("dat.bcg",package="metadat",envir=env); data("dat.egger2001",package="metadat",envir=env)
  bcg <- metafor::escalc(measure="RR",ai=tpos,bi=tneg,ci=cpos,di=cneg,data=env$dat.bcg)
  bcg$ni <- with(bcg,tpos+tneg+cpos+cneg); bcg$label <- paste(bcg$author,bcg$year)
  eg <- env$dat.egger2001; drop <- grepl("ISIS[ -]?4",eg$study,ignore.case=TRUE)
  if(sum(drop)!=1) stop("Expected exactly one ISIS-4 label")
  eg <- eg[!drop,]; print(eg[,c("study","year","ai","n1i","ci","n2i")],row.names=FALSE)
  eg <- metafor::escalc(measure="OR",ai=ai,bi=n1i-ai,ci=ci,di=n2i-ci,data=eg)
  eg$ni <- eg$n1i+eg$n2i; eg$label <- paste(eg$study,eg$year)
  meta <- function(dat) {
    fit <- metafor::rma(yi=dat$yi,vi=dat$vi,method="DL")
    list(theta=as.numeric(fit$b),se=fit$se,tau2=fit$tau2,k=nrow(dat),sigma2=sum(dat$ni)/sum(1/dat$vi),pageWithinVar=nrow(dat)/sum(1/dat$vi),
      studies=data.frame(label=dat$label,yi=dat$yi,vi=dat$vi,ni=dat$ni,unitVariance=dat$vi*dat$ni))
  }
  mb <- meta(bcg); me <- meta(eg)
  typed <- function(x) lapply(x,function(v) if(is.numeric(v)) sprintf("%.17g",v) else as.character(v))
  lines <- function(dat) paste(sprintf("%.17g, %.17g, %.17g, %s",dat$yi,dat$vi,dat$ni,dat$label),collapse="\n")
  decision <- example_inputs("E_bcg")[c("mcid","population","horizon","cost","discount")]
  worked <- list(mcid=log(.95),population=100000,horizon=10,cost=2000,discount=.035)
  run <- function(id,mode,inputs) list(id=id,kind="study",mode=mode,inputs=typed(inputs),clicks=list())
  runs <- list(run("P_bcg_study","study",c(list(studydata=lines(bcg)),decision)),
    run("P_egger_study","study",c(list(studydata=lines(eg)),decision)),
    run("W_summary","summary",c(me[c("theta","se","tau2","k")],list(withinVar=me$sigma2),worked)),
    run("W_study","study",c(list(studydata=lines(eg)),worked)))
  root <- getOption("metavoi.root")
  jsonlite::write_json(runs,file.path(root,"corpus","study_runs.json"),auto_unbox=TRUE,pretty=TRUE,digits=NA)
  jsonlite::write_json(list(P_bcg_study=mb,P_egger_study=me,W_summary=me,W_study=me),file.path(root,"corpus","study_meta.json"),auto_unbox=TRUE,pretty=TRUE,digits=NA)
  invisible(runs)
}
if(sys.nframe()==0) write_study_runs()
