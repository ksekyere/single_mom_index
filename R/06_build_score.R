# 06_build_score.R
# Single Mom Index conditions score, 2022: one 0-100 number for how hard the conditions a
# single mother faces are, for states and counties. Higher means easier conditions.
# Reads only committed outputs (no download or API key). Run after 05_state_policy.R.
#
# Three measures, equal weight, each covering something the others do not:
#   budget_share_blended    basic-needs budget as a share of single mothers' median income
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
# Outputs
#   output/score_state_2022.csv       score, rank and the three scaled measures, by state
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

band_labels <- c("Hardest", "Harder", "Middle", "Easier", "Easiest")
band_of <- function(score) cut(score, breaks = c(-Inf, 20, 40, 60, 80, Inf), right = FALSE,
                               labels = band_labels)

# ---- States -------------------------------------------------------------------
index_state  <- read.csv(file.path(out_dir, "index_state_2022.csv"))
budget_state <- read.csv(file.path(out_dir, "budget_state_2022.csv"))

states <- index_state |>
  select(state, state_name, single_mom_families, pov_rate_single_mom) |>
  left_join(select(budget_state, state, budget_share_blended, wage_needed_to_minwage), by = "state")

scored <- complete.cases(states[, names(measures)])
st <- states[scored, ]
for (m in names(measures)) st[[paste0("scaled_", measures[[m]])]] <- round(scale_measure(st[[m]]), 1)
st$smi_score <- round(score_places(st), 1)
st$smi_rank  <- rank(-st$smi_score, ties.method = "min")   # 1 = easiest conditions

score_state <- states |>
  left_join(select(st, state, starts_with("scaled_"), smi_score, smi_rank), by = "state") |>
  mutate(score_note = if_else(is.na(smi_score),
                              "Not scored: no childcare prices for the state, so no budget", "")) |>
  arrange(smi_rank)
write.csv(score_state, file.path(out_dir, "score_state_2022.csv"), row.names = FALSE)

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
