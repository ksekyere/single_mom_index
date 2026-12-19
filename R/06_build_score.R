# 06_build_score.R
# Single Mom Index conditions score, 2022: one 0-100 number for how hard the conditions a
# single mother faces are, for states and counties. Higher means easier conditions.
# Reads only committed outputs (no download or API key). Run after 05_state_policy.R.
#
# Three measures, equal weight, each covering something the others do not:
#   budget_share_blended    basic-needs budget as a share of single mothers' median income
#                           after taxes and credits
#                           (what it costs to live there, against what single mothers earn)
#   wage_needed_to_minwage  hourly wage needed to cover that budget, divided by the minimum
#                           wage (how far a low-wage job falls short)
#   pov_rate_single_mom     share of single-mother families below the poverty line
#                           (how many are already in hardship)
# Childcare plus rent is left out: both are inside the budget, so it would count them twice.
# State policies are left out by design: their dollars already reach the budget and the wage
# needed, and the score describes conditions, not a grade on policy.
#
# Scaling: each measure is turned around so that higher is better and scaled from 0 to 100
# between the 5th and 95th percentiles of the places scored (states or counties), clipping the
# extremes so that one unusual place does not compress everyone else. The score is the mean of
# the three. Scores compare places with each other in 2022; they are not absolute standards.
#
# What is published: the score is kept in the data files but not posted. Readers see each
# state's conditions group, which says how firmly it stands across eight alternative versions
# of the score, with a profile line and a policy checklist; counties get a relative band.
#
# Outputs
#   output/state_profile_2022.csv     the published view: group, profile line, the three
#                                     measures and the 2022 policy checklist (no score, no total)
#   output/score_state_2022.csv       score, rank, scaled measures and group, by state
#   output/score_county_2022.csv      score and band, by county (reliable estimates only)
#   output/score_sensitivity_2022.csv each state's rank under alternative weights and scaling

library(dplyr)
library(here)

out_dir <- here("output")

measures <- c(budget_share_blended = "budget",
              wage_needed_to_minwage = "wage",
              pov_rate_single_mom = "poverty")
base_weights <- c(budget_share_blended = 1, wage_needed_to_minwage = 1, pov_rate_single_mom = 1) / 3

# Higher value = harder conditions for all three measures, so the scaled value is reversed
scale_measure <- function(x, lo_p = 0.05, hi_p = 0.95) {
  lo <- quantile(x, lo_p, na.rm = TRUE, names = FALSE)
  hi <- quantile(x, hi_p, na.rm = TRUE, names = FALSE)
  100 * (hi - pmin(pmax(x, lo), hi)) / (hi - lo)
}

score_places <- function(d, weights = base_weights, scaler = scale_measure) {
  scaled <- sapply(names(weights), function(m) scaler(d[[m]]))
  as.vector(scaled %*% (weights / sum(weights)))
}

band_labels <- c("Much harder than most", "Harder than most", "Near the middle",
                 "Easier than most", "Much easier than most")
band_of <- function(score) cut(score, breaks = c(-Inf, 20, 40, 60, 80, Inf), right = FALSE,
                               labels = band_labels)

# ---- States -------------------------------------------------------------------
index_state  <- read.csv(file.path(out_dir, "index_state_2022.csv"))
budget_state <- read.csv(file.path(out_dir, "budget_state_2022.csv"))

# Childcare price coverage: the share of a state's single-mother families who live in counties
# with a childcare price. A state is scored and grouped only when prices cover at least
# `min_coverage` of them; otherwise its budget rests on a few counties that may not represent
# the state (in 2022 data, Missouri: 7 of 115 counties, 58% of single-mother families).
min_coverage <- 0.75
coverage <- read.csv(file.path(out_dir, "index_county_2022.csv")) |>
  group_by(state) |>
  summarise(
    counties_total            = n(),
    counties_priced           = sum(!is.na(price_center_infant)),
    childcare_family_coverage = sum(single_mom_kids_under_18E[!is.na(price_center_infant)], na.rm = TRUE) /
                                sum(single_mom_kids_under_18E, na.rm = TRUE),
    .groups = "drop")

