-- For every run with a result, queue + processing = time to result, and nothing is negative.
select run_id
from {{ ref('fct_enrich_runs') }}
where time_to_result_seconds is not null
  and (abs(time_to_result_seconds - (queue_seconds + processing_seconds)) > 0.001
       or queue_seconds < 0
       or processing_seconds < 0)
