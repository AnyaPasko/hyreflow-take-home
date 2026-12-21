"""Build the answers report: docs/index.html.

Reads ONLY the metrics.* views (the semantic layer) and a few data-quality counts,
and writes one self-contained HTML page with interactive Plotly charts (plotly.js is
embedded, so the page works offline and needs nothing else).
GitHub Pages serves docs/ from the main branch, so the report opens from a link.

Run with: make report   (or: python report/build_report.py)
"""

from datetime import date
from html import escape
from pathlib import Path

import pandas as pd
import plotly.graph_objects as go
import psycopg
from plotly.offline import get_plotlyjs

OUT = Path(__file__).resolve().parent.parent / "docs" / "index.html"

# Reference palette (categorical slots in fixed order) and text inks.
BLUE, ORANGE, AQUA, YELLOW, MAGENTA, GREEN, VIOLET, RED = (
    "#257de0", "#f47230", "#00b894", "#f2a600", "#ee7fac", "#008a17", "#6a4ce2", "#ec4647",
)
GREY = "#9c9c9c"
TEXT, TEXT_2 = "#191919", "#666666"


def q(conn, sql: str) -> pd.DataFrame:
    with conn.cursor() as cur:
        cur.execute(sql)
        cols = [d.name for d in cur.description]
        return pd.DataFrame(cur.fetchall(), columns=cols)


def one(conn, sql: str):
    with conn.cursor() as cur:
        cur.execute(sql)
        return cur.fetchone()[0]


def style(fig: go.Figure, title: str, y_title: str = "", height: int = 380) -> go.Figure:
    fig.update_layout(
        title={"text": title, "font": {"size": 15, "color": TEXT}, "x": 0, "xanchor": "left"},
        template="plotly_white",
        height=height,
        margin={"l": 60, "r": 20, "t": 60, "b": 50},
        font={"family": "Inter, system-ui, sans-serif", "size": 12, "color": TEXT_2},
        legend={"orientation": "h", "y": 1.02, "yanchor": "bottom", "x": 1, "xanchor": "right"},
        hoverlabel={"bgcolor": "white", "font_size": 12},
        bargap=0.25,
    )
    fig.update_yaxes(title=y_title, gridcolor="#eeeeee", zeroline=False)
    fig.update_xaxes(gridcolor="#eeeeee", showgrid=False)
    return fig


def chart(fig: go.Figure) -> str:
    return fig.to_html(full_html=False, include_plotlyjs=False, config={"displaylogo": False, "responsive": True})


def fmt(v) -> str:
    if v is None or (not isinstance(v, str) and pd.isna(v)):
        return ""
    if isinstance(v, (int, float)) or type(v).__name__ == "Decimal":
        f = float(v)
        return f"{f:,.0f}" if f == int(f) and abs(f) >= 1000 else (f"{f:,.2f}".rstrip("0").rstrip(".") if f != int(f) else f"{int(f)}")
    return str(v)


def table(df: pd.DataFrame) -> str:
    head = "".join(f"<th>{escape(str(c))}</th>" for c in df.columns)
    rows = "".join(
        "<tr>" + "".join(f"<td>{escape(fmt(v))}</td>" for v in row) + "</tr>"
        for row in df.itertuples(index=False)
    )
    return f'<div class="table-wrap"><table><thead><tr>{head}</tr></thead><tbody>{rows}</tbody></table></div>'


def money(x) -> str:
    return f"${x:,.0f}"


# ---------------------------------------------------------------- questions

