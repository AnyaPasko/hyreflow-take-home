-- A run is a free repeat (by the replayed 15-minute rule) if and only if it made no
-- provider calls. Checks our cache logic against the provider call logs, and would
-- catch the cache breaking (free runs making calls) in future data.
select runs.run_id, runs.is_free_repeat, runs.provider_calls
from {{ ref('fct_enrich_runs') }} as runs
where runs.is_free_repeat <> (runs.provider_calls = 0)