states <- index_state |>
  select(state, state_name, single_mom_families, pov_rate_single_mom, childcare_price_year) |>
  left_join(select(budget_state, state, budget_share_blended, wage_needed_to_minwage), by = "state") |>
  left_join(coverage, by = "state")

low_coverage <- !is.na(states$childcare_family_coverage) &
  states$childcare_family_coverage > 0 & states$childcare_family_coverage < min_coverage
coverage_note <- function(d) sprintf("childcare prices cover only %d%% of single-mother families (%d of %d counties)",
                                     round(100 * d$childcare_family_coverage), d$counties_priced, d$counties_total)

scored <- complete.cases(states[, names(measures)]) & !low_coverage
st <- states[scored, ]
for (m in names(measures)) st[[paste0("scaled_", measures[[m]])]] <- round(scale_measure(st[[m]]), 1)
st$smi_score <- round(score_places(st), 1)
st$smi_rank  <- rank(-st$smi_score, ties.method = "min")   # 1 = easiest conditions

score_state <- states |>
  left_join(select(st, state, starts_with("scaled_"), smi_score, smi_rank), by = "state") |>
  mutate(score_note = case_when(
    !is.na(smi_score)            ~ "",
    is.na(childcare_price_year)  ~ "Not scored: no childcare prices for the state, so no budget",
    !is.na(childcare_family_coverage) & childcare_family_coverage < min_coverage ~
      paste0("Not scored: ", coverage_note(pick(childcare_family_coverage, counties_priced, counties_total))),
    TRUE                         ~ "Not scored: a measure is missing for the state")) |>
  arrange(smi_rank)

# ---- Sensitivity (states) -------------------------------------------------------
variants <- list(
  "Budget weighted double"       = list(w = c(2, 1, 1)),
  "Wage needed weighted double"  = list(w = c(1, 2, 1)),
  "Poverty weighted double"      = list(w = c(1, 1, 2)),
  "Without budget"               = list(w = c(0, 1, 1)),
  "Without wage needed"          = list(w = c(1, 0, 1)),
  "Without poverty"              = list(w = c(1, 1, 0)),
  "No clipping (full range)"     = list(s = function(x) scale_measure(x, 0, 1)),
  "Percentile ranks"             = list(s = function(x) 100 * (1 - (rank(x) - 1) / (sum(!is.na(x)) - 1)))
)
sens <- lapply(names(variants), function(v) {
  w <- if (is.null(variants[[v]]$w)) base_weights else setNames(variants[[v]]$w, names(base_weights))
  s <- if (is.null(variants[[v]]$s)) scale_measure else variants[[v]]$s
  sc <- score_places(st, w, s)
  tibble(state = st$state, variant = v, rank = rank(-sc, ties.method = "min"))
}) |> bind_rows()

sens_summary <- sens |>
  group_by(variant) |>
  summarise(spearman_with_base = cor(rank, st$smi_rank[match(state, st$state)], method = "spearman"),
            .groups = "drop")

score_sensitivity <- st |>
  select(state, state_name, smi_score, smi_rank) |>
  left_join(sens |> group_by(state) |>
              summarise(rank_best = min(rank), rank_worst = max(rank), .groups = "drop"),
            by = "state") |>
  left_join(tidyr::pivot_wider(sens, names_from = variant, values_from = rank), by = "state") |>
  arrange(smi_rank)
write.csv(score_sensitivity, file.path(out_dir, "score_sensitivity_2022.csv"), row.names = FALSE)

# ---- Conditions groups (states) --------------------------------------------------
# A state's group depends on where its rank falls across the main score and all eight
# alternatives, not on a cutoff applied to one score:
#   Consistently easier   top third of scored states in every version
#   Leans easier          top half in every version
#   Mixed                 crosses the middle: the answer depends on which measure counts most
#   Leans harder          bottom half in every version
#   Consistently harder   bottom third in every version
group_levels <- c("Consistently easier than most states", "Leans easier than most states", "Mixed",
                  "Leans harder than most states", "Consistently harder than most states")
