# Single Mom Index: working rules

Read this before working in the repository. It records the project's purpose and the rules that have built up over its life, so anyone joining, people or Claude sessions, works from the same ground.

## Intention

The Single Mom Index measures how well each state and county supports single mothers and their children: what it costs to raise a family, what single mothers earn, and what policies help or fail them. Its readers are researchers and policymakers, and single mothers themselves. The project is not concerned with earning income; its aim is to provide value to those readers.

Before adding a measure, chart, page or feature, check it against these questions:

1. **Does it help?** It should help a single mother understand or act on her situation, or help someone who serves her or sets policy for her. Interesting but unusable is not enough.
2. **Is it accurate?** Every figure comes from a named, public source, checked against that source. A reader who catches one wrong fact stops trusting the rest, so verify before building, not after.
3. **Is it honest about what it shows?** State the limits next to the finding: who the numbers describe, what they leave out, and when a pattern is a difference between places rather than a cause.
4. **Could it cause harm?** Consider safety, privacy and stigma, especially for mothers in danger (see "Safety" below).
5. **Can she read it?** Plain language, short sentences, no jargon without an explanation.

If a change fails one of these, raise it before building rather than working around it.

## Data and sources

- Every number published cites its source, with the year and geography. Where a published method is used (for example the NLIHC *Out of Reach* housing wage, or the EPI Family Budget Calculator), cite it.
- Prefer official public data. When a source is thin, mixed or comes from an interested party (a platform's own study), say so and weigh outside research more heavily.
- Present associations as associations. Do not imply that one measure causes another without evidence that it does.
- Do not report a figure in a way that is easy to misread. Example: the share of families in a family type whose budget exceeds income at the *median* income is not the share of single mothers who cannot cover basic needs, so it is not published as that.
- Keep caveats that change how a number reads next to the number: the poverty line is the same in Puerto Rico as in the states though prices there are lower; the blended budget uses the fewest children each family type can have; school-age childcare prices are the least consistent input.
- Include Puerto Rico wherever the data allows, and say so where it does not.

### Standing method choices

- Rent: the county HUD 2-bedroom Fair Market Rent is the headline rent. Small Area Fair Market Rents are only a check and do not change the figures or visuals.
- The housing wage follows and cites NLIHC *Out of Reach*.
- The basic-needs budget follows the EPI Family Budget Calculator method with public 2022 data. The infant budget stays as published; the blended budget and the wage needed sit beside it.
- Weight state summaries by single-mother families, and leave out low-reliability county estimates from comparisons with median income.

## Safety

The coming domestic violence work needs extra care.

- Never publish shelter locations or anything that could identify one.
- Report shelter or bed counts by state or multi-county region, not by county, and suppress very small counts (show "fewer than 3").
- Point readers to screened routes to help, such as the National Domestic Violence Hotline (1-800-799-7233, or text START to 88788).
- Pages on domestic violence should have a quick-exit button.

## Code and repository

- R scripts live in `R/`, named with underscores and a capital `.R` (`04_build_budget.R`, `utils_budget.R`).
- Run order: `01_download.R`, `02_clean.R`, `03_build_index.R`, `04_build_budget.R`, `05_state_policy.R`, `06_build_score.R`. Paths use `here()`.
- API keys (Census, FRED) live only in `~/.Renviron`. No keys, tokens or credentials in the repository, in any file or commit. `R/keys.r` and `R/scratch.r` are ignored and stay that way.
- `data/raw/` and `data/processed/` are not committed; the scripts recreate them. Hand-entered reference tables in `data/sources/` are committed, each documented in its folder's README with a source link.
- Files in `output/` are committed so readers can use the results without running the pipeline.
- The pipeline is run on the maintainer's Mac: it downloads data and calls NBER's TAXSIM server, which a cloud session cannot reach. Test new code on the committed outputs or with placeholder inputs, and say what was and was not tested.
- Update `README.md` with every change in method: what was added, how it is calculated, its sources and its limits, and check off the roadmap item.

## Workflow

- Changes go through a branch and a pull request. Group related changes into one pull request per piece of work; small fixes can ride along.
- The maintainer reviews and merges. Do not merge, force-push or rewrite history without being asked.
- Commit messages and pull request descriptions say what changed and why, in plain language.
- The portfolio site (`ksekyere/ksekyere.github.io`) presents the index's results. Figures there come from this repository's committed outputs; note the commit they come from.

## Style

- Plain language, as for a general reader. Define a term the first time it appears.
- Lead with the finding, then the caveat that changes how it reads.
- Charts: one message per chart, titled with that message; label values directly; keep a consistent color for the same thing across charts.