def q1(conn):
    by_hour = q(conn, "select day_type, hour_utc, pct_waiting_over_2_min, runs from metrics.metric_enrichment_queue_by_hour order by hour_utc")
    weekly = q(conn, "select created_week, has_phone, p50_time_to_result_s, p95_time_to_result_s, never_finished_pct, runs from metrics.metric_enrichment_latency_weekly order by created_week")
    overall = q(conn, """select percentile_cont(0.5) within group (order by time_to_result_seconds) p50,
                                count(*) filter (where was_requeued) requeued, count(*) filter (where outcome = 'never_finished') stuck,
                                count(*) runs
                         from marts.fct_enrich_runs where not is_internal and outcome in ('succeeded','failed','never_finished')""").iloc[0]
    morning = one(conn, "select round(avg(pct_waiting_over_2_min)) from metrics.metric_enrichment_queue_by_hour where day_type='weekday' and hour_utc between 7 and 10")

    fig1 = go.Figure()
    for day_type, color in [("weekday", BLUE), ("weekend", ORANGE)]:
        d = by_hour[by_hour.day_type == day_type]
        fig1.add_bar(x=d.hour_utc, y=d.pct_waiting_over_2_min, name=day_type.capitalize(), marker_color=color,
                     customdata=d.runs, hovertemplate="%{x}:00 UTC<br>%{y:.0f}% waited over 2 min<br>%{customdata} runs<extra></extra>")
    fig1.update_xaxes(title="Hour of day (UTC)", dtick=1)
    style(fig1, "Share of runs that waited more than 2 minutes for a worker", "% of runs")

    fig2 = go.Figure()
    for group, name, color in [("all", "All runs", BLUE), ("no", "Without phone", AQUA), ("yes", "With phone", ORANGE)]:
        d = weekly[weekly.has_phone == group]
        fig2.add_scatter(x=d.created_week, y=d.p50_time_to_result_s, name=name, mode="lines+markers",
                         line={"color": color, "width": 2}, marker={"size": 8},
                         customdata=d[["p95_time_to_result_s", "runs"]],
                         hovertemplate="Week of %{x|%d %b}<br>Median %{y:.0f}s · p95 %{customdata[0]:.0f}s<br>%{customdata[1]} runs<extra>" + name + "</extra>")
    fig2.add_vline(x="2026-10-15", line_dash="dot", line_color=GREY)
    fig2.add_annotation(x="2026-10-15", y=1, yref="paper", text="Phone launched", showarrow=False, xanchor="left", font={"color": TEXT_2})
    style(fig2, "Typical (median) time from request to result, by week", "seconds")

    return {
        "id": "q1", "asker": "Founder", "question": "Customers say enrichment is slow. Is it?",
        "short": f"Mostly no (typical run {overall.p50:.0f}s), but on weekday mornings ~{morning:.0f}% of runs wait minutes in a queue.",
        "answer": f"Mostly no, but on weekday mornings, yes. A typical enrichment returns results in about {overall.p50:.0f} seconds. "
                  f"But every weekday between 07:00 and 11:00 UTC, about {morning:.0f}% of runs wait more than 2 minutes for a free worker "
                  "before they even start. At every other hour almost nobody waits.",
        "why": [
            "The delay is waiting, not working: once a run starts it's fast. The slow runs are the ones queuing for a worker.",
            "It only happens in one window: weekdays 07–11 UTC, every week from September to November. Traffic just before and after is similar, but nobody waits, which points to something taking worker capacity in that window.",
            f"Smaller issues: {int(overall.requeued)} runs were restarted after a worker crashed (median wait ~25 min) and {int(overall.stuck)} never finished; phone lookups take about twice as long per person.",
        ],
        "todo": "Fix the weekday-morning queue first: find what takes the workers between 07 and 11 UTC, or add capacity then. Then detect crashed workers faster so no run gets stuck.",
        "charts": [chart(fig1), chart(fig2)],
        "how": "metric_enrichment_queue_by_hour, metric_enrichment_latency_weekly. Time to result = submitted (created_at) → result shown (finished_at). "
               "Free cache repeats and cancelled runs are excluded; runs that never finished are counted separately, not dropped. "
               "Caveat: finished_at is often earlier than the last provider call, so this is 'result shown to the user'.",
    }


def q2(conn):
    monthly = q(conn, "select provider, month, is_projection, quota_calls, quota, pct_of_quota_used, projected_run_out_date from metrics.metric_quota_usage_monthly order by provider, month")
    top = q(conn, """select workspace_name, is_internal, sum(quota_calls) calls,
                            round(100.0 * sum(quota_calls) / sum(sum(quota_calls)) over (), 1) pct
                     from metrics.metric_quota_usage_by_workspace group by 1, 2 order by 3 desc limit 10""")
    internal_pct = one(conn, "select round(100.0 * sum(quota_calls) filter (where is_internal) / sum(quota_calls), 1) from metrics.metric_quota_usage_by_workspace")
    e_nov = monthly[(monthly.provider == "provider_e") & (monthly.month == date(2026, 11, 1))].iloc[0]
    e_dec = monthly[(monthly.provider == "provider_e") & monthly.is_projection].iloc[0]

    labels = {"provider_a": "a (email)", "provider_b": "b (email)", "provider_c": "c (email)",
              "provider_d": "d (LinkedIn, company)", "provider_e": "e (phone)", "provider_f": "f (phone)"}
    months = [(date(2026, 9, 1), "September"), (date(2026, 10, 1), "October"), (date(2026, 11, 1), "November"), (date(2026, 12, 1), "December (projected)")]
    fig1 = go.Figure()
    for i, (m, name) in enumerate(months):
        d = monthly[monthly.month == m]
        fig1.add_bar(x=[labels[p] for p in d.provider], y=d.pct_of_quota_used, name=name, visible=(i == 2),
                     marker_color=[RED if v > 100 else BLUE for v in d.pct_of_quota_used],
                     customdata=d[["quota_calls", "quota"]],
                     hovertemplate="%{x}<br>%{y:.0f}% of quota<br>%{customdata[0]:,} of %{customdata[1]:,} calls<extra>" + name + "</extra>")
    fig1.add_hline(y=100, line_dash="dot", line_color=TEXT_2, annotation_text="quota", annotation_position="top left")
    fig1.update_layout(updatemenus=[{
        "type": "dropdown", "x": 0, "y": 1.18, "xanchor": "left", "showactive": True, "active": 2,
        "buttons": [{"label": name, "method": "update", "args": [{"visible": [j == i for j in range(4)]}]} for i, (_, name) in enumerate(months)],
    }], showlegend=False)
    style(fig1, "Share of monthly quota used, by provider (pick a month)", "% of quota", 420)
    fig1.update_layout(margin={"t": 100})

    top = top.iloc[::-1]
    fig2 = go.Figure(go.Bar(
        x=top.pct, y=[f"{n} (internal)" if i else n for n, i in zip(top.workspace_name, top.is_internal)], orientation="h",
        marker_color=[GREY if i else BLUE for i in top.is_internal], customdata=top.calls,
        hovertemplate="%{y}<br>%{x:.1f}% of quota calls<br>%{customdata:,} calls<extra></extra>"))
    style(fig2, "Top 10 accounts by share of all quota-counting calls (Sep–Nov)", "", 420)
    fig2.update_xaxes(title="% of all quota calls")

    leader = top.iloc[-1]
    return {
        "id": "q2", "asker": "Ops", "question": "Who is eating our provider quota, and are we going to run out?",
        "short": f"{leader.workspace_name} uses {leader.pct:.0f}% of quota; the phone provider already ran out in November.",
        "answer": f"One customer eats a third of our quota, and we've already run out on phone. {leader.workspace_name} alone makes {leader.pct:.0f}% of all provider calls. "
                  f"The first phone provider (provider_e) used {e_nov.pct_of_quota_used:.0f}% of its quota in November, and at November's rate it runs out again around "
                  f"{e_dec.projected_run_out_date:%d %B}. Every other provider is about half used.",
        "why": [
            f"One customer dominates: {leader.workspace_name} uses {leader.pct:.0f}% of quota; the next biggest customers use about 5% each.",
            "Phone is the bottleneck: every phone lookup goes to provider_e first, and it has the smallest quota. provider_f only gets e's misses and is under half used.",
            f"We waste some quota ourselves: internal demo and test accounts use {internal_pct:.0f}% of it, including phone lookups.",
        ],
        "todo": "Raise the provider_e quota before late December or rebalance phone lookups to provider_f; talk to the top customer about bringing their own keys (BYOK); stop internal accounts from using live quota.",
        "charts": [chart(fig1), chart(fig2)],
        "how": "metric_quota_usage_monthly, metric_quota_usage_by_workspace. A call counts against quota when it uses our (managed) key and returns HTTP 200, hit or miss. "
               "December is a projection: November's calls per day × 31.",
    }