n_st  <- nrow(st)
third <- floor(n_st / 3)
half  <- ceiling(n_st / 2)
groups <- score_sensitivity |>
  mutate(
    best  = pmin(rank_best, smi_rank),
    worst = pmax(rank_worst, smi_rank),
    conditions_group = case_when(
      worst <= third            ~ group_levels[1],
      best  >  n_st - third     ~ group_levels[5],
      worst <= half             ~ group_levels[2],
      best  >= half             ~ group_levels[4],
      TRUE                      ~ group_levels[3]
    )
  ) |>
  select(state, conditions_group, rank_best = best, rank_worst = worst)

# Profile line: where the state stands on each measure among scored states (top third =
# better than most, bottom third = worse than most), with the value itself
describe <- function(m, x) switch(m,
  budget_share_blended   = sprintf("the basic-needs budget is %d%% of single mothers' median income after taxes and credits", round(100 * x)),
  wage_needed_to_minwage = sprintf("covering the budget takes %.1f times the minimum wage", x),
  pov_rate_single_mom    = sprintf("%d%% of single-mother families are below the poverty line", round(100 * x)))
measure_names <- c(budget_share_blended = "cost", wage_needed_to_minwage = "pay",
                   pov_rate_single_mom = "poverty")
standing <- sapply(names(measure_names), function(m) {
  r <- rank(st[[m]], ties.method = "min")          # 1 = lowest = best
  ifelse(r <= third, "better", ifelse(r > n_st - third, "worse", "middle"))
})
profile_line <- sapply(seq_len(n_st), function(i) {
  part <- function(level, label) {
    ms <- names(measure_names)[standing[i, ] == level]
    if (length(ms) == 0) return(NULL)
    paste0(label, ": ", paste(sapply(ms, function(m) paste0(measure_names[[m]], " (", describe(m, st[[m]][i]), ")")),
                              collapse = "; "), ".")
  }
  paste(c(part("better", "Better than most states on"), part("worse", "Worse than most states on"),
          part("middle", "Near the middle on")), collapse = " ")
})
groups <- groups |> left_join(tibble(state = st$state, profile = profile_line), by = "state")

# Easier is relative, not easy: in every state the budget is more than single mothers' median
# income, so the profile of an easier state opens by saying so
stopifnot(all(st$budget_share_blended > 1))   # true in 2022; recheck the wording if it changes
groups <- groups |>
  mutate(profile = if_else(
    conditions_group %in% group_levels[1:2],
    paste0("Easier than most states, but the basic-needs budget is still more than the typical ",
           "single mother's income after taxes and credits. ", profile),
    profile))

score_state <- score_state |>
  left_join(groups, by = "state") |>
  mutate(conditions_group = coalesce(conditions_group, "Not grouped"))
write.csv(score_state, file.path(out_dir, "score_state_2022.csv"), row.names = FALSE)

# ---- Published state view: group, profile and policy checklist -------------------
# The checklist lists 2022 facts from 05_state_policy.R side by side. They are not added up,
# weighted or grouped: the index does not grade state policy.
policy <- read.csv(file.path(out_dir, "state_policy_2022.csv"))
yes_no <- function(x) case_when(x == 1 ~ "Yes", x == 0 ~ "No", TRUE ~ "No data")
checklist <- policy |>
  transmute(
    state,
    paid_family_leave = yes_no(pfml_2022),
    paid_sick_days    = yes_no(paid_sick_2022),
    state_eitc = case_when(eitc_2022 == 1 & eitc_refundable == 1 ~ "Refundable",
                           eitc_2022 == 1 ~ "Not refundable",
                           eitc_2022 == 0 ~ "None", TRUE ~ "No data"),
    state_child_tax_credit = case_when(ctc_2022 == "refundable" ~ "Refundable",
                                       ctc_2022 == "nonrefundable" ~ "Not refundable",
                                       ctc_2022 == "none" ~ "None", TRUE ~ "No data"),
    childcare_subsidy_reaches_wage_needed = case_when(
      childcare_limit_to_wage_needed >= 1 ~ "Yes",
      childcare_limit_to_wage_needed <  1 ~ "No",
      TRUE ~ "No data"),
    tanf_max_pct_poverty_line = tanf_pct_fpl,
    child_support_passed_through = case_when(
      cs_passthrough_level == "" | is.na(cs_passthrough_level) ~ "No data",
      TRUE ~ paste0(toupper(substr(cs_passthrough_level, 1, 1)), substring(cs_passthrough_level, 2)))
  )

