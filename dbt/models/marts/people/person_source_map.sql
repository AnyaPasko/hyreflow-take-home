-- One row per source record: which person it belongs to, and how it was linked.
-- match_rule is the strongest rule that linked the record to anyone:
-- email > linkedin > name_company > name_company_city, or 'unmatched' if it stands alone.
-- Rule 4 joins whole groups, so every record of a joined group that had no
-- stronger link gets 'name_company_city'.
with edges as (
    select record_key_a as record_key, match_rule from {{ ref('int_people_match_edges') }}
    union all
    select record_key_b, match_rule from {{ ref('int_people_match_edges') }}
    union all
    select strong.record_key, rule4.match_rule
    from {{ ref('int_people_name_company_city_edges') }} as rule4
    join {{ ref('int_people_clusters_strong') }} as strong
        on strong.cluster_key in (rule4.record_key_a, rule4.record_key_b)
),

strongest_rule as (
    select
        record_key,
        (array_agg(match_rule order by
            case match_rule when 'email' then 1 when 'linkedin' then 2 when 'name_company' then 3 else 4 end))[1] as match_rule
    from edges
    group by record_key
)

select
    records.source,
    records.record_id,
    clusters.person_id,
    coalesce(strongest_rule.match_rule, 'unmatched') as match_rule
from {{ ref('int_people_records') }} as records
join {{ ref('int_people_clusters') }} as clusters
    on clusters.record_key = records.record_key
left join strongest_rule
    on strongest_rule.record_key = records.record_key
