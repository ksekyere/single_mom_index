# utils_minwage.R
# County minimum wage, 2022: the state rate adjusted for regional state rates (New York,
# Oregon) and for city and county ordinances, averaged over each county's residents.
# Rates are those in effect on July 1, 2022, as entered in data/sources/minwage/.
#
# Each county starts from its state's rate. A "region" row replaces it (it can be lower, as
# in Oregon's nonurban counties); a "county" row raises it for the whole county. A "place" or
# "county_balance" row (a county's unincorporated area) raises it for that part of the
# county, weighted by the part's share of the county's population. Where a local rate is
# below the base rate the base rate applies, as it does in law.

library(dplyr)

# Census subcounty population estimates (SUB-EST2022). Returns county totals and the
# county parts of incorporated places, including each county's unincorporated balance.
read_subcounty_pop <- function(path) {
  # The file may be UTF-8 (with or without a byte-order mark) or Latin-1 (accented place
  # names such as Española), so read the bytes, convert them to UTF-8 and then parse them
  bytes <- readBin(path, "raw", file.size(path))
  if (length(bytes) >= 3 && all(bytes[1:3] == as.raw(c(0xef, 0xbb, 0xbf)))) bytes <- bytes[-(1:3)]
  txt <- rawToChar(bytes)
  if (!validUTF8(txt)) txt <- iconv(txt, from = "latin1", to = "UTF-8")
  raw <- read.csv(text = txt, colClasses = "character", check.names = FALSE)
  # Clean the column names: the Census file can start with a byte-order mark, which read as
  # Latin-1 turns "SUMLEV" into "ï»¿SUMLEV"
  names(raw) <- toupper(gsub("[^A-Za-z0-9_]", "", names(raw)))
  needed <- c("SUMLEV", "STATE", "COUNTY", "PLACE", "NAME", "STNAME", "POPESTIMATE2022")
  missing <- setdiff(needed, names(raw))
  if (length(missing) > 0) {
    stop("The Census population file is missing columns: ", paste(missing, collapse = ", "),
         ".
Its first columns are: ", paste(head(names(raw), 8), collapse = ", "),
         "
If that looks like a web page, the download failed: delete ", path,
         " and download sub-est2022.csv by hand (see 01_download.R).")
  }
  raw <- raw |>
    mutate(sumlev = as.integer(SUMLEV), pop = as.numeric(POPESTIMATE2022),
           GEOID = paste0(STATE, COUNTY))
  list(
    county = raw |> filter(sumlev == 50) |> select(GEOID, county_pop = pop),
    places = raw |> filter(sumlev == 162) |> select(STATE, PLACE, NAME, STNAME),
    parts  = raw |> filter(sumlev == 157) |>
      select(GEOID, STATE, PLACE, part_name = NAME, part_pop = pop)
  )
}

# counties: GEOID, state, state_name. state_rates: state, effective_minwage.
# local: the reference table. pop: output of read_subcounty_pop().
build_county_minwage <- function(counties, state_rates, local, pop) {
  local <- local |> mutate(geoid = as.character(geoid), rate = as.numeric(rate))
  bad_scope <- setdiff(local$scope, c("state", "region", "county", "county_balance", "place"))
  if (length(bad_scope) > 0) stop("Unknown scope in local minimum wage table: ", paste(bad_scope, collapse = ", "))

  base <- counties |>
    select(GEOID, state, state_name) |>
    left_join(select(state_rates, state, state_minwage_effective = effective_minwage), by = "state") |>
    left_join(local |> filter(scope == "region") |> select(GEOID = geoid, region_rate = rate), by = "GEOID") |>
    left_join(local |> filter(scope == "county") |> select(GEOID = geoid, county_rate = rate), by = "GEOID") |>
    mutate(
      base_minwage = coalesce(region_rate, state_minwage_effective),
      base_minwage = pmax(base_minwage, coalesce(county_rate, 0))
    )

  # Places: find each one in the Census file by state and full name ("Seattle city"),
  # then take its parts in every county it reaches
  place_rows <- local |> filter(scope == "place") |>
    left_join(distinct(counties, state, state_name), by = "state") |>
    left_join(pop$places, by = c("state_name" = "STNAME", "area" = "NAME"))
  unmatched <- place_rows |> filter(is.na(PLACE))
  if (nrow(unmatched) > 0) stop("Places not found in the Census population file: ",
                                paste0(unmatched$area, ", ", unmatched$state, collapse = "; "))
  dupes <- place_rows |> count(state, area) |> filter(n > 1)
  if (nrow(dupes) > 0) stop("Place names matched more than once: ", paste(dupes$area, collapse = ", "))

  place_parts <- place_rows |>
    select(STATE, PLACE, area, rate) |>
    inner_join(pop$parts, by = c("STATE", "PLACE")) |>
    select(GEOID, area, rate, part_pop)

  # Unincorporated balance of a county: the Census "Balance of ... County" row (place code
  # 99990), or else the county total minus its incorporated place parts
  balance_pop <- pop$county |>
    left_join(pop$parts |> filter(PLACE == "99990") |> select(GEOID, balance = part_pop), by = "GEOID") |>
    left_join(pop$parts |> filter(PLACE != "99990") |> group_by(GEOID) |>
                summarise(in_places = sum(part_pop), .groups = "drop"), by = "GEOID") |>
    transmute(GEOID, part_pop = coalesce(balance, county_pop - coalesce(in_places, 0)))
  balance_rows <- local |> filter(scope == "county_balance") |>
    select(GEOID = geoid, area, rate) |>
    left_join(balance_pop, by = "GEOID")
  if (any(is.na(balance_rows$part_pop))) stop("No unincorporated population found for: ",
                                              paste(balance_rows$area[is.na(balance_rows$part_pop)], collapse = ", "))

  parts <- bind_rows(place_parts, balance_rows) |>
    left_join(select(base, GEOID, base_minwage), by = "GEOID") |>
    mutate(part_rate = pmax(rate, base_minwage))

  covered <- parts |>
    group_by(GEOID) |>
    summarise(
      covered_pop      = sum(part_pop),
      covered_wage_pop = sum(part_pop * part_rate),
      above_pop        = sum(part_pop[part_rate > base_minwage]),   # parts where the local rate is higher
      local_places     = paste(sort(unique(area)), collapse = "; "),
      .groups = "drop"
    )

  out <- base |>
    left_join(pop$county, by = "GEOID") |>
    left_join(covered, by = "GEOID") |>
    mutate(
      covered_pop      = coalesce(covered_pop, 0),
      covered_wage_pop = coalesce(covered_wage_pop, 0),
      above_pop        = coalesce(above_pop, 0),
      county_minwage   = if_else(covered_pop > 0,
                                 (covered_wage_pop + (county_pop - covered_pop) * base_minwage) / county_pop,
                                 base_minwage),
      # Share of residents where a local or regional rate above the state's applies
      local_minwage_share = case_when(
        is.na(state_minwage_effective) ~ NA_real_,
        base_minwage > state_minwage_effective ~ 1,
        above_pop > 0 ~ above_pop / county_pop,
        TRUE ~ 0
      ),
      local_minwage_places = local_places
    )

  if (any(out$covered_pop > out$county_pop * 1.001, na.rm = TRUE)) stop("Covered population exceeds county population")
  missing_pop <- out |> filter(covered_pop > 0, is.na(county_pop))
  if (nrow(missing_pop) > 0) stop("No county population for: ", paste(missing_pop$GEOID, collapse = ", "))

  out |> select(GEOID, state_minwage_effective, county_minwage, local_minwage_share, local_minwage_places)
}
