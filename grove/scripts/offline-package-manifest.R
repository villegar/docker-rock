#!/usr/bin/env Rscript

roots <- c("dsBase", "dsTidyverse", "dsGeospatial")
fields <- c("Depends", "Imports", "LinkingTo")

ip <- installed.packages()
if (!all(roots %in% ip[, "Package"])) {
  stop("Missing required packages: ", paste(setdiff(roots, ip[, "Package"]), collapse = ", "))
}

package_path <- function(pkg) {
  rows <- which(ip[, "Package"] == pkg)
  if (!length(rows)) return(NA_character_)
  # Prefer the first library in .libPaths(), matching normal R lookup order.
  paths <- .libPaths()
  rows[order(match(ip[rows, "LibPath"], paths), na.last = TRUE)][1]
}

deps_for <- function(pkg) {
  i <- package_path(pkg)
  if (is.na(i)) return(character())
  desc <- file.path(ip[i, "LibPath"], pkg, "DESCRIPTION")
  d <- read.dcf(desc)
  pieces <- unlist(strsplit(paste(d[1, intersect(fields, colnames(d))], collapse = ","), ","))
  pieces <- trimws(pieces)
  pieces <- pieces[!is.na(pieces) & nzchar(pieces)]
  deps <- sub("\\s*\\(.*$", "", pieces)
  deps <- deps[nzchar(deps)]
  setdiff(deps, c("R", ""))
}

seen <- character()
queue <- roots
while (length(queue)) {
  pkg <- queue[[1]]
  queue <- queue[-1]
  if (pkg %in% seen) next
  seen <- c(seen, pkg)
  queue <- c(queue, setdiff(deps_for(pkg), seen))
}

rows <- lapply(seen, function(pkg) {
  i <- package_path(pkg)
  if (is.na(i)) {
    data.frame(package = pkg, version = NA_character_, library = NA_character_,
               roots = pkg %in% roots, dependencies = NA_character_)
  } else {
    data.frame(package = pkg, version = ip[i, "Version"], library = ip[i, "LibPath"],
               roots = pkg %in% roots, dependencies = paste(deps_for(pkg), collapse = ","))
  }
})
out <- do.call(rbind, rows)
out <- out[order(out$package), ]
write.csv(out, file = commandArgs(trailingOnly = TRUE)[1], row.names = FALSE, na = "")
