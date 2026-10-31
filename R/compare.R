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
get_path <- function(x,path) {
  for(k in path) {
    if(is.null(x)) return(NULL)
    if(is.numeric(k)) { if(length(x)<k) return(NULL); x <- x[[k]] } else x <- x[[k]]
  }
  x
}
trace_value <- function(a,chart,i,axis) get_path(a,list("plots",chart,"traces",i,axis))
shape_value <- function(a,chart,i,axis) get_path(a,list("plots",chart,"layout","shapes",i,axis))
card_values <- function(html) {
  if(is.null(html)) return(character())
  pat <- '<div class="big-number"[^>]*>([^<]*)</div>'
  hits <- regmatches(html,gregexpr(pat,html,perl=TRUE))[[1]]
  sub(pat,"\\1",hits,perl=TRUE)
}
report_values <- function(o) {
  x <- o$inputs; ep <- o$evppi; opt <- o$optimal; scale <- x$population*o$df
  list(decision=list(currentOptimal=o$currentDecision,pWrongDecision=o$pWrong,gradeCertainty=o$grade,recommendation=o$recommendation),
    evpi=list(perPatient=o$evpi,population=o$evpiPop,discountFactor=o$df),
    evppi=list(theta=ep$theta*scale,tau2=ep$tau2*scale,thetaFraction=ep$thetaFraction,dominantParameter=ep$dominant),
    evsi=list(optimalN=opt$optimalN,evsiPopulation=opt$evsiPop,trialCost=opt$cost,netBenefit=opt$netBenefit,breakevenN=opt$breakevenN))
}
report_lines <- function(o) {
  x <- o$inputs; ep <- o$evppi; z <- o$optimal; scale <- x$population*o$df
  c('Pooled effect (theta):'=js_fixed(x$theta,6),'Standard error (SE):'=js_fixed(x$se,6),
    'Between-study var (tau2):'=js_fixed(x$tau2,6),'Number of studies (k):'=as.character(x$k),
    'Within-study variance:'=js_fixed(x$withinVar,6),'MCID:'=js_fixed(x$mcid,4),
    'Affected population:'=format_number(x$population),'Time horizon (years):'=as.character(x$horizon),
    'Cost per patient ($):'=format_number(x$costPerPatient),'Discount rate:'=js_fixed(x$discount,4),
    'Monte Carlo simulations:'='50,000','PRNG seed:'='42','Current optimal decision:'=o$currentDecision,
    'P(Wrong decision):'=paste0(js_fixed(o$pWrong*100,2),'%'),'GRADE certainty:'=o$grade,'Recommendation:'=o$recommendation,
    'Per-patient EVPI:'=format_currency(o$evpi),'Population EVPI:'=format_currency(o$evpiPop),'Discount factor:'=js_fixed(o$df,4),
    'EVPPI (theta):'=paste0(format_currency(ep$theta*scale),' (',js_fixed(ep$thetaFraction*100,0),'%)'),
    'EVPPI (tau2):'=paste0(format_currency(ep$tau2*scale),' (',js_fixed((1-ep$thetaFraction)*100,0),'%)'),
    'Dominant parameter:'=ep$dominant,'Optimal trial size (N):'=format_number(z$optimalN),
    'EVSI at optimal N:'=format_currency(z$evsiPop),'Trial cost at optimal N:'=format_currency(z$cost),
    'Net benefit:'=format_currency(z$netBenefit),'Break-even N:'=if(is.null(z$breakevenN)) 'N/A' else format_number(z$breakevenN))
}
# The tolerance for display boundaries allows either neighbouring formatted value.
# This is not permission to add 0.5 ulp to an exact-tier numeric comparison.
display_candidates <- function(v,d) {
  q <- 10^-d; a <- abs(v); boundary <- (floor(a/q)+.5)*q
  vals <- js_fixed(v,d)
  if(abs(a-boundary)<=1e-9*max(1,a)) vals <- unique(c(vals,js_fixed(sign(v)*(boundary-q/2),d),js_fixed(sign(v)*(boundary+q/2),d)))
  vals
}

