# The Single Mom Index

How well do US counties support single mothers raising children?

The Single Mom Index combines public data on childcare prices, rents, earnings, poverty and state policy to show, county by county, how hard it is for a single mother to support a family. This repository contains the code that downloads the data, cleans it, and calculates the baseline measures.

> **Status:** the 2022 index is complete: childcare, housing, poverty, a basic-needs budget and the wage needed, local minimum wages, state policies, and conditions groups for states and bands for counties. See the [Roadmap](#roadmap) for what has been added.

---

## Baseline measures

All measures are calculated for each US county for 2022.

**Childcare price year.** Childcare prices are the National Database of Childcare Prices (NDCP) figures for 2022. Where a county has no 2022 price, the latest price from 2019–2021 (the same collection cycle) is used, brought up to 2022 dollars with the Bureau of Labor Statistics consumer price index for day care and preschool (annual averages of the months published, via FRED or the BLS public API; BLS left some months blank, as in 2020). In the 2022 data this fills Arkansas (68 counties) and Vermont (14) from 2021, Pennsylvania (67) and Missouri (7) from 2020, Puerto Rico (78 municipios) from 2021, and a few counties in Alaska, Illinois and Wyoming from 2019–2021. The column `childcare_price_year` records the year used for each county, and each state's profile line says when its prices are from before 2022. Indiana and New Mexico have no NDCP prices in any year and remain without a budget. Missouri has prices for only 7 counties in any year, too few to group the state (see "Conditions groups"). Adjusting with a national price index assumes prices in these states rose at the national rate; a state's own market rate survey may differ.

| Measure | Column | Definition |
|---|---|---|
| Infant childcare burden | `childcare_share_center_infant` | Annual price of full-time infant center care as a share of median income for single-mother families with children under 18. `1.0` means 100% of income. |
| Preschool childcare burden | `childcare_share_center_preschool` | Same, for preschool-age center care. |
| Home-based infant care burden | `childcare_share_home_infant` | Same, for infant care in a family childcare home. |
| Minimum-wage hours for infant care | `hours_minwage_infant` | Hours of work per week at the county minimum wage (see below) needed to pay for full-time infant center care. |
| Minimum-wage childcare burden | `childcare_share_minwage_infant` | Annual infant center care as a share of full-time, full-year minimum-wage earnings (40 hours × 52 weeks). |
| Single-mother poverty rate | `pov_rate_single_mom` | Share of single-mother families with related children under 18 below the poverty line. |
| Prevalence | `share_single_mom` | Single-mother families with own children under 18 as a share of all families. |

### Housing measures

| Measure | Column | Definition |
|---|---|---|
| Rent burden | `rent_share_fmr2` | Annual HUD Fair Market Rent for a 2-bedroom unit as a share of median income for single-mother families with children under 18. |
| Rent burden category | `rent_burden_fmr2` | HUD's thresholds: not burdened (30% of income or less), burdened (30–50%), severe (over 50%). |
| Housing wage | `housing_wage_2br` | Hourly wage needed for 2-bedroom Fair Market Rent to take no more than 30% of full-time, full-year earnings (the definition used in the National Low Income Housing Coalition's annual [*Out of Reach*](https://nlihc.org/oor/about) report). |
| Housing wage vs. minimum wage | `housing_wage_to_minwage` | Housing wage divided by the county minimum wage. |
| Minimum-wage hours for rent | `hours_minwage_rent` | Hours of work per week at the county minimum wage needed to pay 2-bedroom Fair Market Rent. |
| Rent burden, ACS rents | `rent_share_acs2` | Same as rent burden, using the ACS median gross rent for 2-bedroom units (what current renters pay) instead of Fair Market Rent. A cross-check. |
| Childcare plus rent | `childcare_rent_share` | Infant center care plus 2-bedroom Fair Market Rent, as a share of single-mother median income. Above `1.0` means the two together cost more than the typical single mother earns. |
| Income left after childcare and rent | `income_left_after_childcare_rent` | Single-mother median income minus both costs, in dollars a year. Negative means a shortfall. |
| Renter share | `renter_share_single_mom` | Share of female-householder households with own children under 18 that rent their home. |

#### Small Area Fair Market Rents

HUD sets one Fair Market Rent for a whole metro area, so every county in a metro area gets the same rent. HUD's Small Area Fair Market Rents are set by ZIP code inside metro areas. The index averages them to each county, weighted by where the county's single-mother renter households live, and calculates the rent measures a second time with that rent:

| Measure | Column | Definition |
|---|---|---|
| 2-bedroom rent, Small Area | `rent_2br_safmr` | The county's Small Area rent where at least 90% of its single-mother renter households live in ZIP codes that have one (metro counties); otherwise its county Fair Market Rent (rural counties). |
| Source of that rent | `rent_source_safmr` | `Small Area FMR` or `county FMR`. |
| Change from county FMR | `rent_change_safmr` | `rent_2br_safmr` divided by the county 2-bedroom Fair Market Rent, minus 1. |
| Rent burden, housing wage, childcare plus rent | `rent_share_safmr2`, `housing_wage_safmr2`, `childcare_rent_share_safmr2` and the other `_safmr2` columns | The measures above, recalculated with `rent_2br_safmr`. |

How a county's Small Area rent is built: a county only uses the Small Area rents HUD set for its own Fair Market Rent area (matched by HUD area code), so non-metro counties keep their county Fair Market Rent. Each ZIP code tabulation area (ZCTA) is split among the counties it crosses by land area, its single-mother renter households (ACS table B25115: renter-occupied, female householder, own children under 18) are split the same way, and the county's rent is the average of its ZIP-code rents weighted by those households. Single mothers who rent face different budgets from renters overall, so the weights follow where they live. Where a county's ZCTAs show no single-mother renters (ACS counts at this level are small and often zero), all renter households (table B25003) are used instead; `safmr_weight` records which. `safmr_coverage` is the share of that weight in ZCTAs that have a Small Area rent, and `safmr_zctas` the number of those ZCTAs. The county Fair Market Rent measures stay the main ones, matching the standard source (the National Low Income Housing Coalition's [*Out of Reach*](https://nlihc.org/oor/about)); the Small Area versions sit beside them as a check. In the state summary, the Small Area rents move rent burden by less than one percentage point in 43 of 52 places (the states, DC and Puerto Rico) and leave the ranking of states largely unchanged. The exception is the District of Columbia, where rent burden falls from 53% to 43% because single mothers there rent mostly in lower-cost neighborhoods: a sign of where they can afford to live, not that rent there is affordable.

The 2-bedroom unit is the standard size for a parent with one or two children under HUD's occupancy guidelines, and the size most affordability studies use. Fair Market Rents for every unit size (`fmr_0` to `fmr_4`, studio to 4 bedrooms) are kept in the output for other comparisons.

Columns ending in `_moe` are 90% margins of error. They are calculated for measures built from ACS estimates; childcare prices are published as medians without margins of error.

### Basic-needs budget

`R/04_build_budget.R` prices a basic-needs budget for **a single mother and one infant** in every county in 2022 and compares it with the county's median single-mother income after taxes and credits. It follows the method of the Economic Policy Institute's [Family Budget Calculator](https://www.epi.org/publication/family-budget-calculator-documentation/), but every input is public 2022 data, and health care is worked out under six coverage scenarios instead of assuming no public help.

| Budget item | Column | How it is priced |
|---|---|---|
| Rent | `annual_rent_fmr2` | HUD 2-bedroom Fair Market Rent (as in the housing measures) |
| Child care | `annual_center_infant` | Full-time infant center care (as in the childcare measures) |
| Food | `food_annual` | USDA Low-Cost Food Plan, June 2022: a woman aged 19–50 plus a 1-year-old (the plan has no younger age), plus 10% for a two-person household, scaled by the local price level for goods (BEA Regional Price Parities: metro area, or the state for counties outside metro areas) |
| Transportation | `transport_annual` | IRS 2022 standards for one car: national ownership cost ($588 a month) plus the operating cost for the county's metro area if the IRS lists it, otherwise its Census region |
| Health care | `health_standard` and five other scenarios | Premiums and out-of-pocket costs for the mother (aged 30) and infant; see below |
| Other necessities | `other_annual` | 32.9% of food plus rent: apparel, personal care, household goods and services, telephone and reading, from the 2022 Consumer Expenditure Survey |
| Taxes and credits | `net_taxes` | Federal and state income tax and the employee share of payroll tax at the median income, net of the EITC, child tax credit and child care credit (NBER TAXSIM via the `usincometaxes` package). Negative when credits exceed taxes. |

| Measure | Column | Definition |
|---|---|---|
| Budget | `budget_standard` | Sum of the budget items, with health care under standard 2022 rules |
| Income after taxes and credits | `income_after_tax` | Median single-mother income minus `net_taxes` |
| Budget share | `budget_share` | Budget divided by income after taxes and credits. Above `1.0` means basic needs cost more than the typical single mother has. |
| Shortfall | `budget_shortfall` | Income after taxes and credits minus the budget, in dollars a year. Negative is a shortfall. |
| What public coverage saves | `public_coverage_saves` | Health care at sticker price minus health care under standard 2022 rules |
| Budget without child care | `budget_no_childcare`, `budget_share_no_childcare`, `budget_shortfall_no_childcare` | The same budget and comparisons without infant care, for mothers whose care is free (a relative, for example) or whose children are past childcare age. Income after taxes and credits drops by the child care credit, which no longer applies. |

**Health care scenarios.** Each is priced at the county's median single-mother income:

| Scenario | Column | Assumes |
|---|---|---|
| Sticker price | `health_sticker` | No public help: the benchmark silver marketplace plan for mother and infant at full price |
| Tax credits only | `health_credits` | Marketplace with the 2022 premium tax credit (American Rescue Plan rates), no Medicaid or CHIP |
| Standard 2022 rules | `health_standard` | Infant on Medicaid or CHIP if under the state's limit; mother on Medicaid if under the state's limit for parents (138% of the poverty line in expansion states), otherwise on the marketplace with a tax credit |
| Postpartum | `health_postpartum` | As standard, but where the state had 12-month postpartum Medicaid in 2022 the mother keeps it up to the state's pregnancy limit |
| Continuous coverage | `health_continuous` | As standard, but a mother covered by Medicaid during pregnancy keeps it all year, as under the pandemic continuous-coverage rule that ran until March 2023 |
| After the larger credits expired | `health_expired` | As standard, but with the tax credit schedule in force from 2026, after the American Rescue Plan rates expired at the end of 2025 ([IRS Rev. Proc. 2025-25](https://www.irs.gov/pub/irs-drop/rp-25-25.pdf)): expected contributions of 2.10% to 9.96% of income and no credit above 400% of the poverty line. Incomes and premiums stay at 2022 levels, so the difference from standard (`expired_credits_cost`) is the policy change alone |

**Which mother the budget describes.** The budget above is for a mother with one infant. The income it is compared with is the median for all single-mother families with children under 18, most of whom have older children; mothers of infants are likely to earn less. The blended budget below describes single mothers as a whole.

`mother_coverage_standard` records the mother's coverage under standard rules. **Coverage gap** (`coverage_gap_standard`): in a state that had not expanded Medicaid, a mother earning above the state's limit for parents but below the poverty line qualifies for neither Medicaid nor a tax credit; her cost is shown as the full premium she would pay to be insured. Premiums are KFF's 2022 state average benchmark for a 40-year-old, scaled to a 30-year-old and an infant with the federal default age curve; out-of-pocket costs are 2022 averages from the Medical Expenditure Panel Survey for women aged 19–44 and children 0–5 with private or public coverage. The `budget_` columns repeat the budget under each scenario. The reference tables behind these measures are documented in [`data/sources/budget/README.md`](data/sources/budget/README.md).

### Blended budget across family types

Most single mothers do not have an infant: in 2022, 18% of single-mother families had children under 6 only, 19% had children both under 6 and 6–17, and 63% had children 6–17 only (ACS table B11003). The blended budget prices each of these family types and averages them, weighting each county by its own mix. The Census counts families, not children, so each type is given the fewest children it can have:

| Family type | Children | Child care | Food | Health care |
|---|---|---|---|---|
| Under 6 only | One child, spread evenly over ages 0–5 | Infant price for ages 0–1, toddler for 2, preschool for 3–5 | USDA cost for children 1–5 (1-year-old cost for age 0) | Medicaid/CHIP limit for infants at age 0 and for ages 1–5 after; premium at the 0–14 age factor; MEPS out-of-pocket for children 0–5 |
| Under 6 and 6–17 | One child in each group | Both of the above | Both, plus 5% for a three-person household | Both; poverty line for a household of three |
| 6–17 only | One child, spread evenly over ages 6–17 | School-age care at ages 6–12 (7 of 12 years), none at 13–17 | USDA cost for children 6–17, boys' and girls' costs averaged from 12 | Medicaid/CHIP limit for ages 6–18; premium averaged over the age curve for 6–17; MEPS out-of-pocket for children 6–17 |

Rent (2-bedroom), transportation and other necessities are priced as in the infant budget. Taxes and credits are calculated for each family type (`taxsim_family()`). Health care covers four scenarios (sticker price, tax credits only, standard 2022 rules, after the larger credits expired); the postpartum and pandemic scenarios are about mothers of infants and stay in the infant budget. Where a county has no school-age childcare price, it is estimated from its preschool price and the state's median ratio of the two (`school_age_imputed`).

| Measure | Column | Definition |
|---|---|---|
| Blended budget | `budget_blended` | Budgets of the three family types, weighted by the county's mix of single-mother families |
| Blended income after taxes and credits | `income_after_tax_blended` | The same weighting of each type's income after taxes and credits |
| Blended budget share | `budget_share_blended` | Weighted average of each type's budget divided by its income after taxes and credits |
| Families short | `share_families_short_blended` | Share of the county's single-mother families in a type whose budget exceeds its income after taxes and credits (at the median income) |
| Health care | `health_blended_standard`, `health_share_blended` | Health care under standard 2022 rules, in dollars and as a share of income after taxes and credits; `health_blended_sticker`, `_credits` and `_expired` for the other scenarios |
| By family type | `budget_<type>`, `budget_share_<type>`, `weight_<type>` | Each type's budget, budget share and weight |

**Limits.** All three types are compared with the same median income, because the ACS does not publish single-mother income by the ages of the children. Families with more children than the minimum for their type face higher costs, so the blended budget is more likely to understate than overstate what single mothers need. School-age childcare prices are the least consistent input: states define "full-time" school-age care differently in the childcare price survey.

### Wage needed to cover the budget

`wage_needed_blended` is the hourly wage, at full-time, full-year work (2,080 hours), at which a single mother's earnings after taxes and credits cover the blended budget, averaged across family types with the county's weights (`wage_needed_<type>` for each type). Health care is recalculated at those earnings, because Medicaid, CHIP and tax credits fall away as income rises; where that makes a raise leave the family worse off for a stretch, the wage needed is the lowest wage from which every higher wage also covers the budget. Taxes (NBER TAXSIM) and health care are calculated for each state and family type on a grid of earnings in $1,000 steps up to $200,000 and interpolated between steps; child care expenses for the tax credit are entered at the 2022 limits ($3,000 for one child, $6,000 for two), which nearly every county's childcare costs exceed. `wage_needed_to_minwage` divides the wage by the county minimum wage. Unlike the budget comparisons above, the wage does not depend on the county's median income, so it is available for low-reliability counties too.

### State policy

Four kinds of state policy shape what a single mother faces beyond prices and wages: paid leave, state tax credits, help with childcare and cash, and whether child support reaches her family while she receives cash aid. `R/05_state_policy.R` puts the 2022 rules beside the state index and budget in `output/state_policy_2022.csv`. These are reference measures. They appear as a checklist beside each state's conditions group and are not scored (see below).

In 2022, 8 states paid family and medical leave benefits, covering a quarter of single-mother families. Twenty-one states kept all the child support collected for families on cash aid; a third of single-mother families live in those states. In 30 of the 45 states with both figures, a family of three lost eligibility for a childcare subsidy before the mother earned enough to cover the basic-needs budget without one.

| Measure | Column | Definition |
|---|---|---|
| Paid family and medical leave | `pfml_2022` | 1 if a state program paid benefits in 2022 for a new child, a family member's illness or her own (8 states including DC) |
| Paid sick days | `paid_sick_2022` | 1 if state law required paid sick days or paid leave for any reason (17 states including DC; many leave out small employers) |
| State EITC | `eitc_2022`, `eitc_pct_families`, `eitc_refundable` | Whether the state had an earned income tax credit for tax year 2022, its size as a percent of the federal credit for families with children, and whether it was refundable (29 states including DC) |
| State child tax credit | `ctc_2022` | Refundable, nonrefundable or none in 2022 (8 refundable, 3 nonrefundable) |
| Childcare subsidy limit | `childcare_limit_monthly_3`, `childcare_limit_annual_3`, `childcare_limit_pct_fpl` | Highest income at which a family of three can first get a childcare subsidy (CCDF), October 1, 2022 |
| Subsidy limit against the wage needed | `childcare_limit_to_wage_needed` | The yearly subsidy limit divided by full-time earnings at the wage needed (`wage_needed_blended` × 2,080). Below 1 means she loses eligibility before she earns enough to pay full price |
| TANF cash aid | `tanf_max_3`, `tanf_max_annual_3`, `tanf_pct_fpl`, `tanf_share_budget` | Largest monthly benefit for a family of three, July 2022, in dollars, as a percent of the poverty line, and for a year as a share of the state's blended budget (from 6% in Alabama to 25% in New Hampshire) |
| Child support pass-through | `cs_passthrough_level`, `cs_kept_one_child` | How much child support collected for a family on TANF reaches her each month without reducing her benefit: none, less than $100, $100 to $150, or all or most |

State summaries in the text are weighted by single-mother families. Sources and caveats for each value are in `data/sources/policy/README.md`.

**Limits.** These describe the rules on the books, not who benefits: leave laws often leave out small employers and new workers, and many families eligible for a childcare subsidy do not get one because funding and waiting lists limit who is served. State EITC and CTC dollars are already counted in the budget through TAXSIM; the columns here show which states have them and how generous they are. The subsidy limit is for a family of three while the blended budget mixes families of two and three; limits for a family of two are lower, so the comparison is more likely to understate than overstate how often eligibility ends first. The subsidy limit is set on countable income, which can differ from earnings. Child support pass-through matters only to families on TANF with support collected for them. City laws (paid sick days in several cities) are not counted. Where TANF or subsidy rules vary within a state, the value is for one area, named in the source table. Puerto Rico appears only in the subsidy limit.

### County minimum wage

The minimum-wage measures use a county minimum wage (`effective_minwage`): the rate in effect on July 1, 2022, including regional state rates and city and county ordinances, averaged over the county's residents. On July 1, 2022, 52 cities and counties had a general minimum wage above their state's (38 of them in California, counting California's large-employer rate of $15.00), and New York and Oregon set different rates for different parts of the state. In those places a minimum-wage worker earned more than the state rate, so measures built on the state rate made childcare and rent look harder to afford than they were.

Each county starts from its state's rate. A regional state rate (New York City and its suburbs, Oregon's Portland metro and nonurban counties) replaces it; a county ordinance (Denver, San Francisco, Montgomery and Howard counties in Maryland) raises it for the whole county. A city ordinance, or a county ordinance for unincorporated areas, raises it for that part of the county, weighted by the part's share of the county's population (Census Bureau population estimates for July 1, 2022). Where several rates apply by employer size, the rate for larger employers is used, as for the state rates.

| Measure | Column | Definition |
|---|---|---|
| County minimum wage | `effective_minwage` | Minimum wage in effect on July 1, 2022, averaged over the county's residents. Used by every minimum-wage measure. |
| State minimum wage | `state_minwage_effective` | The state's own rate (at least the federal $7.25) |
| Share with a local rate | `local_minwage_share` | Share of the county's residents where a local or regional rate above the state's applies |
| Places | `local_minwage_places` | Cities and unincorporated areas with their own rate in the county |

The state table keeps `effective_minwage` as the state's own rate and adds `minwage_county_weighted`, the county minimum wage averaged over single-mother families. California's state rate is now $15.00, the rate for employers with 26 or more workers; the FRED series used before gives $14.00, the rate for smaller employers.

**Limits.** Minimum wages apply where people work, not where they live, and many people commute across city lines, so a population average approximates the rate a county's workers face. Smaller employers in some cities could pay less. Cook County's ordinance is counted for unincorporated areas only, because most suburbs opted out. Oregon's Portland metro rate is applied to all of Multnomah, Washington and Clackamas counties, though it covers only the area inside the urban growth boundary. Rates, choices and sources for each place are in `data/sources/minwage/README.md`.

### Conditions groups

**Finding.** In 2022, conditions for single mothers were consistently easier than in most states in Alaska, Delaware, Maryland, Nebraska and Rhode Island, and consistently harder in Alabama, Kentucky, Louisiana, South Carolina and Texas. Nearly half the states (21) are mixed: they do well on one measure and poorly on another, so where they stand depends on which measure counts most. In every state, the basic-needs budget is more than the typical single mother's income after taxes and credits, so "easier" means easier than elsewhere, not easy.

Each state is placed in one of five **conditions groups**, built from three measures:

| Measure | Column | What it captures |
|---|---|---|
| Cost | `budget_share_blended` | The basic-needs budget against single mothers' median income after taxes and credits |
| Pay | `wage_needed_to_minwage` | The hourly wage needed to cover the budget, against the minimum wage |
| Poverty | `pov_rate_single_mom` | Share of single-mother families below the poverty line |

The three are only loosely related (rank correlations from −0.15 to 0.07 across states), so each adds something the others do not. Childcare plus rent is left out because both are already in the budget.

**How groups are set.** `R/06_build_score.R` scales each measure from 0 to 100 among the states (between the 5th and 95th percentiles, so that one unusual place does not compress the rest) and averages the three with equal weight, because there is no evidence that one matters more to a single mother than the others. That score is then recalculated eight other ways: each measure weighted double, each measure dropped, no clipping, and percentile ranks. A state's group depends on where its rank falls across all nine versions:

| Group | Rule | States |
|---|---|---|
| Consistently easier than most states | Top third in every version | AK, DE, MN, NE, RI |
| Leans easier than most states | Top half in every version | AZ, CT, MD, ME, ND, SD, VA, VT |
| Mixed | Crosses the middle | 23 states, from Arkansas to Wyoming |
| Leans harder than most states | Bottom half in every version | DC, MS, NC, NY, OK, WV |
| Consistently harder than most states | Bottom third in every version | AL, KY, LA, PA, SC, TX |
| Not grouped | No basic-needs budget, or childcare prices for too few families | IN, MO, NM, PR |

**Easier is not easy.** Groups compare states with each other. Even in the five consistently easier states, the basic-needs budget is 117% to 128% of the typical single mother's income after taxes and credits, so a single mother there with the typical income still falls short of it. The labels say "than most states", and the profile line of every easier state opens by saying the budget is still more than the typical single mother's income after taxes and credits.

**Why groups and not a score.** The score is not robust enough to post. Doubling one weight or changing the scaling keeps ranks close (rank correlations of 0.93 to 0.99), but dropping a measure changes them more (0.77 to 0.82), and the middle state's rank spans 14 places across the versions. Fixed bands on the score were no steadier: only 2 of 48 states stay in the same 20-point band in every version. The score, ranks and each version's results are kept in the data files for researchers, not shown as a headline figure.

**Profile line.** Each state has a line, opening for easier states with the reminder that the budget still exceeds the typical single mother's income, saying where it stands on each measure: better than most states (top third), worse than most (bottom third) or near the middle, with the value. For mixed states, this line matters more than the group. New Hampshire and Ohio, for example, both sit in the middle for opposite reasons: New Hampshire has the lowest single-mother poverty rate, but covering the budget takes 4.4 times its $7.25 minimum wage; Ohio's minimum wage goes further, but 39% of single-mother families are poor.

**Policy checklist.** Beside the group, each state lists seven 2022 facts from the state policy measures: paid family leave, paid sick days, state EITC, state child tax credit, whether the childcare subsidy limit reaches the wage needed, the TANF maximum as a share of the poverty line, and child support passed through. They are shown side by side and **never added up, weighted or grouped**: the index describes conditions and records policies, but does not grade states' policy choices. Tax credit dollars and the minimum wage already reach the cost and pay measures.

**Counties** get the same score, scaled across counties, published as one of five relative bands: much harder than most (score below 20), harder than most (20 to 39), near the middle (40 to 59), easier than most (60 to 79) and much easier than most (80 and above). 2,114 of 3,222 counties are placed, covering 93% of single-mother families; 815 are left out because their income estimate is not reliable enough, and 293 because a measure is missing, usually childcare prices. Counties are compared with counties, not with states.

| Output | Contents |
|---|---|
| `output/state_profile_2022.csv` | The published view: group, profile line, the three measures and the policy checklist (no score) |
| `output/score_state_2022.csv` | Score, rank, scaled measures, group and rank range for each state (for researchers) |
| `output/score_county_2022.csv` | Score and band for each county, or the reason it is not placed |
| `output/score_sensitivity_2022.csv` | Each state's rank under each of the eight alternatives |

**Limits.** Easier means easier than most states, not easy: in every state with a budget, it is more than single mothers' median income after taxes and credits. Four places are not grouped, and their policy checklists are still published: Indiana and New Mexico have no childcare prices in any year; Puerto Rico has childcare prices (2021) but no basic-needs budget, because the budget's health and tax costs are not modeled there; and Missouri has prices for only 7 of its 115 counties, home to 58% of its single-mother families. A state is grouped only when childcare prices cover at least 75% of its single-mother families (`childcare_family_coverage`); every grouped state is at 84% or more. Arkansas, Pennsylvania and Vermont are grouped on childcare prices from 2020 or 2021, adjusted to 2022 dollars, and their profile lines say so. Groups compare states with each other in 2022. They describe differences between places, not their causes, and a state's group is not evidence that its policies made conditions easier or harder. The pay measure rises where the minimum wage is low, so it reflects that state choice as well as costs. Poverty is measured against the federal poverty line, which is the same everywhere, including Puerto Rico, though prices are not.

### Reliability

Many counties have few single-mother families, so their estimates are noisy. Each county gets a `reliability` flag based on the coefficient of variation (CV = (MOE ÷ 1.645) ÷ estimate) of the income and poverty estimates. Dividing the 90% margin of error by 1.645 gives the standard error; dividing by the estimate makes it relative to the estimate's size.

Because a CV divides by the estimate, a small poverty rate gets a large CV even when its margin of error is small. The poverty-rate CV therefore divides by the rate or 10%, whichever is larger. For rates under 10%, this works like a cap on the margin of error itself: about 2.5 percentage points for `high` and 6.6 points for `medium`. It also keeps counties with a 0% poverty rate from getting an undefined CV.

| Flag | Rule |
|---|---|
| `high` | CV of 15% or less for both income and poverty rate |
| `medium` | CV above 15% and up to 40% for either |
| `low` | CV above 40% for either, income missing, no margin of error published, or fewer than 50 single-mother families with children |

The ACS reports medians it cannot estimate within its range as codes rather than values: an income of 2,499 means "below $2,500" and 250,001 means "$250,000 or more". These are treated as missing (the code is kept in `income_code`), so those counties are rated `low`.

Summaries and maps should treat `low` counties with caution (for example, hatch or gray them out). State summaries exclude them.

---

## Data sources

| Data | Source | Years | Geography |
|---|---|---|---|
| Childcare prices | US Department of Labor, Women's Bureau, [National Database of Childcare Prices](https://www.dol.gov/agencies/wb/topics/childcare) | 2008–2022 (2022 used; latest of 2019–2021 where a county has no 2022 price) | County |
| Childcare price index | Bureau of Labor Statistics, CPI-U day care and preschool (`CUUR0000SEEB03`), via [FRED](https://fred.stlouisfed.org), or the broader tuition, other school fees and childcare index (`CUUR0000SEEB`); otherwise from the [BLS public API](https://www.bls.gov/developers/) | 2019–2022 annual averages | National |
| Single-mother families (B11003) | US Census Bureau, American Community Survey, via [tidycensus](https://walker-data.com/tidycensus/) | 2018–2022 5-year | County |
| Poverty status of families (B17010) | American Community Survey | 2018–2022 5-year | County |
| Median family income by family type (B19126) | American Community Survey | 2018–2022 5-year | County |
| County boundaries | US Census Bureau cartographic boundary files, via tidycensus | 2022 | County |
| Fair Market Rents | US Department of Housing and Urban Development, [FY2022 Fair Market Rents](https://www.huduser.gov/portal/datasets/fmr.html), county-level file (revised April 2022) | FY2022 (October 2021 to September 2022) | County; towns in New England |
| Small Area Fair Market Rents | HUD, [FY2022 Small Area Fair Market Rents](https://www.huduser.gov/portal/datasets/fmr.html) | FY2022 | ZIP code, metro areas only |
| ZCTA-to-county relationship | US Census Bureau, [2020 relationship files](https://www.census.gov/geographies/reference-files/time-series/geo/relationship-files.html) | 2020 | ZCTA and county |
| Single-mother renter households (B25115) and all renter households (B25003) | American Community Survey | 2018–2022 5-year | ZCTA |
| Median gross rent by bedrooms (B25031, B25064) | American Community Survey | 2018–2022 5-year | County |
| Tenure by household type (B25115) | American Community Survey | 2018–2022 5-year | County |
| Housing wage definition | National Low Income Housing Coalition, [*Out of Reach*](https://nlihc.org/oor/about) (annual), which calculates the housing wage from the same HUD Fair Market Rents | Annual | State, metro area and county |
| Food costs | US Department of Agriculture, [Low-Cost Food Plan](https://www.fna.usda.gov/research/cnpp/usda-food-plans/cost-food-monthly-reports) | June 2022 | National |
| Price levels (goods) | US Bureau of Economic Analysis, [Regional Price Parities](https://apps.bea.gov/regional/downloadzip.cfm) | 2022 | Metro area and state |
| Metro area definitions | Office of Management and Budget, [delineation files](https://www.census.gov/geographies/reference-files/time-series/demo/metro-micro/delineation-files.html) | July 2023 | County |
| Transportation costs | IRS Collection Financial Standards, [local transportation standards](https://www.justice.gov/ust/eo/bapcpa/20220515/bci_data/IRS_Trans_Exp_Stds_SO.htm) | 2022 | Census region and selected metro areas |
| Medicaid and CHIP limits, Medicaid expansion | [KFF](https://www.kff.org/medicaid/state-indicator/medicaid-income-eligibility-limits-for-parents/) and [MACPAC](https://www.macpac.gov/wp-content/uploads/2022/12/EXHIBIT-35.-Medicaid-and-CHIP-Income-Eligibility-Levels-Children-and-Pregnant-Women.pdf) | 2022 | State |
| Marketplace benchmark premiums | [KFF](https://www.kff.org/affordable-care-act/state-indicator/marketplace-average-benchmark-premiums/) | 2022 | State |
| Out-of-pocket health spending | Agency for Healthcare Research and Quality, [Medical Expenditure Panel Survey](https://meps.ahrq.gov/mepsweb/data_stats/download_data_files_detail.jsp?cboPufNumber=HC-243) (HC-243) | 2022 | National |
| Other necessities | Bureau of Labor Statistics, [Consumer Expenditure Survey](https://www.bls.gov/cex/tables/calendar-year/mean-item-share-average-standard-error/cu-income-quintiles-before-taxes-2022.pdf) | 2022 | National |
| Taxes and credits | National Bureau of Economic Research, [TAXSIM](https://taxsim.nber.org/), via [`usincometaxes`](https://cran.r-project.org/package=usincometaxes) | Tax year 2022 | State |
| Paid family and medical leave | [National Partnership for Women & Families](https://nationalpartnership.org/wp-content/uploads/2023/02/state-paid-family-leave-laws.pdf) | 2022 | State |
| Paid sick days | [Mercer, state accrued paid leave mandates](https://www.mercer.com/assets/migrated-assets/blogs/law-and-policy/2022/08/gl-2022-paid-sick-leave-mandates-continue-to-expand-at-state-level.pdf) | April 2022 | State |
| State EITC | [Tax Policy Center](https://www.taxpolicycenter.org/statistics/state-eitc-percentage-federal-eitc) | Tax year 2022 | State |
| State child tax credits | [Economic Security Project](https://economicsecurityproject.org/wp-content/uploads/Overview-of-State-Child-Tax-Credits-1.pdf) | November 2022 | State |
| Childcare subsidy income limits | Urban Institute for HHS, [CCDF Policies Database Book of Tables](https://ccdf.urban.org/sites/default/files/CCDF%20Policies%20Database%202022%20Book%20of%20Tables%20(final).pdf), Table 14 | October 1, 2022 | State |
| TANF maximum benefits | [Center on Budget and Policy Priorities](https://www.cbpp.org/research/family-income-support/tanf-benefits-remain-low-despite-recent-increases-in-some-states) | July 2022 | State |
| Child support pass-through | [Center on Budget and Policy Priorities](https://www.cbpp.org/research/income-security/state-child-support-pass-through-and-distribution-policies), set to 2022 with state effective dates | 2022 | State |
| State minimum wage | US Department of Labor, via [FRED](https://fred.stlouisfed.org/series/STTMINWGFG) (series `STTMINWG` + state code); California from [California DIR](https://www.dir.ca.gov/IWC/MW-2022.pdf) | 2022 | State |
| Local and regional minimum wages | [UC Berkeley Labor Center](https://laborcenter.berkeley.edu/california-city-and-county-minimum-wage-rates-archive/), [Economic Policy Institute](https://www.epi.org/chart/local-minimum-wage-increases-2022/), and city, county and state labor agencies (listed in `data/sources/minwage/`) | July 1, 2022 | City, county, region |
| City and county populations | US Census Bureau, [subcounty population estimates](https://www.census.gov/data/datasets/time-series/demo/popest/2020s-total-cities-and-towns.html) (SUB-EST2022) | July 1, 2022 | Place by county |

The 2022 study year lines up the most recent childcare price data with the 2018–2022 ACS 5-year estimates. ACS income figures are in 2022 inflation-adjusted dollars.

### ACS variables used

| Name in code | ACS variable | Description |
|---|---|---|
| `families_total` | B11003_001 | All families |
| `single_mom_families` | B11003_015 | Female householder, no spouse present |
| `single_mom_kids_under_18` | B11003_016 | …with own children under 18 |
| `single_mom_kids_under_6_only` | B11003_017 | …under 6 only |
| `single_mom_kids_under_6_and_6_17` | B11003_018 | …under 6 and 6 to 17 |
| `single_mom_kids_6_17_only` | B11003_019 | …6 to 17 only |
| `single_mom_no_kids_under_18` | B11003_020 | …no own children under 18 |
| `pov_below_single_mom…` | B17010_016 to _021 | Single-mother families below poverty, by age of related children |
| `pov_above_single_mom…` | B17010_036 to _041 | Single-mother families at or above poverty, by age of related children |
| `med_income_single_mom` | B19126_009 | Median family income, female householder, no spouse present |
| `med_income_single_mom_kids_under_18` | B19126_010 | …with own children under 18 |
| `med_income_single_mom_no_kids_under_18` | B19126_011 | …no own children under 18 |
| `median_rent_all` | B25064_001 | Median gross rent, all renter-occupied units |
| `median_rent_2br` | B25031_004 | Median gross rent, 2 bedrooms |
| `median_rent_3br` | B25031_005 | Median gross rent, 3 bedrooms |
| `owner_single_mom_kids` | B25115_012 | Owner occupied, female householder (no spouse present) with own children under 18 |
| `renter_single_mom_kids` | B25115_025 | Renter occupied, female householder (no spouse present) with own children under 18 |

Gross rent is contract rent plus utilities and fuels paid by the renter.

---

## Repository structure

```
single_mom_index/
├── README.md
├── R/
│   ├── 01_download.R        # downloads raw data (skips anything already saved)
│   ├── 02_clean.R           # cleans names, builds join keys, saves tidy tables
│   ├── utils_ndcp_names.R   # helper: renames childcare price variables
│   ├── utils_housing.R      # helpers: cleans HUD Fair Market Rents and Small Area rents, calculates housing measures
│   ├── utils_connecticut.R  # helpers: links Connecticut's old counties to its 2022 planning regions
│   ├── utils_budget.R       # helpers: prices, food, health care scenarios, taxes for the budget
│   ├── utils_minwage.R      # helpers: county minimum wage from state, regional and local rates
│   ├── 03_build_index.R     # joins sources, calculates measures, saves outputs
│   ├── 04_build_budget.R    # basic-needs budget for a single mother and one infant
│   ├── 05_state_policy.R    # state policy measures beside the state index and budget
│   └── 06_build_score.R     # conditions groups, profiles and policy checklist; county bands
├── data/
│   ├── raw/                 # untouched downloads (not tracked in git)
│   ├── processed/           # cleaned tables (not tracked in git)
│   └── sources/             # reference tables entered by hand, with their sources (tracked)
│       ├── budget/          #   for the basic-needs budget
│       ├── minwage/         #   local and regional minimum wages, 2022
│       └── policy/          #   state policy, 2022
└── output/                  # county and state tables are tracked
    ├── index_county_2022.csv
    ├── index_state_2022.csv
    ├── budget_county_2022.csv
    ├── budget_state_2022.csv
    ├── state_policy_2022.csv
    ├── state_profile_2022.csv
    ├── score_state_2022.csv
    ├── score_county_2022.csv
    ├── score_sensitivity_2022.csv
    └── index_county_2022.gpkg   # county shapes + all measures, for QGIS (created by the scripts; not tracked)
```

The `data/` folder is created by the scripts if it doesn't exist; `output/` comes with the repository and is overwritten when you rerun them.

---

## How to reproduce

### 1. Requirements

- R 4.1 or later (the scripts use the native pipe `|>` and `\(x)` function shorthand)
- These packages:

```r
install.packages(c(
  "dplyr", "tidyr", "purrr", "stringr", "tibble",
  "readxl", "here", "sf",
  "tidycensus", "fredr",
  "haven", "usincometaxes"   # for the basic-needs budget
))
```

`sf` relies on system geospatial libraries. On macOS and Windows, the CRAN binary includes them. On Linux, see the [sf installation notes](https://r-spatial.github.io/sf/#installing).

### 2. API keys (free, one-time setup)

Two sources need a free API key. Keys are stored in your personal `.Renviron` file, never in the code.

**Census API** — request a key at [api.census.gov/data/key_signup.html](https://api.census.gov/data/key_signup.html), click the activation link in the email, then run once:

```r
tidycensus::census_api_key("YOUR_CENSUS_KEY", install = TRUE)
```

**FRED API** — request a key at [fred.stlouisfed.org](https://fred.stlouisfed.org/docs/api/api_key.html), then add this line to `~/.Renviron` (open it with `usethis::edit_r_environ()` or any text editor):

```
FRED_API_KEY=YOUR_FRED_KEY
```

Restart R afterward (or run `readRenviron("~/.Renviron")`) so the keys load.

### 3. Run the scripts in order

Open the project folder as your working directory (in VS Code: File → Open Folder; in RStudio: open the folder as a project). Paths are built with the [`here`](https://here.r-lib.org/) package, which finds the project root through the `.git` folder or a `.here` file. If `here::here()` doesn't print the project folder, run `here::set_here()` from inside it once.

```r
source("R/01_download.R")      # a few minutes; county shapes are the largest download
source("R/02_clean.R")
source("R/03_build_index.R")
source("R/04_build_budget.R")   # needs an internet connection: taxes are calculated on NBER's TAXSIM server
source("R/05_state_policy.R")   # no download; reads the state outputs and data/sources/policy/
source("R/06_build_score.R")    # no download; reads the outputs above
```

Each download is saved to `data/raw/` and skipped on later runs. Delete a file there to download it fresh.

### 4. Outputs

The 2022 county and state tables are included in `output/`, so you can use them without running the scripts. Running the scripts rebuilds them, along with the GeoPackage of county shapes, which is not stored in the repository because of its size.

| File | Contents |
|---|---|
| `output/index_county_2022.csv` | One row per county, all measures, margins of error and reliability flag |
| `output/index_state_2022.csv` | State summary, excluding low-reliability counties; county values weighted by number of single-mother families |
| `output/index_county_2022.gpkg` | The county table with boundaries, ready to open in QGIS or other GIS software |
| `output/budget_county_2022.csv` | One row per county: budget items, health care under each scenario, taxes and credits, budget share and shortfall, for the infant budget and the blended budget |
| `output/budget_state_2022.csv` | State summary of the budget, excluding low-reliability counties; county values weighted by number of single-mother families |
| `output/state_profile_2022.csv` | One row per state: conditions group, profile line, the three measures and the 2022 policy checklist |
| `output/score_state_2022.csv`, `score_county_2022.csv`, `score_sensitivity_2022.csv` | The underlying score for states and counties (kept for researchers, not posted), county bands, and each state's rank under alternative weights and scaling |
| `output/state_policy_2022.csv` | One row per state, DC and Puerto Rico: 2022 state policies on paid leave, tax credits, childcare subsidies, TANF and child support, with the subsidy limit compared with the wage needed |
| `data/processed/ndcp_name_map.csv` | Original and cleaned names of every childcare price variable |
| `data/processed/fmr_fy2022.rds` | Fair Market Rents, one row per county (`fmr_rows` above 1 marks New England towns combined) |
| `data/processed/safmr_fy2022_county.rds` | Small Area Fair Market Rents averaged to counties, with `safmr_coverage` |

---

## Known issues

- **Connecticut.** In 2022 the Census Bureau replaced Connecticut's eight counties with nine planning regions, which the 2018–2022 ACS uses. The childcare prices and HUD's Fair Market Rents still use the old counties. Towns kept their census codes through the change, so `utils_connecticut.R` links each town to its old county (2017–2021 ACS) and its planning region (2018–2022 ACS). Fair Market Rents, which HUD sets by town, are assigned to planning regions directly. Childcare prices are moved from old counties to planning regions, weighting each old county by the 2022 population of its towns in that region. Where the childcare data has no 2022 prices for Connecticut, the measures stay blank. The crosswalk is saved as `data/processed/ct_town_crosswalk.rds`.
- **Alaska.** The Valdez-Cordova Census Area was split into Chugach and Copper River in 2019. If the Fair Market Rent file still uses the old area, both new areas get its rent.
- **Childcare price coverage.** Some counties have no childcare price data, and some state-reported prices are estimated. See the NDCP technical guide for how prices were collected and imputed.
- **Childcare prices are medians.** The burden measures describe a typical price against a typical income. Many families pay less through relatives, subsidies or informal care.
- **Fair Market Rents are not what families pay.** They are HUD's estimate of the 40th percentile gross rent for a standard-quality unit that a mover would find, used to set housing voucher payments. Current tenants may pay less, and many single mothers live with relatives or share housing. `rent_share_acs2` (median rent current renters pay) is included as a check.
- **Fair Market Rents cover metro areas, not single counties.** All counties in a metropolitan area share one Fair Market Rent. The `_safmr2` measures use HUD's Small Area Fair Market Rents to give each metro county its own rent, but differences within a county still average out.
- **ZIP codes are not ZCTAs.** Small Area rents are set for ZIP codes and matched to Census ZIP code tabulation areas by their 5-digit code; ZIP codes for PO boxes or single buildings have no ZCTA and drop out. Households in a ZCTA that crosses a county line are split by land area, which assumes they are spread evenly. ACS counts of single-mother renters by ZCTA have wide margins of error, so the weights are approximate. A ZIP code that HUD lists under two areas takes the rent of the county's own area.
- **New England towns.** In Connecticut, Maine, Massachusetts, New Hampshire, Rhode Island and Vermont, HUD sets Fair Market Rents for towns. They are combined into a county value, weighted by each town's 2017 population.
- **Income and rent cover different households.** ACS rents describe all renters in a county, not only single mothers; the income is for single-mother families with children under 18.
- **The budgets assume one way of living.** Renting a 2-bedroom home, paying for center care, owning one car and buying her own health coverage if she has no Medicaid. Families with more children than the blended budget assumes, relatives' help, employer coverage or no car face different costs.
- **Budget items come from different geographies.** Rent and child care are county figures; food prices are metro-area or state figures; transportation uses metro-area or regional standards; health premiums and out-of-pocket costs are state and national averages. Puerto Rico has no food price level, IRS standard or marketplace, so its budget is blank.
- **Health care at the median.** Coverage depends on income, so the scenarios describe the typical single mother in each county. A county can show no coverage gap while its poorer mothers fall into it. Some states have their own premium age curves or community rating (New York and Vermont), and New York and Minnesota run Basic Health Programs with lower premiums than the marketplace; the budget uses the federal default age curve and marketplace rules everywhere. The coverage-gap cost is the full premium she would need to pay to be insured; many mothers in the gap go uninsured instead.
- **One earner, full-time all year.** The wage needed assumes the mother works 2,080 hours a year and has no other income, such as child support or SNAP, which the budget does not count either.
- **Local minimum wages are averaged by where people live.** See the limits under County minimum wage.
- **Download blocks.** Government sites occasionally block scripted downloads. If `01_download.R` fails on the childcare file, download it in a browser from the DOL page linked above and save it as `data/raw/ndcp_2008_2022.xlsx`; the script will use your copy. The same applies to the HUD file: save `FY22_FMRs_revised.xlsx` as `data/raw/hud_fmr_fy2022.xlsx`, and the FY2022 Small Area file as `data/raw/hud_safmr_fy2022.xlsx`.

---

## Roadmap

- ~~Housing: HUD Fair Market Rents as a share of single-mother income~~ (added)
- ~~Housing: Small Area Fair Market Rents~~ (added as a check beside the county measures)
- ~~Cost of living: a basic-needs budget for a single mother and one infant~~ (added, with six health care scenarios)
- ~~Cost of living: a budget blended across family types for each county~~ (added, weighted by the ACS counts of single-mother families with children under 6 only, 6 to 17 only, and both)
- ~~Cost of living: the wage needed to cover the budget~~ (added)
- ~~State policy: paid leave, state tax credits, childcare subsidies and cash aid, child support pass-through~~ (added as 2022 measures; Medicaid expansion and tax credit dollars are in the budget)
- ~~Local minimum wages~~ (added: city, county and regional rates for July 1, 2022, averaged over each county's residents)
- ~~A combined 0 to 100 index score with published weights and a sensitivity analysis~~ (built and tested; the score was not robust enough to post, so states are published in five conditions groups set by the sensitivity analysis, with a profile line, and counties in five relative bands; the score stays in the data files)
- ~~State policy in the index~~ (published as a checklist of 2022 facts beside each state's group, not scored or totaled)
- ~~Childcare prices for states missing 2022 data~~ (latest 2019–2021 price, adjusted to 2022 dollars; Arkansas, Pennsylvania and Vermont now grouped; Missouri not grouped, with prices for only 7 counties)
- Childcare prices for Indiana and New Mexico, which have no NDCP data: possible sources are each state's own market rate survey or cost study

---

## About

Created by **Kofi Forkuo-Sekyere**, a quantitative social researcher trained in economics and public policy.

Questions or corrections are welcome; please open an issue.

### License

Code: MIT License (see `LICENSE`). Underlying data belongs to its original publishers; see each source's terms.