state_profile <- score_state |>
  select(state, state_name, conditions_group, profile,
         budget_share_blended, wage_needed_to_minwage, pov_rate_single_mom, childcare_price_year,
         childcare_family_coverage, counties_priced, counties_total) |>
  mutate(childcare_family_coverage = round(childcare_family_coverage, 3)) |>
  mutate(profile = coalesce(profile, case_when(
           is.na(childcare_price_year) ~ "Not grouped: no childcare prices for the state, so no budget",
           !is.na(childcare_family_coverage) & childcare_family_coverage < min_coverage ~
             paste0("Not grouped: ", coverage_note(pick(childcare_family_coverage, counties_priced, counties_total)), "."),
           TRUE ~ "Not grouped: no basic-needs budget for the state")),
         # Say so when a grouped state's budget rests on childcare prices from before 2022
         profile = case_when(
           conditions_group == "Not grouped" | is.na(childcare_price_year) |
             childcare_price_year == "2022" ~ profile,
           grepl("-", childcare_price_year) ~ paste0(profile, " Childcare prices for some counties are from before 2022 (",
                                                     childcare_price_year, "), adjusted to 2022 dollars."),
           TRUE ~ paste0(profile, " Childcare prices are from ", childcare_price_year,
                         ", adjusted to 2022 dollars.")),
         conditions_group = factor(conditions_group, levels = c(group_levels, "Not grouped"))) |>
  left_join(checklist, by = "state") |>
  arrange(conditions_group, state_name)
write.csv(state_profile, file.path(out_dir, "state_profile_2022.csv"), row.names = FALSE)

# ---- Counties -------------------------------------------------------------------
# Same measures, scaled across counties. Low-reliability income estimates are left out, as in
# the other comparisons with median income. Scores are published with a band because county
# survey estimates have wide margins of error.
index_county  <- read.csv(file.path(out_dir, "index_county_2022.csv"), colClasses = c(GEOID = "character"))
budget_county <- read.csv(file.path(out_dir, "budget_county_2022.csv"), colClasses = c(GEOID = "character"))

counties <- index_county |>
  select(GEOID, county_label, state, reliability, single_mom_kids_under_18E, pov_rate_single_mom) |>
  left_join(select(budget_county, GEOID, budget_share_blended, wage_needed_to_minwage), by = "GEOID")

c_ok <- counties$reliability != "low" & complete.cases(counties[, names(measures)])
ct <- counties[c_ok, ]
ct$smi_score <- round(score_places(ct), 1)

score_county <- counties |>
  left_join(select(ct, GEOID, smi_score), by = "GEOID") |>
  mutate(
    smi_band = band_of(smi_score),
    score_note = case_when(
      !is.na(smi_score)  ~ "",
      reliability == "low" ~ "Not scored: income estimate not reliable enough",
      TRUE ~ "Not scored: a measure is missing (usually no childcare prices)"
    )
  ) |>
  select(GEOID, county_label, state, smi_score, smi_band, score_note,
         budget_share_blended, wage_needed_to_minwage, pov_rate_single_mom)
write.csv(score_county, file.path(out_dir, "score_county_2022.csv"), row.names = FALSE)

# ---- Summary ----------------------------------------------------------------------
message(sprintf("States scored: %d of %d (not scored: %s)", nrow(st), nrow(states),
                paste(states$state[!scored], collapse = ", ")))
message(sprintf("Counties scored: %d of %d, covering %.0f%% of single-mother families",
                nrow(ct), nrow(counties),
                100 * sum(ct$single_mom_kids_under_18E) / sum(counties$single_mom_kids_under_18E, na.rm = TRUE)))
print(as.data.frame(sens_summary), digits = 2)
print(table(state_profile$conditions_group))
