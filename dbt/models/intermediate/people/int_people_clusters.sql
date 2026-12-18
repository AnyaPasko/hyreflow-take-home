-- Step 4: group records into people (connected components).
-- If A matches B and B matches C, then A, B and C are one person even though
-- A and C share nothing directly. Every record starts as its own group and
-- takes the smallest record_key it can reach through match edges.
with recursive edges as (
    select record_key_a as from_key, record_key_b as to_key from {{ ref('int_people_match_edges') }}
    union
    select record_key_b, record_key_a from {{ ref('int_people_match_edges') }}
),

reachable (record_key, reached_key) as (
    select record_key, record_key
    from {{ ref('int_people_records') }}

    union

    select reachable.record_key, edges.to_key
    from reachable
    join edges on edges.from_key = reachable.reached_key
),

components as (
    select record_key, min(reached_key) as cluster_key
    from reachable
    group by record_key
)

select
    components.record_key,
    components.cluster_key,
    -- Stable, readable id: same data -> same person_id on every rebuild.
    'p_' || lpad(dense_rank() over (order by components.cluster_key)::text, 5, '0') as person_id
from components
