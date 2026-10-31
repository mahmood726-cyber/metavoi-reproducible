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
need_package <- function(p) if(!requireNamespace(p,quietly=TRUE)) stop("Missing package ",p,"; install into METAVOI_RLIB before running this operation.")
js_sum <- function(x) { s <- 0; for(v in x) s <- s+v; s }
js_mean <- function(x) js_sum(x)/length(x)
js_round <- function(x) floor(x+0.5)
# sprintf uses ties-to-even; detect EXACT binary ties after scaling using the
# decimal expansion of the original double. A tolerance is used only by the
# comparator, never to move an almost-tie onto a rounding boundary.
js_fixed <- function(x,d=0) {
  vapply(x,function(v) {
    if(!is.finite(v)) return(as.character(v))
    a <- abs(v); out <- sprintf(paste0("%.",d,"f"),a)
    expansion <- sprintf("%.1074f",a)
    parts <- strsplit(expansion,".",fixed=TRUE)[[1]]
    fraction <- if(length(parts)>1) parts[2] else ""
    tail <- substring(fraction,d+1)
    if(grepl("^50*$",tail)) {
      # Exact ties are away from zero; integer decimal carry avoids another
      # binary rounding at the boundary.
      digits <- strsplit(gsub(".","",paste0(parts[1],".",substr(fraction,1,d)),fixed=TRUE),"")[[1]]
      carry <- 1L
      for(i in rev(seq_along(digits))) { k <- as.integer(digits[i])+carry; digits[i] <- as.character(k %% 10); carry <- k %/% 10; if(!carry) break }
      if(carry) digits <- c("1",digits)
      raw <- paste0(digits,collapse="")
      out <- if(d) paste0(substr(raw,1,nchar(raw)-d),".",substring(raw,nchar(raw)-d+1)) else raw
    }
    paste0(if(v<0) "-" else "",out)
  },character(1),USE.NAMES=FALSE)
}
format_currency <- function(x) {
  if(abs(x)>=1e9) paste0("$",js_fixed(x/1e9,2),"B") else if(abs(x)>=1e6) paste0("$",js_fixed(x/1e6,2),"M") else if(abs(x)>=1e3) paste0("$",js_fixed(x/1e3,1),"K") else paste0("$",js_fixed(x,0))
}
format_number <- function(x) format(x,big.mark=",",scientific=FALSE,trim=TRUE,digits=15)
discount_factor <- function(rate,years) {
  years <- floor(years)
  if(years<=0) return(0)
  if(rate<=0) years else js_sum((1+rate)^(-(0:(years-1))))
}
evpi_draws <- function(nb) js_mean(pmax(nb,0))-max(js_mean(nb),0)
mcse_evpi <- function(nb) sd(pmax(nb,0)-if(mean(nb)>0) nb else 0)/sqrt(length(nb))
cf_voi <- function(d,s) if(s==0) 0 else s*dnorm(d/s)+d*pnorm(d/s)-max(d,0)
entropy_binary <- function(p) { out <- numeric(length(p)); ok <- p>0 & p<1; out[ok] <- -p[ok]*log2(p[ok])-(1-p[ok])*log2(1-p[ok]); out }
trial_grid <- c(10,20,50,100,150,200,300,500,750,1000,1500,2000,3000,5000,7500,10000,15000,20000)
example_inputs <- function(id) {
  vals <- switch(sub("^E_","",id),bcg=c(-.7141,.1787,.3084,13,.0441,-.2,1e6,20,500,.035),
    statin=c(-.25,.055,.002,5,.017,-.1,1e7,10,2000,.035),sglt2=c(-.30,.065,.005,4,.01,-.15,5e5,5,8000,.035),stop("Unknown example ",id))
  as.list(setNames(vals,c("theta","se","tau2","k","withinVar","mcid","population","horizon","cost","discount")))
}
page_version <- function(page_sha256) {
  versions <- read.csv(file.path(getOption("metavoi.root"),"R","page_versions.csv"),stringsAsFactors=FALSE)
  hit <- which(versions$sha256==page_sha256)
  if(length(hit)!=1 || !versions$version[hit] %in% c("original","fixed")) stop("Unknown or ambiguous page_sha256: ",page_sha256)
  versions$version[hit]
}
parse_oracle_inputs <- function(inputs,mode,version="original") {
  x <- lapply(inputs,function(v) suppressWarnings(as.numeric(v)))
  if(mode=="study") {
    lines <- strsplit(inputs$studydata,"\n",fixed=TRUE)[[1]]
    rows <- lapply(lines,function(line) {
      if(grepl("^\\s*#",line)) return(NULL)
      a <- strsplit(line,",",fixed=TRUE)[[1]]
      v <- suppressWarnings(as.numeric(head(a,2)))
      if(length(v)!=2 || any(!is.finite(v)) || v[2]<=0) return(NULL)
      n <- if(length(a)>=3) suppressWarnings(as.numeric(a[3])) else NA_real_
      c(v,n)
    })
    dat <- do.call(rbind,rows)
    if(is.null(dat) || nrow(dat)<2) return(list(error="Need at least 2 studies with valid yi, vi values."))
    if(version=="fixed" && any(!is.finite(dat[,3]) | dat[,3]<=0)) return(list(error="Trial planning needs study sizes: enter yi, vi, n[, label] per line."))
    need_package("metafor"); fit <- metafor::rma(yi=dat[,1],vi=dat[,2],method="DL")
    x$theta <- as.numeric(fit$b); x$se <- fit$se; x$tau2 <- fit$tau2; x$k <- nrow(dat)
    x$withinVar <- (if(version=="fixed") sum(dat[,3]) else nrow(dat))/sum(1/dat[,2]); x$pageWithinVar <- x$withinVar
    x$study_vi <- dat[,2]
  }
  rules <- list(theta=c("Pooled effect (theta) is required.",-Inf),se=c("SE must be a positive number.",0),tau2=c("tau2 must be non-negative.",0),k=c("k must be at least 1.",1),withinVar=c("Within-study variance must be positive.",0),mcid=c("MCID is required.",-Inf),population=c("Population must be at least 1.",1),horizon=c("Time horizon must be positive.",0),cost=c("Cost per patient must be non-negative.",0),discount=c("Discount rate must be non-negative.",0))
  for(key in names(rules)) {
    v <- x[[key]]; lim <- as.numeric(rules[[key]][2])
    if(length(v)!=1 || !is.finite(v) || v<lim || (key %in% c("se","withinVar","horizon") && v==0)) return(list(error=rules[[key]][1]))
  }
  if(x$k!=floor(x$k)) return(list(error="k must be at least 1."))
  if(x$population!=floor(x$population)) return(list(error="Population must be a whole number of at least 1."))
  if(x$horizon<1) return(list(error="Time horizon must be at least 1 year (annual discounting over whole years)."))
  x$costPerPatient <- x$cost; x$cost <- NULL; x$studydata <- NULL; x
}
find_optimal <- function(curve) {
  best <- which.max(curve$netBenefit); be <- NULL
  for(i in 2:nrow(curve)) if(curve$netBenefit[i-1]>=0 && curve$netBenefit[i]<0) {
    be <- js_round(curve$n[i-1]+diff(curve$n[c(i-1,i)])*curve$netBenefit[i-1]/(curve$netBenefit[i-1]-curve$netBenefit[i]))
  }
  if(is.null(be) && tail(curve$netBenefit,1)>=0) be <- tail(curve$n,1)
  if(is.null(be) && curve$netBenefit[1]<0 && any(curve$netBenefit>0)) for(i in 2:nrow(curve)) {
    if(curve$netBenefit[i-1]<0 && curve$netBenefit[i]>=0) { be <- js_round(curve$n[i-1]+diff(curve$n[c(i-1,i)])*(-curve$netBenefit[i-1])/diff(curve$netBenefit[c(i-1,i)])); break }
  }
  list(optimalN=curve$n[best],evsiPop=curve$evsiPop[best],cost=curve$cost[best],netBenefit=curve$netBenefit[best],breakevenN=be)
}
oracle_run <- function(inputs,mode="summary",page_sha256="ef79562033dae8d4830c40307ab6863dcb3e13200f7988bc90739a4e6b0a5b23") {
  version <- page_version(page_sha256)
  x <- parse_oracle_inputs(inputs,mode,version); if(!is.null(x$error)) return(x)
  th <- x$theta; se <- x$se; tau <- x$tau2; mc <- x$mcid; V <- se*se+tau; s <- sqrt(V); d <- mc-th
  draws <- th+s*xo_normals(42,50000); nb <- mc-draws
  df <- discount_factor(x$discount,x$horizon); scale <- x$population*df
  pw <- mean((draws<mc)!=(js_mean(draws)<mc)); evpi <- evpi_draws(nb)
  lev <- 1+sum(pw>=c(.05,.2,.4))
  grade <- c("HIGH","MODERATE","LOW","VERY LOW")[lev]
  recommendation <- c("Strong recommendation warranted","Conditional recommendation; consider VoI","Further research likely valuable","Further research essential before decision")[lev]
  nbtheta <- mc-(th+se*xo_normals(1142,50000))
  partial <- evpi_draws(nbtheta); full <- evpi_draws(mc-(th+s*xo_normals(if(version=="fixed") 1142 else 142,50000)))
  residual <- max(full-partial,0); fraction <- if(partial+residual>0) partial/(partial+residual) else .5
  curve <- data.frame(n=trial_grid,evsi=0,evsiPop=0,cost=trial_grid*x$costPerPatient,netBenefit=0,mcse=0,cf=0)
  for(i in seq_along(trial_grid)) {
    N <- trial_grid[i]; z <- xo_normals(242+7*(i-1),100000)
    truth <- th+s*z[seq.int(1,100000,2)]
    obs <- truth+sqrt(x$withinVar/N)*z[seq.int(2,100000,2)]
    updated <- ((1/V)*th+(N/x$withinVar)*obs)/(1/V+N/x$withinVar)
    val <- pmax(mc-updated,0)
    curve$evsi[i] <- max(js_mean(val)-max(d,0),0)
    curve$mcse[i] <- sd(val)/sqrt(length(val))
    curve$cf[i] <- cf_voi(d,sqrt(V*V/(V+x$withinVar/N)))
  }
  curve$evsiPop <- curve$evsi*x$population*df; curve$netBenefit <- curve$evsiPop-curve$cost
  optimum <- find_optimal(curve)
  # Tornado uses common random numbers at seed 1041 in every call.
  tz <- xo_normals(1041,2000)
  tev <- function(a) evpi_draws(a$mcid-(a$theta+sqrt(a$se*a$se+a$tau2)*tz))*a$population*discount_factor(a$discount,a$horizon)
  base <- tev(x); tornado <- data.frame(name=c("Treatment Effect (theta)","Heterogeneity (tau2)","MCID","Population"),low=0,high=0,range=0)
  keys <- c("theta","tau2","mcid","population")
  for(i in 1:4) {
    key <- keys[i]; bv <- x[[key]]; bounds <- if(abs(bv)<1e-12) bv+c(-.1,.1) else sort(bv*c(.8,1.2))
    if(key=="tau2") bounds <- pmax(bounds,0)
    if(key=="population") bounds <- pmax(bounds,1)
    a <- x; a[[key]] <- bounds[1]; tornado$low[i] <- tev(a)-base
    a[[key]] <- bounds[2]; tornado$high[i] <- tev(a)-base
  }
  tornado$range <- abs(tornado$high-tornado$low); tornado <- tornado[rev(order(-tornado$range,seq_len(4))),]
  domnb <- mc-(th+s*xo_normals(72,5000)); sorted <- sort(domnb)
  xmin <- min(0,sorted); xmax <- max(0,sorted); margin <- .05*(xmax-xmin); if(margin<.01) margin <- .1
  grid <- xmin-margin+(0:299)*((xmax+margin-(xmin-margin))/299)
  ct <- findInterval(grid,sorted)/5000; cn <- as.numeric(grid>=0); dx <- grid[2]-grid[1]
  fsd <- all(ct<=cn+1e-6); ssd <- all(cumsum(ct*dx)<=cumsum(cn*dx)+1e-6)
  domrec <- if(fsd) "Strong: treat FSD-dominates no-treat" else if(ssd) "Moderate: treat SSD-dominates (risk-averse preference)" else if(js_mean(domnb)>0) "Weak: treat has higher expected NB but no dominance" else "No dominance: no-treat preferred on expected value"
  dominance <- list(grid=grid,cdfTreat=ct,cdfNoTreat=cn,fsdHolds=fsd,ssdHolds=ssd,fsdRatio=mean(ct<=cn+1e-6),cvarTreat=js_mean(head(sorted,250)),recommendation=domrec)
  pt <- pnorm(d/s); H <- entropy_binary(pt); ens <- c(25,50,100,200,500,1000,2000,5000); ez <- xo_normals(102,4000)
  ent <- data.frame(n=ens,deltaH=0,postEntropy=0)
  for(i in 1:8) {
    tv <- x$withinVar/ens[i]; obs <- th+sqrt(tv+if(version=="fixed") V else tau)*ez[((i-1)*500+1):(i*500)]
    prec <- 1/V+1/tv; post <- ((1/V)*th+(1/tv)*obs)/prec
    ent$postEntropy[i] <- js_mean(entropy_binary(pnorm((mc-post)/sqrt(1/prec))))
    ent$deltaH[i] <- max(0,H-ent$postEntropy[i])
  }
  boot <- numeric(500)
  for(b in 1:500) {
    w <- -log(xo_boot_uniforms(b)+1e-30); w <- w/js_sum(w)
    boot[b] <- max(js_sum(w*pmax(nb,0))-max(js_sum(w*nb),0),0)*x$population*df
  }
  bm <- js_mean(boot); bsd <- sqrt(js_mean((boot-bm)^2)); bs <- sort(boot)
  denx <- th-4*s+(0:199)*((th+4*s-(th-4*s))/199); deny <- dnorm(denx,th,s); boundary <- dnorm(mc,th,s)
  density <- list(list(x=c(denx[denx<=mc],mc),y=c(deny[denx<=mc],boundary)),list(x=c(mc,denx[denx>mc]),y=c(boundary,deny[denx>mc])))
  list(inputs=x,draws=draws,nb=nb,nbtheta=nbtheta,pWrong=pw,grade=grade,recommendation=recommendation,df=df,
    evpi=evpi,evpiPop=evpi*x$population*df,evppi=list(theta=partial,tau2=residual,thetaFraction=fraction,dominant=if(fraction>=.5) "treatment effect" else "heterogeneity"),
    curve=curve,optimal=optimum,currentDecision=if(d>0) "Treat" else "Do not treat",nbBar=c(d,0),
    verdict=if(optimum$netBenefit>0) "Further Research is Worthwhile" else "Further Research May Not Be Cost-Effective",
    tornado=tornado,dominance=dominance,entropy=list(pTreat=pt,decisionEntropy=H,curve=ent),
    bootstrap=list(distribution=boot,mean=bm,ciLow=bs[13],ciHigh=bs[488],sd=bsd,cv=if(bm>1e-10) bsd/bm else 0),density=density,
    closed=list(evpi=cf_voi(d,s),evppi=cf_voi(d,se),evpi_mcse=mcse_evpi(nb),evppi_mcse=mcse_evpi(nbtheta)))
}
package_evpi <- function(nb) {
  need_package("voi"); need_package("BCEA")
  v <- voi::evpi(nb)
  if(is.data.frame(v)) v <- v$evpi
  b <- BCEA::bcea(e=nb,c=matrix(0,nrow(nb),ncol(nb)),ref=1,k=1,plot=FALSE)
  idx <- which(b$k==1)
  if(length(idx)!=1 || length(b$evi)<idx) stop("BCEA did not return EVPI at k=1")
  list(voi=as.numeric(v),BCEA=as.numeric(b$evi[idx]))
}
package_methods <- function(o) {
  need_package("voi"); set.seed(2026)
  x <- o$inputs; m <- 100000; mu <- rnorm(m,x$theta,x$se)
  pred <- mu+rnorm(m,0,sqrt(x$tau2)); nb <- cbind(no=0,treat=x$mcid-pred)
  pp <- voi::evppi(nb,data.frame(mu=mu),pars="mu",method="gam")$evppi
  # EVSI learns the predictive effect; this is the preregistered normal-normal model.
  sv <- voi::evsi(nb,data.frame(pred=pred),pars="pred",study="normal_known",aux_pars=list(sd=sqrt(x$withinVar)),n=trial_grid,method="gam")
  if(length(pp)!=1 || !all(trial_grid %in% sv$n)) stop("Unexpected voi method output")
  d <- x$mcid-x$theta; V <- x$se^2+x$tau2
  sepp <- mcse_evpi(x$mcid-mu)
  sesv <- vapply(trial_grid,function(N) {
    obs <- pred+rnorm(m,0,sqrt(x$withinVar/N)); updated <- (x$theta/V+N*obs/x$withinVar)/(1/V+N/x$withinVar)
    # Both updated perfect NB and baseline expected NB are estimated by the package.
    sd(pmax(x$mcid-updated,0)-if(mean(nb[,2])>0) nb[,2] else 0)/sqrt(m)
  },numeric(1))
  list(evppi=pp,evppi_mcse=sepp,evsi=sv$evsi[match(trial_grid,sv$n)],evsi_mcse=sesv)
}