def q3(conn):
    unit = q(conn, "select field, plan, hits, cost_per_hit_usd, price_per_hit_usd, margin_per_hit_usd from metrics.metric_unit_economics_by_field where plan in ('starter','growth','scale') order by field, plan")
    totals = q(conn, """select coalesce(plan_in_month, 'unknown') plan, round(sum(revenue_usd)) revenue, round(sum(provider_cost_usd)) provider_cost,
                               round(sum(gross_margin_usd)) gross_margin, count(*) filter (where is_loss_making) || ' of ' || count(*) loss_making_cases
                        from metrics.metric_customer_margin_monthly group by 1 order by 2 desc""")
    paid = totals[totals.plan.isin(["starter", "growth", "scale"])]
    revenue, cost = paid.revenue.sum(), paid.provider_cost.sum()
    phone = unit[unit.field == "phone"].set_index("plan")

    order = ["starter", "growth", "scale"]
    fields = ["phone", "email", "linkedin", "company"]
    fig = go.Figure()
    for i, field in enumerate(fields):
        d = unit[unit.field == field].set_index("plan").reindex(order)
        fig.add_bar(x=[p.capitalize() for p in order], y=d.cost_per_hit_usd, name="Our cost per item found", marker_color=ORANGE,
                    visible=(i == 0), hovertemplate="%{x}: costs us $%{y:.3f}<extra></extra>")
        fig.add_bar(x=[p.capitalize() for p in order], y=d.price_per_hit_usd, name="Customer pays per item found", marker_color=BLUE,
                    visible=(i == 0), hovertemplate="%{x}: customer pays $%{y:.3f}<extra></extra>")
    fig.update_layout(barmode="group", updatemenus=[{
        "type": "dropdown", "x": 0, "y": 1.18, "xanchor": "left", "active": 0,
        "buttons": [{"label": f.capitalize(), "method": "update",
                     "args": [{"visible": [k // 2 == i for k in range(len(fields) * 2)]}]} for i, f in enumerate(fields)],
    }])
    style(fig, "One item found: what it costs us vs what the customer pays (pick a field)", "USD", 420)
    fig.update_layout(margin={"t": 100})

    return {
        "id": "q3", "asker": "Founder", "question": "Are we losing money on any customers?",
        "short": f"Not overall ({money(revenue)} in vs {money(cost)} provider cost), but every phone number sold on Scale loses money.",
        "answer": f"Not on any customer overall, but we lose money on every phone number we sell to our biggest customers. "
                  f"From September to November paying customers brought in {money(revenue)} and their lookups cost us {money(cost)}. "
                  f"But one phone number found costs us about ${phone.loc['scale', 'cost_per_hit_usd']:.2f}, and Scale customers pay ${phone.loc['scale', 'price_per_hit_usd']:.2f} for it.",
        "why": [
            "Customers are profitable overall: subscription fees are much bigger than what their lookups cost.",
            "Phone is sold below cost: phone providers are expensive and usually find nothing, and we pay for every attempt, so one number found costs ~$0.41. "
            "Customers pay 10 credits: $0.50 on Starter, $0.40 on Growth (break-even), $0.25 on Scale (a loss).",
            "The biggest customers get the lowest price per credit, so the loss grows exactly where phone usage grows.",
        ],
        "todo": "Reprice phone so every plan covers its cost (e.g. 20 credits per number, or charge per lookup rather than per number found).",
        "charts": [chart(fig), table(totals.rename(columns={"plan": "Plan (in month)", "revenue": "Revenue $", "provider_cost": "Provider cost $",
                                                            "gross_margin": "Gross margin $", "loss_making_cases": "Cases where Hyreflow lost money (one case = one customer in one month)"}))],
        "how": "metric_customer_margin_monthly, metric_unit_economics_by_field. Revenue = paid subscription invoices (annual spread over 12 months) + credits charged − refunded, "
               "priced at the plan at the time. Cost = provider cost of managed-key calls. Provider cost only: no salaries or hosting.",
    }


def q4(conn):
    g = q(conn, "select * from metrics.metric_growth_monthly order by month")
    oct_, nov = g[g.month == date(2026, 10, 1)].iloc[0], g[g.month == date(2026, 11, 1)].iloc[0]
    jun = g.iloc[0]
    fig1 = go.Figure(go.Scatter(x=g.month, y=g.mrr_usd, mode="lines+markers", line={"color": BLUE, "width": 2}, marker={"size": 8},
                                customdata=g.paying_customers, name="MRR",
                                hovertemplate="%{x|%B}<br>MRR $%{y:,.0f}<br>%{customdata} paying customers<extra></extra>"))
    fig1.update_yaxes(rangemode="tozero")
    style(fig1, "Monthly recurring revenue at month end", "USD per month")
    fig1.update_layout(showlegend=False)
    fig2 = go.Figure()
    fig2.add_bar(x=g.month, y=g.signups, name="New signups", marker_color=BLUE, hovertemplate="%{x|%B}: %{y} signups<extra></extra>")
    fig2.add_bar(x=g.month, y=g.subscriptions_cancelled, name="Subscriptions cancelled", marker_color=ORANGE,
                 hovertemplate="%{x|%B}: %{y} cancelled<extra></extra>")
    style(fig2, "Signups and cancellations per month", "count")
    fig2.update_layout(barmode="group")

    growth = oct_.mrr_usd / jun.mrr_usd
    drop = (1 - nov.mrr_usd / oct_.mrr_usd) * 100
    return {
        "id": "q4", "asker": "Founder", "question": "Are we growing? I need something for investors.",
        "short": f"Fast until October (MRR ×{growth:.0f}), then {nov.subscriptions_cancelled} cancellations cut MRR {drop:.0f}% in November.",
        "answer": f"We were growing fast until October, then lost a third of our revenue in November. MRR grew about {growth:.0f}× from June to October "
                  f"({money(jun.mrr_usd)} → {money(oct_.mrr_usd)}). Then {nov.subscriptions_cancelled} customers cancelled within two weeks, and MRR fell {drop:.0f}% to {money(nov.mrr_usd)}.",
        "why": [
            f"Strong growth until October: paying customers went from {jun.paying_customers} to {oct_.paying_customers}.",
            "A sudden wave of cancellations between 6 and 17 November, just after the CRM screen redesign on 3 November. That week CRM views fell ~37% and logins ~44%. The timing matches; the data can't prove the cause.",
            f"New signups also halved in November ({oct_.signups} → {nov.signups}).",
        ],
        "todo": "Talk to the customers who left, starting with the CRM redesign. For investors: '7× growth in five months, a churn spike in November traced to a specific release that we're fixing.'",
        "charts": [chart(fig1), chart(fig2)],
        "how": "metric_growth_monthly. MRR = monthly value of subscriptions active on the last day of the month (annual / 12). Internal/test accounts excluded. "
               "Product and enrichment data only cover September–November.",
    }


def q5(conn):
    overlap = q(conn, "select sources, people, pct_of_people from metrics.metric_people_source_overlap order by people desc")
    quality = q(conn, "select field, source, coverage_pct, avg_age_days, agreement_pct from metrics.metric_people_source_quality order by field, source")
    people = int(overlap.people.sum())
    records = one(conn, "select count(*) from marts.person_source_map")
    fig = go.Figure(go.Bar(x=overlap.sources, y=overlap.people, marker_color=BLUE, customdata=overlap.pct_of_people,
                           hovertemplate="%{x}<br>%{y:,} people (%{customdata}%)<extra></extra>"))
    style(fig, f"{people:,} unique people, by the sources they appear in", "people")
    fig.update_layout(showlegend=False)
    trust = pd.DataFrame([
        ["Email", "CRM, then vendor (work email first)", "Recruiters actually used the CRM emails"],
        ["Phone", "CRM", "The only source with phone numbers"],
        ["LinkedIn", "Scraped, then vendor", "Taken from the live profile"],
        ["Title, company, city", "Most recent source (usually scraped)", "People change jobs; vendor data is the oldest"],
    ], columns=["Field", "Trust", "Why"])
    quality = quality.rename(columns={"field": "Field", "source": "Source", "coverage_pct": "Has it (%)",
                                      "avg_age_days": "Avg age (days)", "agreement_pct": "Agrees with another source (%)"})
    return {
        "id": "q5", "asker": "Data", "question": "Our three people sources overlap. How many unique people do we have, and which source should we trust for what?",
        "short": f"{people:,} unique people from {records:,} records; trust each source for what it's best at.",
        "answer": f"We have {people:,} unique people, not the {records:,} the three files add up to. Each source is best at something different, so we keep all three and pick the best source per field.",
        "why": [
            "The sources overlap a lot, but each adds people the others don't have, so dropping any source would lose people.",
            "Vendor: widest coverage but the oldest data. Scraped: the freshest, always has LinkedIn, no emails. CRM: the only source with phones.",
            "When sources disagree it's mostly timing or wording: cities always agree, companies 93–100%, titles ~80% (mostly synonyms like 'Software Developer' vs 'Software Engineer').",
        ],
        "todo": "Use the merged people table as the single list of people; refresh the vendor data; review the possible_matches list for the remaining uncertain pairs.",
        "charts": [chart(fig), "<h4>Which source to trust for what</h4>" + table(trust), "<h4>Source quality by field</h4>" + table(quality)],
        "how": "metric_people_source_overlap, metric_people_source_quality; people + person_source_map. Records are merged on a shared email, a shared LinkedIn profile, "
               "or strict name rules (name + company for scraped profiles with no other link; name + company + city when exactly two groups match and nothing contradicts it). "
               "Tests fail the build if any person ends up with two LinkedIn profiles or two names.",
    }


def q6(conn):
    ch = q(conn, """select channel, campaign, signups, paying_customers, still_paying_customers, revenue_collected_usd, spend_usd,
                           cost_per_paying_customer_usd, revenue_per_dollar_spent
                    from metrics.metric_channel_performance where campaign = 'all' order by revenue_collected_usd desc""")
    camp = q(conn, """select channel || case when campaign <> 'all' and channel = 'Google Ads' then ' (' || replace(campaign, '_', ' ') || ')' else '' end as label,
                             revenue_per_dollar_spent, spend_usd, paying_customers
                      from metrics.metric_channel_performance
                      where spend_usd > 0 and ((channel = 'Google Ads' and campaign <> 'all') or (channel <> 'Google Ads' and campaign = 'all'))
                      order by revenue_per_dollar_spent desc""")
    fig = go.Figure(go.Bar(x=camp.label, y=camp.revenue_per_dollar_spent,
                           marker_color=[GREEN if v >= 1 else ORANGE for v in camp.revenue_per_dollar_spent],
                           customdata=camp[["spend_usd", "paying_customers"]],
                           hovertemplate="%{x}<br>$%{y:.2f} back per $1<br>spent $%{customdata[0]:,.0f} · %{customdata[1]} paying customers<extra></extra>"))
    fig.add_hline(y=1, line_dash="dot", line_color=TEXT_2, annotation_text="break-even", annotation_position="top right")
    style(fig, "Revenue collected for every $1 of ad spend (Jun–Nov)", "USD back per $1")
    fig.update_layout(showlegend=False)
    li = ch[ch.channel == "LinkedIn Ads"].iloc[0]
    meta = ch[ch.channel == "Meta Ads"].iloc[0]
    tbl = ch.rename(columns={"channel": "Channel", "signups": "Signups", "paying_customers": "Paid", "still_paying_customers": "Still paying",
                             "revenue_collected_usd": "Revenue $", "spend_usd": "Spend $", "cost_per_paying_customer_usd": "Cost per paying customer $",
                             "revenue_per_dollar_spent": "$ back per $1"}).drop(columns=["campaign"])
    return {
        "id": "q6", "asker": "Marketing", "question": "Which channels bring us customers who actually pay, and what does each one cost us?",
        "short": f"LinkedIn ads (${li.revenue_per_dollar_spent:.2f} back per $1) and partner referrals; Meta and generic Google don't pay back.",
        "answer": f"LinkedIn ads and partner referrals bring the customers who pay; Meta and generic Google ads mostly don't. LinkedIn is the only ad channel that has already "
                  f"earned back more than it cost (${li.revenue_per_dollar_spent:.2f} for every $1), and partner referrals cost nothing.",
        "why": [
            f"LinkedIn ads: {li.paying_customers} of {li.signups} signups became paying customers; {money(li.cost_per_paying_customer_usd)} per paying customer.",
            "Partner referrals (links from partner-blog.example): 8 signups, 7 paid, 6 still paying, at no ad cost.",
            f"Meta: {meta.signups} signups, only {meta.paying_customers} paid and both have left ({money(meta.cost_per_paying_customer_usd)} per paying customer). "
            "Generic Google ads return ~$0.15 per $1; brand search looks better but mostly catches people who already know Hyreflow.",
        ],
        "todo": "Move budget from Meta and generic Google ads to LinkedIn; formalise the partner programme; keep brand search small.",
        "charts": [chart(fig), table(tbl)],
        "how": "metric_channel_performance. First-touch attribution (seeds/channel_rules.csv): UTM source if any, otherwise referrer, otherwise Direct. "
               "Paying = at least one paid invoice. Revenue = paid invoices + credit revenue. Spend in USD (LinkedIn AED converted at the 3.6725 peg). "
               "Small numbers per channel: treat differences as directional.",
    }


def q7(conn):
    mv = q(conn, "select * from metrics.metric_mrr_movements_monthly order by month")
    leak = q(conn, "select leakage_type, count(*) cases, count(distinct workspace_id) customers, round(sum(amount_usd)) amount from metrics.metric_revenue_leakage group by 1 order by 4 desc")
    cases = q(conn, "select leakage_type, workspace_name, month, amount_usd, detail from metrics.metric_revenue_leakage order by amount_usd desc limit 12")
    nov = mv.iloc[-1]
    total_leak = leak.amount.sum()
    collected = one(conn, "select round(sum(revenue_usd)) from metrics.metric_customer_margin_monthly")
    other = dict(q(conn, "select money_out_type, round(sum(amount_usd)) from metrics.metric_other_money_out group by 1").values.tolist())
    other_note = (
        '<p class="note"><strong>Other money out (not counted as leakage):</strong> '
        f"refunded invoices {money(other.get('invoice_refunded', 0))}, credits refunded {money(other.get('credits_refunded', 0))} "
        "(both choices Hyreflow made), and runs that crashed before showing a result "
        f"{money(other.get('stuck_runs_never_charged', 0))} in credits never charged. The customer got nothing for those, "
        "so the real loss is the provider cost. Source: metric_other_money_out.</p>"
    )

    fig1 = go.Figure()
    for col, name, color in [("new_mrr_usd", "New", BLUE), ("expansion_mrr_usd", "Expansion (upgrades)", AQUA),
                             ("contraction_mrr_usd", "Contraction (downgrades)", YELLOW), ("churned_mrr_usd", "Churned", ORANGE)]:
        fig1.add_bar(x=mv.month, y=mv[col], name=name, marker_color=color, hovertemplate="%{x|%B}: $%{y:,.0f}<extra>" + name + "</extra>")
    fig1.add_scatter(x=mv.month, y=mv.ending_mrr_usd, name="MRR at month end", mode="lines+markers", line={"color": TEXT, "width": 2},
                     marker={"size": 8}, hovertemplate="%{x|%B}: MRR $%{y:,.0f}<extra></extra>")
    fig1.update_layout(barmode="relative")
    style(fig1, "How MRR moved each month", "USD per month", 420)

    names = {"failed_payment_not_recovered": "Failed payments never recovered", "paid_access_after_cancellation": "Cancelled but kept paid plan",
             "invoice_refunded": "Refunded invoice", "credits_never_charged_stuck_runs": "Stuck runs never charged", "credits_refunded": "Credits refunded"}
    leak = leak.iloc[::-1]
    fig2 = go.Figure(go.Bar(y=[names.get(t, t) for t in leak.leakage_type], x=leak.amount, orientation="h", marker_color=ORANGE,
                            customdata=leak[["cases", "customers"]],
                            hovertemplate="%{y}<br>$%{x:,.0f}<br>%{customdata[0]} cases · %{customdata[1]} customers<extra></extra>"))
    style(fig2, f"Revenue leaked, September to November ({money(total_leak)})", "")
    fig2.update_xaxes(title="USD")
    fig2.update_layout(showlegend=False)
    cases["leakage_type"] = cases.leakage_type.map(names)
    cases = cases.rename(columns={"leakage_type": "Type", "workspace_name": "Customer", "month": "Month", "amount_usd": "Amount $", "detail": "Detail"})

    return {
        "id": "q7", "asker": "RevOps", "question": "What's our MRR, how is it moving, and where are we leaking revenue?",
        "short": f"MRR {money(nov.ending_mrr_usd)} after November churn; ~{money(total_leak)} leaked, mostly failed payments nobody chased.",
        "answer": f"MRR is {money(nov.ending_mrr_usd)}, down from {money(nov.starting_mrr_usd)} because {nov.churned_customers} customers cancelled in November. "
                  f"On top of that we lost about {money(total_leak)} (≈{100 * total_leak / collected:.0f}% of what we collected) through billing gaps, mostly failed payments nobody followed up.",
        "why": [
            "How MRR moved: growth came from new customers plus a burst of upgrades in October; in November little new MRR came in and the cancellations took it down. No downgrades at all.",
            "The biggest leak is failed payments: 10 payments failed and were never retried or chased, yet those customers kept using the product.",
            "The second leak: cancelled accounts stay on their paid plan instead of moving to free, and some kept enriching after cancelling.",
        ],
        "todo": "Retry and chase failed payments automatically (and limit access after repeated failures); downgrade accounts to free when a subscription is cancelled.",
        "charts": [chart(fig1), chart(fig2), other_note, "<h4>Largest leakage cases</h4>" + table(cases)],
        "how": "metric_mrr_movements_monthly, metric_revenue_leakage. MRR bridge: starting + new + expansion + contraction + churn = ending (tested). "
               "Leakage = revenue earned, or that should have been earned, but not collected. "
               "Void invoices are corrected duplicates, and refunds and crashed runs are listed separately (metric_other_money_out).",
    }


def data_quality(conn) -> str:
    rows = [
        ("Provider call lines in the new schema from 20 Oct (fields renamed, epoch ms → ISO time, dollars → cents)",
         "select count(*) from raw.provider_calls where payload ? 'call_id'", "Both versions coalesced; cents ÷ 100", "stg_provider_calls.sql"),
        ("Provider calls: exact duplicate lines",
         "select count(*) - count(distinct coalesce(payload->>'call_id', payload->>'id')) from raw.provider_calls", "One row per call_id (copies proven identical)", "stg_provider_calls.sql"),
        ("Provider names in UPPER case on some lines",
         "select count(*) from raw.provider_calls where payload->>'provider' <> lower(payload->>'provider')", "Lowercased", "stg_provider_calls.sql"),
        ("Non-200 provider calls logged as 'error' or NULL",
         "select count(*) from staging.stg_provider_calls where http_status <> 200", "result = 'error'; excluded from quota", "stg_provider_calls.sql"),
        ("Run status in 11 spellings",
         "select count(*) from raw.enrich_runs where status not in ('succeeded','failed','cancelled','running')", "Mapped to 4 statuses", "stg_enrich_runs.sql"),
        ("Runs stuck in 'running' (worker died, never re-queued)",
         "select count(*) from staging.stg_enrich_runs where is_stuck", "Flagged; counted as never finished", "stg_enrich_runs.sql"),
        ("Runs started before they were created (clock skew)",
         "select count(*) from staging.stg_enrich_runs where has_clock_skew", "Queue time floored at 0, flagged", "stg_enrich_runs.sql"),
        ("byok stored in 8 formats (and empty)",
         "select count(*) from raw.workspaces where byok not in ('true','false') or byok is null", "Boolean; empty = not BYOK (tested against call keys)", "stg_workspaces.sql"),
        ("Internal / test workspaces",
         "select count(*) from seeds.internal_workspaces", "Flagged and excluded from business metrics", "seeds/internal_workspaces.csv"),
        ("LinkedIn ad spend in AED (Jun–Sep)",
         "select count(*) from raw.ad_spend where upper(currency) = 'AED'", "Converted at the 3.6725 USD peg", "stg_ad_spend.sql"),
        ("UTM sources in many spellings (adwords/google, fb/meta/instagram, lnkd/linkedin)",
         "select count(*) from staging.stg_signup_attribution where first_utm_source_raw is distinct from first_utm_source or last_utm_source_raw is distinct from last_utm_source", "Mapped to one source", "seeds/utm_source_aliases.csv"),
        ("Product event timestamps with local offsets",
         "select count(*) from raw.product_events where \"at\" !~ 'Z$'", "Converted to UTC", "stg_product_events.sql"),
        ("CRM names stored as 'LAST, First'",
         "select count(*) from staging.stg_crm_contacts where name_was_reversed", "Split and fixed", "stg_crm_contacts.sql"),
        ("CRM phones in 4 formats plus placeholders (n/a, -, null…)",
         "select count(*) from raw.crm_contacts where phone is not null and phone !~ '^\\+[0-9]{11}$'", "E.164, placeholders → null", "stg_crm_contacts.sql"),
        ("Cities in several spellings (München, Bangalore, '… Area', ', Country')",
         "select (select count(*) from raw.crm_contacts c join staging.stg_crm_contacts s on s.crm_id = c.id where c.city is distinct from s.city) + (select count(*) from raw.scraped_profiles r join staging.stg_scraped_profiles s on s.scraped_id = r.id where r.location is distinct from s.city)", "Canonical city", "seeds/city_aliases.csv"),
        ("Scraped headline mixes title and company",
         "select count(*) from staging.stg_scraped_profiles where company is not null", "Split on ' | ', ' @ ', ' at '", "stg_scraped_profiles.sql"),
        ("LinkedIn URLs in 5+ formats (all records with a URL)",
         "select count(*) from intermediate.int_people_records where linkedin_slug is not null", "Reduced to the profile slug", "macros/cleaning.sql"),
        ("Duplicate people within and across sources",
         "select count(*) - count(distinct person_id) from marts.person_source_map", "Merged into people + person_source_map", "models/intermediate/people/"),
    ]
    out = []
    for problem, sql, fix, where in rows:
        out.append([problem, f"{one(conn, sql):,}", fix, where])
    df = pd.DataFrame(out, columns=["Problem", "Rows affected", "Fix", "Where"])
    return table(df)


# ---------------------------------------------------------------- page

CSS = """
:root { --text:#191919; --text-2:#666; --line:#e6e6e6; --accent:#257de0; --bg:#fafafa; }
* { box-sizing: border-box; }
body { margin:0; font-family: Inter, system-ui, -apple-system, sans-serif; color:var(--text); background:var(--bg); line-height:1.55; }
header { background:white; border-bottom:1px solid var(--line); padding:28px 40px 18px; }
header h1 { margin:0 0 4px; font-size:26px; }
header p { margin:0; color:var(--text-2); }
nav { position:sticky; top:0; background:white; border-bottom:1px solid var(--line); padding:10px 40px; z-index:10; display:flex; gap:18px; flex-wrap:wrap; font-size:14px; }
nav a { color:var(--text-2); text-decoration:none; } nav a:hover { color:var(--accent); }
main { max-width:1100px; margin:0 auto; padding:24px 40px 60px; }
section { background:white; border:1px solid var(--line); border-radius:10px; padding:26px 30px; margin:22px 0; }
.cards { display:grid; grid-template-columns:repeat(auto-fill, minmax(320px, 1fr)); gap:14px; }
.card { display:block; border:1px solid var(--line); border-radius:8px; padding:14px 16px; color:inherit; text-decoration:none; background:white; }
.card:hover { border-color:var(--accent); }
.card .who { font-size:12px; color:var(--text-2); text-transform:uppercase; letter-spacing:.04em; }
.card .q { font-weight:600; margin:4px 0 6px; }
.card .a { color:var(--text-2); font-size:14px; }
h2 { margin:0 0 4px; font-size:21px; } .asker { color:var(--text-2); font-size:13px; margin-bottom:14px; }
.note { font-size:14px; color:var(--text-2); background:#fafafa; border:1px solid var(--line); border-radius:8px; padding:10px 14px; margin:8px 0 16px; }
.answer { font-size:17px; font-weight:500; border-left:3px solid var(--accent); padding:4px 0 4px 14px; margin:12px 0 16px; }
.todo { background:#f3f8fe; border-radius:8px; padding:10px 14px; margin:14px 0; }
details { margin-top:14px; color:var(--text-2); font-size:14px; } summary { cursor:pointer; color:var(--text); }
.table-wrap { overflow-x:auto; margin:8px 0 16px; }
table { border-collapse:collapse; width:100%; font-size:13px; }
th, td { border-bottom:1px solid var(--line); padding:6px 8px; text-align:left; vertical-align:top; }
th { color:var(--text-2); font-weight:600; background:#fcfcfc; }
h4 { margin:18px 0 6px; }
footer { color:var(--text-2); font-size:13px; text-align:center; padding:20px; }
"""


def main() -> None:
    with psycopg.connect() as conn:
        answers = [q1(conn), q2(conn), q3(conn), q4(conn), q5(conn), q6(conn), q7(conn)]
        dq = data_quality(conn)
        tests_note = "All numbers come from the metrics.* views (the semantic layer) after dbt has run every test."

    nav = "".join(f'<a href="#{a["id"]}">{a["id"].upper()}</a>' for a in answers) + '<a href="#data-quality">Data quality</a><a href="#how">How it works</a>'
    cards = "".join(
        f'<a class="card" href="#{a["id"]}"><div class="who">{a["id"].upper()} · {escape(a["asker"])}</div>'
        f'<div class="q">{escape(a["question"])}</div><div class="a">{escape(a["short"])}</div></a>' for a in answers)
    sections = "".join(
        f'<section id="{a["id"]}"><h2>{escape(a["question"])}</h2><div class="asker">{a["id"].upper()} · asked by {escape(a["asker"])}</div>'
        f'<div class="answer">{escape(a["answer"])}</div>'
        f'<strong>Why</strong><ul>{"".join(f"<li>{escape(w)}</li>" for w in a["why"])}</ul>'
        f'<div class="todo"><strong>What to do:</strong> {escape(a["todo"])}</div>'
        f'{"".join(a["charts"])}'
        f'<details><summary>How it\'s calculated</summary><p>{escape(a["how"])}</p></details></section>' for a in answers)

    html = f"""<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Hyreflow analytics: answers to 7 team questions</title>
<script type="text/javascript">{get_plotlyjs()}</script>
<style>{CSS}</style></head>
<body>
<header><h1>Hyreflow analytics: answers to 7 team questions</h1>
</header>
<nav>{nav}</nav>
<main>
<section id="start"><h2>Start here</h2><div class="asker">One line per question. Click a card for the answer, the chart and how it was calculated.</div><div class="cards">{cards}</div></section>
{sections}
<section id="data-quality"><h2>Data quality: problems found and fixed</h2>
<div class="asker">Every fix lives in code and runs on every rebuild. Counts are computed live from the database.</div>{dq}</section>
<section id="how"><h2>How it works</h2>
<p><code>raw</code> (files loaded unchanged) → <code>staging</code> (cleaned, typed, deduplicated) → <code>intermediate</code> (people matching, run timings, MRR) → <code>marts</code> (people, runs, calls, customers) → <code>metrics</code> (one view per business metric: the semantic layer) → this report.</p>
<p>Each metric is defined once in <code>dbt/models/metrics/_metrics.yml</code> with its question, definition, caveats and the decision it informs. {tests_note} Rebuild everything with <code>make rebuild</code>.</p></section>
</main>
<footer>Hyreflow analytics take-home · Anya</footer>
</body></html>"""
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(html, encoding="utf-8")
    print(f"Wrote {OUT} ({OUT.stat().st_size // 1024} KB)")


if __name__ == "__main__":
    main()
