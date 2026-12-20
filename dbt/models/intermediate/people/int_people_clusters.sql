-- Step 5: final people. Joins the groups from rules 1-3 using rule 4 edges, then
-- gives every person a stable id.
with recursive edges as (
    select record_key_a as from_key, record_key_b as to_key from {{ ref('int_people_name_company_city_edges') }}
    union
    select record_key_b, record_key_a from {{ ref('int_people_name_company_city_edges') }}
),

strong as (
    select * from {{ ref('int_people_clusters_strong') }}
),

reachable (cluster_key, reached_key) as (
    select distinct cluster_key, cluster_key from strong

    union

    select reachable.cluster_key, edges.to_key
    from reachable
    join edges on edges.from_key = reachable.reached_key
),

final_clusters as (
    select cluster_key, min(reached_key) as person_key
    from reachable
    group by cluster_key
)

select
    strong.record_key,
    final_clusters.person_key                                       as cluster_key,
    -- Stable, readable id: same data -> same person_id on every rebuild.
    'p_' || lpad(dense_rank() over (order by final_clusters.person_key)::text, 5, '0') as person_id
from strong
join final_clusters on final_clusters.cluster_key = strong.cluster_key
