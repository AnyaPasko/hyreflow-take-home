-- Which runs were free repeats served from the 15-minute cache.
--
-- DATA.md: "If a workspace repeats an identical request within 15 minutes of the
-- last time we actually ran it, we return that result for free and make no provider
-- calls. Free repeats don't restart the 15 minutes."
--
-- The data doesn't label free runs, so we replay the rule: walk each fingerprint's
-- runs in time order, remembering when the last REAL run was submitted (the anchor).
-- A run within 15 minutes of the anchor is free and does not move the anchor.
-- Checked against the provider call logs by assert_free_repeats_match_runs_without_calls.
with recursive ordered_runs as (
    select
        run_id,
        fingerprint,
        created_at,
        row_number() over (partition by fingerprint order by created_at, run_id) as run_number
    from {{ ref('stg_enrich_runs') }}
),

walk as (
    select
        fingerprint,
        run_number,
        run_id,
        created_at  as anchor_at,
        false       as is_free_repeat
    from ordered_runs
    where run_number = 1

    union all

    select
        next_run.fingerprint,
        next_run.run_number,
        next_run.run_id,
        case
            when next_run.created_at <= walk.anchor_at + interval '15 minutes' then walk.anchor_at
            else next_run.created_at
        end,
        next_run.created_at <= walk.anchor_at + interval '15 minutes'
    from walk
    join ordered_runs as next_run
        on next_run.fingerprint = walk.fingerprint
       and next_run.run_number = walk.run_number + 1
)

select
    run_id,
    is_free_repeat,
    anchor_at as last_real_run_at
from walk