# Cache only independently regenerated R results, keyed by inputs, implementation
# hashes and package pins. Captured outputs and Node fixtures never enter this cache.
oracle_cache <- function(id,kind,inputs,make) {
  root <- getOption("metavoi.root")
  sources <- c(file.path(root,"R",c("prng.R","oracle.R","compare.R","pinned_versions.csv")))
  signature <- unname(tools::md5sum(sources))
  file <- file.path(root,"cache",paste0("oracle-",id,"-",kind,".rds"))
  if(file.exists(file)) {
    cached <- readRDS(file)
    if(identical(cached$signature,signature) && identical(cached$inputs,inputs)) return(cached$value)
  }
  value <- make(); dir.create(dirname(file),showWarnings=FALSE,recursive=TRUE)
  saveRDS(list(signature=signature,inputs=inputs,value=value),file,compress=FALSE)
  value
}
report_alternatives <- function(o) {
  original <- report_lines(o); out <- lapply(original,function(s)s)
  x <- o$inputs; ep <- o$evppi; z <- o$optimal; scale <- x$population*o$df
  candidates <- function(v,fun) unique(vapply(c(v,v-1e-9*max(1,abs(v)),v+1e-9*max(1,abs(v))),fun,character(1)))
  fixed <- function(key,v,d,suffix="") { out[[key]] <<- paste0(display_candidates(v,d),suffix) }
  money <- function(key,v) { out[[key]] <<- candidates(v,format_currency) }
  fixed("Pooled effect (theta):",x$theta,6); fixed("Standard error (SE):",x$se,6)
  fixed("Between-study var (tau2):",x$tau2,6); fixed("Within-study variance:",x$withinVar,6)
  fixed("MCID:",x$mcid,4); fixed("Discount rate:",x$discount,4); fixed("Discount factor:",o$df,4)
  fixed("P(Wrong decision):",100*o$pWrong,2,"%")
  money("Per-patient EVPI:",o$evpi); money("Population EVPI:",o$evpiPop)
  money("EVSI at optimal N:",z$evsiPop); money("Trial cost at optimal N:",z$cost); money("Net benefit:",z$netBenefit)
  for(par in c("theta","tau2")) {
    frac <- if(par=="theta") ep$thetaFraction else 1-ep$thetaFraction
    out[[paste0("EVPPI (",par,"):")]] <- as.vector(outer(candidates(ep[[par]]*scale,format_currency),display_candidates(100*frac,0),function(a,b) paste0(a," (",b,"%)")))
  }
  out
}

