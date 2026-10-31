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

# All words are exact nonnegative doubles. Never coerce a full uint32 to R integer.
xo_xor <- function(a,b) as.double(bitwXor(as.integer(a %% 65536),as.integer(b %% 65536))) +
  65536 * as.double(bitwXor(as.integer(floor(a/65536)),as.integer(floor(b/65536))))
xo_rotl <- function(x,k) (x %% 2^(32-k))*2^k + floor(x/2^(32-k))
xo_seed <- function(seed) matrix(c(seed %% 2^32, xo_xor(seed %% 2^32,1812433253),
  xo_xor(seed %% 2^32,1900724961),xo_xor(seed %% 2^32,1223154773)), nrow=1)
xo_step <- function(s) {
  t <- (s[,2] %% 2^23)*512
  s[,3] <- xo_xor(s[,3],s[,1]); s[,4] <- xo_xor(s[,4],s[,2])
  s[,2] <- xo_xor(s[,2],s[,3]); s[,1] <- xo_xor(s[,1],s[,4])
  s[,3] <- xo_xor(s[,3],t); s[,4] <- xo_rotl(s[,4],11)
  s
}
# A2 (2026-10-31): R's %% binds tighter than *, so the product must be bracketed
# before the modulo (JS evaluates rotl*9 % 2**32 left to right).
xo_output <- function(s) ((xo_rotl((s[,2]*5) %% 2^32,7)*9) %% 2^32)/2^32
xo_bits <- function(s) {
  out <- matrix(0,nrow(s),128)
  for(w in 1:4) for(b in 0:31) out[,(w-1)*32+b+1] <- floor(s[,w]/2^b) %% 2
  out
}
xo_words <- function(b) matrix(vapply(1:4,function(w) as.vector(b[,((w-1)*32+1):(w*32),drop=FALSE] %*% 2^(0:31)),numeric(nrow(b))),nrow=nrow(b),ncol=4)
.xo_jumps <- new.env(parent=emptyenv())
xo_jump <- function(n) {
  key <- as.character(n)
  if(exists(key,.xo_jumps,inherits=FALSE)) return(get(key,.xo_jumps))
  # Rows of T are images of basis states; a row state advances by bits %*% T.
  if(!exists("powers",.xo_jumps,inherits=FALSE)) assign("powers",list(xo_bits(xo_step(xo_words(diag(128))))),.xo_jumps)
  powers <- get("powers",.xo_jumps); bit <- 1L
  T <- powers[[1]]
  J <- diag(128); m <- n
  while(m>0) {
    if(m %% 2 == 1) J <- (J %*% T) %% 2
    m <- floor(m/2)
    if(m>0) {
      bit <- bit+1L
      if(length(powers)<bit) powers[[bit]] <- (T %*% T) %% 2
      T <- powers[[bit]]
    }
  }
  assign("powers",powers,.xo_jumps); assign(key,J,.xo_jumps); J
}
xo_uniforms_raw <- function(seed,n,offset=0,L=256L) {
  stopifnot(length(n)==1,n>=0,n==floor(n),offset>=0,offset==floor(offset))
  if(n==0) return(numeric())
  M <- ceiling(n/L)
  start <- xo_bits(xo_seed(seed))
  if(offset>0) start <- (start %*% xo_jump(offset)) %% 2
  # Doubling constructs starts at 0,L,2L,... without M scalar transitions.
  starts <- start; jump <- xo_jump(L)
  while(nrow(starts)<M) {
    starts <- rbind(starts,(starts %*% jump) %% 2)
    if(nrow(starts)<M) jump <- (jump %*% jump) %% 2
  }
  s <- xo_words(starts[seq_len(M),,drop=FALSE])
  out <- matrix(0,L,M)
  for(j in seq_len(L)) { out[j,] <- xo_output(s); s <- xo_step(s) }
  as.vector(out)[seq_len(n)]
}
xo_cached <- function(kind,seed,n,make) {
  dir <- file.path(getOption("metavoi.root"),"cache"); dir.create(dir,showWarnings=FALSE)
  file <- file.path(dir,sprintf("xo-v2-%s-%s-%s.rds",kind,seed,n))
  if(file.exists(file)) {
    x <- readRDS(file)
    if(is.numeric(x) && length(x)==n && all(is.finite(x))) return(x)
    stop("Invalid PRNG cache: ",file)
  }
  x <- make(); saveRDS(x,file,compress=FALSE); x
}
xo_uniforms <- function(seed,n) xo_cached("u",seed,n,function() xo_uniforms_raw(seed,n))
xo_normals <- function(seed,n) xo_cached("z",seed,n,function() {
  out <- numeric(); offset <- 0
  while(length(out)<n) {
    count <- 2*ceiling((n-length(out))*1.35+32)
    u <- 2*xo_uniforms_raw(seed,count,offset)-1; offset <- offset+count
    a <- u[seq.int(1,count,2)]; b <- u[seq.int(2,count,2)]; r <- a*a+b*b
    keep <- r>0 & r<1
    out <- c(out,a[keep]*sqrt(-2*log(r[keep])/r[keep]))
  }
  out[seq_len(n)]
})
xo_scalar <- function(seed,n) {
  s <- xo_seed(seed); out <- numeric(n)
  for(i in seq_len(n)) { out[i] <- xo_output(s); s <- xo_step(s) }
  out
}
# Bootstrap blocks keep peak memory bounded. Offsets are b-major, never reseeded.
xo_boot_uniforms <- function(b) xo_cached("bootstrap-b",b,50000,function() xo_uniforms_raw(71,50000,(b-1)*50000))