compare_captures <- function(files,label=NULL) {
  need_package("jsonlite"); root <- getOption("metavoi.root")
  source(file.path(root,"R","versions.R")); check_versions()
  corpus <- jsonlite::fromJSON(file.path(root,"corpus","corpus.json"),simplifyVector=FALSE)
  sf <- file.path(root,"corpus","study_runs.json"); mf <- file.path(root,"corpus","study_meta.json")
  if(!file.exists(sf) || !file.exists(mf)) stop("Generate the mandatory study corpus first: Rscript R/study_runs.R")
  corpus <- c(corpus,jsonlite::fromJSON(sf,simplifyVector=FALSE))
  metadata <- jsonlite::fromJSON(mf,simplifyVector=FALSE)
  expected <- c(sprintf("G%03d",0:179),"E_bcg","E_statin","E_sglt2","P_h05","P_h25","P_pop1e6","P_pop25e4","P_se0","P_tau2neg","P_thetaempty","P_onestudy","P_bcg_study","P_egger_study","W_summary","W_study")
  ids <- vapply(corpus,function(x)x$id,character(1))
  if(anyDuplicated(ids) || !setequal(ids,expected)) stop("Corpus IDs differ from the complete preregistered corpus")
  captures <- unlist(lapply(files,function(f) {
    capture <- jsonlite::fromJSON(f,simplifyVector=FALSE)
    page_version(capture$page_sha256) # Reject unregistered pages before comparison.
    lapply(capture$runs,function(run) { run$page_sha256 <- capture$page_sha256; run })
  }),recursive=FALSE)
  capids <- vapply(captures,function(x)x$id,character(1))
  if(anyDuplicated(capids)) stop("Duplicate captured run IDs; supply nonoverlapping captures")
  if(is.null(label)) label <- tools::file_path_sans_ext(basename(files[1]))
  if(!grepl("^[A-Za-z0-9_.-]+$",label) || label %in% c(".","..")) stop("Unsafe result label")
  outdir <- file.path(root,"results",label); dir.create(outdir,recursive=TRUE,showWarnings=FALSE)
  rows <- list(); runid <- ""
  add <- function(tier,quantity,app,ref,tol=1e-9,relative=TRUE,index=NULL,pass=NULL) {
    app <- unlist(app,use.names=FALSE); ref <- unlist(ref,use.names=FALSE)
    if(!length(ref)) ref <- "NULL"
    n <- length(ref); lenok <- length(app)==n
    if(!lenok) app <- rep(NA,n)
    if(is.null(index)) index <- seq_len(n)
    numeric <- is.numeric(ref) && is.numeric(app)
    if(numeric) {
      diff <- abs(app-ref); scale <- if(relative) pmax(1,abs(ref)) else rep(1,n); norm <- diff/scale
      ok <- is.finite(app) & is.finite(ref) & norm<=tol
    } else { diff <- norm <- rep(NA_real_,n); ok <- !is.na(app) & as.character(app)==as.character(ref) }
    if(!is.null(pass)) ok <- rep_len(pass,n) & lenok
    ok[is.na(ok)] <- FALSE
    rows[[length(rows)+1]] <<- data.frame(run_id=runid,tier=tier,quantity=quantity,index=index,app=as.character(app),ref=as.character(ref),absdiff=diff,normdiff=norm,tol=rep_len(tol,n),pass=ok,stringsAsFactors=FALSE)
  }
  exact <- function(q,a,r,tol=1e-9) add("A exact",q,a,r,tol)
  flag <- function(t,q,p) add(t,q,isTRUE(p),TRUE,tol=0)
  disp <- function(q,a,v,d) {
    candidates <- display_candidates(v,d)
    # JSON numbers do not preserve trailing zeroes; canonicalise them first.
    a <- if(length(a)==1 && is.numeric(a)) js_fixed(a,d) else a
    add("A display",q,a,js_fixed(v,d),tol=0,pass=length(a)==1 && a %in% candidates)
  }
  for(run in corpus) {
    runid <- run$id; hit <- match(runid,capids); a <- if(is.na(hit)) list() else captures[[hit]]
    flag("D inputs","capture.present",!is.na(hit)); flag("D inputs","capture.no_runtime_error",!is.na(hit) && is.null(a$error))
    inputs <- if(run$kind=="example") example_inputs(runid) else run$inputs
    # Explicitly allowed refusal is an alternative successful input behaviour.
    if(runid %in% c("P_h05","P_pop1e6","P_pop25e4") && length(a$alerts)>0 && is.null(a$report_json)) {
      flag("D inputs","allowed_refusal",any(nzchar(unlist(a$alerts)))); next
    }
    if(is.na(hit)) next
    o <- oracle_cache(runid,"core",list(inputs=inputs,mode=run$mode,page_sha256=a$page_sha256),function() oracle_run(inputs,run$mode,a$page_sha256))
    if(!is.null(o$error)) {
      add("A exact","refusal.message",unlist(a$alerts),o$error,0)
      flag("D inputs","refusal.no_results",!is.na(hit) && is.null(a$report_json)); next
    }
    x <- o$inputs; scale <- x$population*o$df; ep <- o$evppi; j <- a$report_json$results
    # Compare intended inputs, including study-mode DL estimates and page convention.
    for(k in c("theta","se","tau2","k","withinVar","mcid","population","horizon","costPerPatient","discount")) exact(paste0("inputs.",k),a$report_json$inputs[[k]],x[[k]])
    exact("pWrong",j$decision$pWrongDecision,o$pWrong) # multiples of 1/50000: six decimals retain all information
    exact("decision",j$decision$currentOptimal,o$currentDecision,0); exact("GRADE",j$decision$gradeCertainty,o$grade,0)
    exact("recommendation",j$decision$recommendation,o$recommendation,0); exact("dominant",j$evppi$dominantParameter,ep$dominant,0)
    exact("optimalN",j$evsi$optimalN,o$optimal$optimalN,0)
    exact("breakevenN",if(is.null(j$evsi$breakevenN)) if(is.na(hit)) NA else "NULL" else j$evsi$breakevenN,if(is.null(o$optimal$breakevenN)) "NULL" else o$optimal$breakevenN,0)
    verdict <- if(is.null(a[['evsi-verdict']])) NULL else sub('.*<div class="verdict-title">([^<]*)</div>.*','\\1',a[['evsi-verdict']])
    exact("verdict",verdict,o$verdict,0)
    for(i in 1:2) for(axis in c("x","y")) exact(paste0("density.",i,".",axis),trace_value(a,"chart-posterior",i,axis),o$density[[i]][[axis]])
    exact("NB.bar",trace_value(a,"chart-netbenefit",1,"y"),o$nbBar)
    ap <- unlist(trace_value(a,"chart-evsi",1,"y")); an <- unlist(trace_value(a,"chart-evsi",1,"x"))
    exact("EVSI.N",an,o$curve$n,0); exact("EVSI.population",ap,o$curve$evsiPop)
    # A1: recover per-patient values only with a positive R population * df.
    # At zero scale the population comparison above is the available check.
    if(scale>0) exact("EVSI.perPatient",ap/scale,o$curve$evsi)
    exact("EVSI.cost",trace_value(a,"chart-evsi",2,"y"),o$curve$cost)
    exact("EVSI.netBenefit",trace_value(a,"chart-netben",3,"y"),o$curve$netBenefit)
    pv <- c(ep$theta,ep$tau2)*scale; ix <- order(-pv,seq_along(pv))
    exact("EVPPI.population",trace_value(a,"chart-evppi",1,"x"),pv[ix])
    exact("EVPPI.labels",trace_value(a,"chart-evppi",1,"y"),c("Treatment Effect (theta)","Heterogeneity (tau2)")[ix],0)
    appv <- unlist(trace_value(a,"chart-evppi",1,"x")); if(length(appv)==2) appv <- appv[order(ix)]
    if(scale>0) {
      exact("EVPPI.perPatient",appv/scale,c(ep$theta,ep$tau2))
      frac <- if(length(appv)!=2) NULL else if(sum(appv)>0) appv[1]/sum(appv) else .5
      exact("EVPPI.thetaFraction",frac,ep$thetaFraction)
    }
    # A1: EVPI, df, CVaR and P(treat) use only the A display checks below.
    # At zero scale EVPPI is checked in population units; thetaFraction still
    # has its JSON/text display checks, since the population ratio is undefined.
    for(i in 1:2) {
      exact(paste0("tornado.",i),trace_value(a,"chart-sensitivity-tornado",i,"x"),o$tornado[[if(i==1) "low" else "high"]])
      exact(paste0("tornado.labels.",i),trace_value(a,"chart-sensitivity-tornado",i,"y"),o$tornado$name,0)
      exact(paste0("dominance.grid.",i),trace_value(a,"chart-dominance-cdf",i,"x"),o$dominance$grid)
      exact(paste0("dominance.CDF.",i),trace_value(a,"chart-dominance-cdf",i,"y"),o$dominance[[if(i==1) "cdfTreat" else "cdfNoTreat"]])
      exact(paste0("entropy.N.",i),trace_value(a,"chart-entropy-reduction",i,"x"),o$entropy$curve$n,0)
      exact(paste0("entropy.curve.",i),trace_value(a,"chart-entropy-reduction",i,"y"),o$entropy$curve[[if(i==1) "deltaH" else "postEntropy"]])
    }
    exact("entropy.decision",shape_value(a,"chart-entropy-reduction",1,"y0"),o$entropy$decisionEntropy)
    domcards <- card_values(a[['dominance-stats']]); entcards <- card_values(a[['entropy-stats']]); bootcards <- card_values(a[['bootstrap-stats']])
    exact("dominance.FSD",domcards[1],if(o$dominance$fsdHolds) "Yes" else "No",0)
    exact("dominance.SSD",domcards[2],if(o$dominance$ssdHolds) "Yes" else "No",0)
    exact("dominance.recommendation",domcards[4],o$dominance$recommendation,0)
    disp("dominance.CVaR",domcards[3],o$dominance$cvarTreat,4)
    disp("entropy.bits",entcards[1],o$entropy$decisionEntropy,3)
    disp("entropy.utilization",sub("%$","",entcards[2]),100*o$entropy$decisionEntropy,1)
    disp("entropy.pTreat",sub("%$","",entcards[3]),100*o$entropy$pTreat,1)
    exact("bootstrap.replicates",trace_value(a,"chart-bootstrap-hist",1,"x"),o$bootstrap$distribution)
    for(i in 1:3) exact(paste0("bootstrap.",c("mean","ciLow","ciHigh")[i]),shape_value(a,"chart-bootstrap-hist",i,"x0"),o$bootstrap[[c("mean","ciLow","ciHigh")[i]]])
    disp("bootstrap.cv",sub("%$","",bootcards[3]),100*o$bootstrap$cv,1)
    add("A display","bootstrap.mean",bootcards[1],format_currency(o$bootstrap$mean),0,pass=bootcards[1] %in% vapply(o$bootstrap$mean+c(-1,0,1)*1e-9*max(1,abs(o$bootstrap$mean)),format_currency,character(1)))
    add("A display","bootstrap.CI",bootcards[2],paste(format_currency(o$bootstrap$ciLow),"-",format_currency(o$bootstrap$ciHigh)),0)
    refs <- report_values(o)
    digits <- list(decision=c(pWrongDecision=6),evpi=c(perPatient=6,population=2,discountFactor=6),evppi=c(theta=2,tau2=2,thetaFraction=4),evsi=c(evsiPopulation=2,trialCost=2,netBenefit=2))
    for(section in names(digits)) for(k in names(digits[[section]])) disp(paste0("json.",section,".",k),j[[section]][[k]],refs[[section]][[k]],digits[[section]][[k]])
    lines <- if(is.null(a$report_text)) character() else trimws(strsplit(a$report_text,"\n",fixed=TRUE)[[1]])
    want <- report_lines(o); alternatives <- report_alternatives(o)
    for(k in names(want)) {
      got <- lines[startsWith(lines,k)]; got <- if(length(got)==1) trimws(substring(got,nchar(k)+1)) else NULL
      add("A display",paste0("text.",k),got,want[[k]],0,pass=length(got)==1 && got %in% alternatives[[k]])
    }
    conclusion <- if(o$optimal$netBenefit>0) paste0("A trial of N=",format_number(o$optimal$optimalN)," is recommended (net value: ",format_currency(o$optimal$netBenefit),").") else "Further research is unlikely to be cost-effective at current parameters."
    observed_conclusion <- lines[startsWith(lines,"A trial of N=") | startsWith(lines,"Further research is unlikely")]
    choices <- conclusion
    if(o$optimal$netBenefit>0) choices <- paste0("A trial of N=",format_number(o$optimal$optimalN)," is recommended (net value: ",alternatives[["Net benefit:"]],").")
    add("A display","text.conclusion",observed_conclusion,conclusion,0,pass=length(observed_conclusion)==1 && observed_conclusion %in% choices)
    # Independent package checks on regenerated samples, not app samples.
    pkg <- oracle_cache(runid,"packages",x,function() package_evpi(cbind(no=0,treat=o$nb))); exact("voi.EVPI",pkg$voi,o$evpi); exact("BCEA.EVPI",pkg$BCEA,o$evpi)
    vtheta <- voi::evpi(cbind(no=0,treat=o$nbtheta)); if(is.data.frame(vtheta)) vtheta <- vtheta$evpi
    exact("voi.EVPPI.theta",as.numeric(vtheta),ep$theta)
    # A1: exported EVPI has six decimals; include half the last exported digit.
    add("B closed form","EVPI",j$evpi$perPatient,o$closed$evpi,5*o$closed$evpi_mcse+5e-7,FALSE)
    # At zero scale compare population values, scaling references and MCSEs too.
    voi_divisor <- if(scale>0) scale else 1
    voi_multiplier <- if(scale>0) 1 else scale
    add("B closed form","EVPPI.theta",appv[1]/voi_divisor,o$closed$evppi*voi_multiplier,5*o$closed$evppi_mcse*voi_multiplier+1e-12,FALSE)
    add("B closed form","EVSI",ap/voi_divisor,o$curve$cf*voi_multiplier,5*o$curve$mcse*voi_multiplier+1e-12,FALSE,index=trial_grid)
    if(grepl("^(E_|W_)",runid)) {
      methods <- oracle_cache(runid,"methods",x,function() package_methods(o))
      add("C voi/BCEA methods","EVPPI.gam",methods$evppi,o$closed$evppi,.05*o$closed$evppi+5*methods$evppi_mcse,FALSE)
      add("C voi/BCEA methods","EVSI.normal_known.gam",methods$evsi,o$curve$cf,.05*o$curve$cf+5*methods$evsi_mcse,FALSE,index=trial_grid)
    }
    if(x$tau2==0) add("D structural","tau2.zero.residual",if(length(appv)==2) appv[2] else NULL,0,0)
    if(x$mcid==x$theta) add("D structural","at.estimate.closed.form",o$closed$evpi,sqrt(x$se^2+x$tau2)/sqrt(2*pi),1e-15)
    if(length(ap)==18) {
      add("D structural","EVSI.bound",ap/voi_divisor<=(o$closed$evpi+5*o$curve$mcse)*voi_multiplier,rep(TRUE,18),0,index=trial_grid)
      add("D structural","EVSI.monotone",diff(ap/voi_divisor)>= -5*sqrt(head(o$curve$mcse,-1)^2+tail(o$curve$mcse,-1)^2)*voi_multiplier,rep(TRUE,17),0,index=trial_grid[-1])
    } else { add("D structural","EVSI.bound",NULL,rep(TRUE,18),0); add("D structural","EVSI.monotone",NULL,rep(TRUE,17),0) }
    if(runid=="P_h05") flag("D inputs","positive.fractional.horizon",length(j$evpi$discountFactor)==1 && j$evpi$discountFactor>0)
    if(runid=="P_h25") add("D inputs","whole.years.discount",j$evpi$discountFactor,as.numeric(js_fixed(1+1/1.035,6)),0)
    if(runid %in% c("P_pop1e6","P_pop25e4")) add("D inputs","scientific.population",a$report_json$inputs$population,x$population,0)
    if(run$mode=="study") {
      m <- metadata[[runid]]; if(is.null(m)) stop("Missing study metadata for ",runid)
      add("D specification","unit.variance",a$report_json$inputs$withinVar,m$sigma2,1e-9)
      implied <- a$report_json$inputs$withinVar
      for(i in seq_along(m$studies)) {
        st <- m$studies[[i]]
        # Record study-level vi*ni and the page implied sampling variance.
        add("D specification","study.vi.ni",if(length(implied)) implied/st$ni else NULL,st$vi,1e-9,index=st$label)
      }
    }
    message("Compared ",runid)
  }
  runid <- "V_voi_examples"
  available <- utils::data(package="voi")$results; print(available)
  env <- new.env(); utils::data(list=c("chemo_nb","chemo_pars"),package="voi",envir=env)
  if(!exists("chemo_nb",env,inherits=FALSE) || !exists("chemo_pars",env,inherits=FALSE)) stop("Pinned voi example objects chemo_nb/chemo_pars missing; inspect data(package='voi')")
  nb <- as.matrix(env$chemo_nb); stopifnot(nrow(nb)==nrow(env$chemo_pars),is.numeric(nb))
  own <- mean(apply(nb,1,max))-max(colMeans(nb)); pkg <- package_evpi(nb)
  exact("example.voi.EVPI",pkg$voi,own); exact("example.BCEA.EVPI",pkg$BCEA,own)
  checks <- do.call(rbind,rows)
  write.csv(checks,file.path(outdir,"checks.csv"),row.names=FALSE,na="")
  groups <- split(seq_len(nrow(checks)),paste(checks$tier,checks$quantity,sep="\r"))
  summary <- do.call(rbind,lapply(groups,function(i) data.frame(tier=checks$tier[i[1]],quantity=checks$quantity[i[1]],checks=length(i),passed=sum(checks$pass[i]),max_normdiff=if(all(is.na(checks$normdiff[i]))) NA_real_ else max(checks$normdiff[i],na.rm=TRUE))))
  write.csv(summary,file.path(outdir,"summary.csv"),row.names=FALSE,na="")
  for(t in c("A exact","A display","B closed form","C voi/BCEA methods","D structural","D specification","D inputs")) {
    ix <- checks$tier==t; cat(sprintf("TIER %s: %d/%d\n",t,sum(checks$pass[ix]),sum(ix)))
  }
  cat(sprintf("TOTAL: %d/%d\n",sum(checks$pass),nrow(checks)))
  invisible(checks)
}
