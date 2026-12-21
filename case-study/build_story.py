"""Build the case-study slideshow: case-study/index.html.

A copy-on-top of the main report: it reuses the chart code in report/build_report.py
(restyled for a dark page) and reads only the metrics.* views. The main report,
README and models are not changed.

Run: python case-study/build_story.py   (same PG* environment as the report)
"""

import re
import sys
from html import escape
from pathlib import Path

import plotly.graph_objects as go
import psycopg
from plotly.offline import get_plotlyjs

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "report"))
import build_report as R  # noqa: E402

HERE = Path(__file__).resolve().parent
OUT = HERE / "index.html"

# ---- warm light styling for the reused charts ------------------------------------
R.TEXT, R.TEXT_2, R.GREY = "#1F1E1D", "#6B6458", "#B5AC9E"
# Warm palette, validated with the dataviz validator (light, on #FFFDF8): all checks pass.
R.BLUE, R.ORANGE, R.AQUA, R.YELLOW = "#2A6FDB", "#D2643F", "#1B9A86", "#B8860B"
R.GREEN, R.RED = "#1B9A86", "#C0392B"


def warm_style(fig: go.Figure, title: str, y_title: str = "", height: int = 380) -> go.Figure:
    fig.update_layout(
        title={"text": title, "font": {"size": 15, "color": R.TEXT}, "x": 0, "xanchor": "left"},
        template="plotly_white", paper_bgcolor="rgba(0,0,0,0)", plot_bgcolor="rgba(0,0,0,0)",
        height=height, margin={"l": 60, "r": 20, "t": 60, "b": 50},
        font={"family": "Inter, system-ui, sans-serif", "size": 12, "color": R.TEXT_2},
        legend={"orientation": "h", "y": 1.02, "yanchor": "bottom", "x": 1, "xanchor": "right"},
        hoverlabel={"bgcolor": "#FFFDF8", "font_size": 12, "font_color": R.TEXT},
        bargap=0.25,
    )
    fig.update_yaxes(title=y_title, gridcolor="#ECE4D6", zeroline=False)
    fig.update_xaxes(gridcolor="#ECE4D6", showgrid=False)
    return fig


R.style = warm_style


def one(conn, sql):
    with conn.cursor() as cur:
        cur.execute(sql)
        return cur.fetchone()


# ---- headline numbers, all from the metric views ---------------------------
def headlines(conn) -> dict:
    h = {}
    h["morning_pct"] = one(conn, "select round(avg(pct_waiting_over_2_min)) from metrics.metric_enrichment_queue_by_hour where day_type='weekday' and hour_utc between 7 and 10")[0]
    h["top_name"], h["top_pct"] = one(conn, """select workspace_name, round(100.0 * sum(quota_calls) / sum(sum(quota_calls)) over ())
                                               from metrics.metric_quota_usage_by_workspace group by 1 order by 2 desc limit 1""")
    h["e_runout"] = one(conn, "select projected_run_out_date from metrics.metric_quota_usage_monthly where provider='provider_e' and is_projection")[0]
    h["e_pct"] = one(conn, "select round(pct_of_quota_used) from metrics.metric_quota_usage_monthly where provider='provider_e' and month='2026-11-01'")[0]
    h["phone_cost"], h["phone_price"] = one(conn, "select cost_per_hit_usd, price_per_hit_usd from metrics.metric_unit_economics_by_field where field='phone' and plan='scale'")
    h["phone_loss"] = float(h["phone_price"]) - float(h["phone_cost"])
    jun, octo, nov, cancelled = one(conn, """select max(mrr_usd) filter (where month='2026-06-01'), max(mrr_usd) filter (where month='2026-10-01'),
                                                    max(mrr_usd) filter (where month='2026-11-01'), max(subscriptions_cancelled) filter (where month='2026-11-01')
                                             from metrics.metric_growth_monthly""")
    h["growth_x"], h["drop_pct"], h["cancelled"] = float(octo) / float(jun), (1 - float(nov) / float(octo)) * 100, cancelled
    h["nov_mrr"], h["oct_mrr"] = float(nov), float(octo)
    h["churned_mrr"] = -float(one(conn, "select churned_mrr_usd from metrics.metric_mrr_movements_monthly where month='2026-11-01'")[0])
    h["people"] = one(conn, "select sum(people) from metrics.metric_people_source_overlap")[0]
    h["possible"] = one(conn, "select count(*) from marts.possible_matches")[0]
    h["records"] = one(conn, "select count(*) from marts.person_source_map")[0]
    h["li_back"] = one(conn, "select revenue_per_dollar_spent from metrics.metric_channel_performance where channel='LinkedIn Ads' and campaign='all'")[0]
    h["weak_spend"] = one(conn, """select sum(spend_usd) from metrics.metric_channel_performance
                                   where (channel='Meta Ads' and campaign='all') or campaign='generic_recruiting_tools'""")[0]
    leak = dict(R.q(conn, "select leakage_type, sum(amount_usd) amt from metrics.metric_revenue_leakage group by 1").values.tolist())
    h["leak"] = sum(float(v) for v in leak.values())
    h["failed"] = float(leak.get("failed_payment_not_recovered", 0))
    h["cancelled_paid"] = float(leak.get("paid_access_after_cancellation", 0))
    return h


def m(x) -> str:
    x = float(x)
    return f"${x / 1000:.1f}k" if abs(x) >= 1000 else f"${x:,.0f}"


# ---- page pieces -----------------------------------------------------------
ASKER = {"q1": "Founder", "q2": "Ops", "q3": "Founder", "q4": "Founder", "q5": "Data", "q6": "Marketing", "q7": "RevOps"}

WHY = {
    "q7": ["MRR grew from new customers, plus expansion (upgrades) in October. In November, churn cut it. No contraction (downgrades).",
           "10 payments failed and were never retried. Those customers kept using the product.",
           "Churned accounts keep their paid plan in the product. Four of them kept running lookups after cancelling."],
    "q4": ["Paying customers went from 7 in June to 39 in October.",
           "16 customers churned between 6 and 17 November. The CRM screen was redesigned on 3 November, and that week CRM views fell 37% and logins 44%. The timing matches, but the data can't prove the redesign caused it.",
           "New signups halved in November, from 14 to 7."],
    "q3": ["No paying customer loses money overall: subscriptions bring in far more than their lookups cost.",
           "Phone providers charge for every attempt and usually find nothing, so each number found costs about $0.41.",
           "A phone number costs the customer 10 credits: $0.50 on Starter, $0.40 on Growth, $0.25 on Scale. Scale is the plan of the biggest customers, so the loss grows as they use more phone lookups."],
    "q2": ["Northpoint Recruiting makes 33% of all quota-counting calls. The next biggest customers make about 5% each.",
           "Every phone lookup tries provider_e first, and it has the smallest quota. The second phone provider only gets what provider_e misses, and used less than half its quota.",
           "Hyreflow's own demo and test accounts make 9% of lookups, phone included."],
    "q6": ["LinkedIn ads: all 17 signups paid. Each paying customer cost $1,370 in ads.",
           "Partner referrals (links from partner-blog.example): 8 signups, 7 paid, 6 still paying. No ad spend.",
           "Meta: 13 signups, 2 paid, and both have left. Generic Google ads brought back $0.15 per $1. Search ads on the Hyreflow name did better, but mostly reach people who already know Hyreflow."],
    "q1": ["Lookups are fast once they start. The slow ones are waiting for a free worker.",
           "The waiting only happens on weekdays from 07:00 to 11:00 UTC, every week from September to November. Just before and after, traffic is similar but nobody waits, so something seems to take the workers in that window.",
           "Two smaller problems: lookups restarted after a worker crashed waited about 25 minutes, and phone lookups take about twice as long."],
    "q5": ["Each source has people the others don't, so dropping any source would lose people.",
           "The vendor list covers the most people but is the oldest. The scraped profiles are the newest and always have LinkedIn, but no email. The CRM is the only source with phone numbers.",
           "When sources disagree, it's usually wording or timing. Cities always match, companies match 93 to 100%, and job titles about 80%, mostly because of different wording ('Software Developer' and 'Software Engineer')."],
}

HOW = {
    "q7": "MRR counts subscriptions active on the last day of each month; yearly plans count as 1/12. The MRR bridge splits each month's change into new, expansion, contraction and churn, and a test confirms starting MRR plus those equals ending MRR. Leakage is revenue earned, or that should have been earned, but not collected. Voided invoices are corrected duplicates, and refunds and crashed runs are listed separately, not as leakage. Source: metric_mrr_movements_monthly, metric_revenue_leakage, metric_other_money_out.",
    "q4": "MRR counts subscriptions active on the last day of each month; yearly plans count as 1/12. Hyreflow's internal and test accounts are left out. Product usage data only covers September to November. Source: metric_growth_monthly.",
    "q3": "Revenue is paid subscription invoices (yearly plans spread over 12 months) plus credits charged, minus refunds, at the customer's plan price at the time. Cost is what providers charge for lookups made with Hyreflow's keys. Gross margin = revenue minus provider cost; salaries and hosting are not included. Source: metric_customer_margin_monthly, metric_unit_economics_by_field.",
    "q2": "A lookup counts against a provider's quota when it uses Hyreflow's key and the provider answers, whether or not it finds anything. December is an estimate: November's daily rate × 31. Source: metric_quota_usage_monthly, metric_quota_usage_by_workspace.",
    "q6": "First-touch attribution: each customer is credited to where they first came from (UTM source if there was one, otherwise the referring website, otherwise 'Direct'). A paying customer paid at least one invoice. LinkedIn spend in dirhams is converted at the fixed rate of 3.6725 per dollar. Each channel has few customers, so treat the differences as a direction, not exact figures. Source: metric_channel_performance.",
    "q1": "Time to result runs from when a customer submits a lookup to when the result is shown. Repeats served free from the cache and cancelled lookups are left out. Lookups that never finished are counted separately. Results are often shown before the last provider call ends. Source: metric_enrichment_queue_by_hour, metric_enrichment_latency_weekly.",
    "q5": "Records are joined when they share an email or a LinkedIn profile, or when name and company (and city, where needed) match and nothing contradicts it. The build fails if any person ends up with two LinkedIn profiles or two names. Source: metric_people_source_overlap, metric_people_source_quality, person_source_map.",
}


# Plain-word labels for the reused charts and tables (the main report keeps its own).
LABELS = [
    ("Our cost per item found", "Cost to Hyreflow"), ("Customer pays per item found", "Price to the customer"),
]


def relabel(html: str) -> str:
    for a, b in LABELS:
        html = html.replace(a, b)
    return html


def findings(h, answers) -> list[dict]:
    by = {a["id"]: a for a in answers}
    for a in answers:
        a["why"], a["how"], a["asker"] = WHY[a["id"]], HOW[a["id"]], ASKER[a["id"]]
        a["charts"] = [relabel(c) for c in a["charts"]]
    return [
        {"id": "q7", "big": m(h["leak"]), "line": "of revenue leaked through billing problems, September to November. Most of it is failed payments nobody followed up.",
         "do": f"Retry failed payments automatically ({m(h['failed'])}). Move accounts to the free plan when they cancel ({m(h['cancelled_paid'])})."},
        {"id": "q4", "big": f"{h['growth_x']:.0f}×", "line": f"MRR growth from June to October. In November, {h['cancelled']} customers churned.",
         "do": "Talk to the customers who left. They cancelled within two weeks of the CRM screen redesign on 3 November."},
        {"id": "q3", "big": f"−${abs(h['phone_loss']):.2f}", "line": f"on each phone number sold on the Scale plan. It costs ${float(h['phone_cost']):.2f}; the customer pays ${float(h['phone_price']):.2f}.",
         "do": "Raise the price of phone lookups on Scale, or charge per lookup instead of per number found."},
        {"id": "q2", "big": f"1 in {round(100 / float(h['top_pct']))}", "line": f"quota-counting provider calls are made for one customer. The first phone provider used {h['e_pct']:.0f}% of its November quota.",
         "do": "Raise the phone provider's quota before late December, or send more phone lookups to the second phone provider."},
        {"id": "q6", "big": f"${float(h['li_back']):.2f}", "line": "back for each $1 spent on LinkedIn ads. Meta and generic Google ads brought back less than they cost.",
         "do": f"Move the {m(h['weak_spend'])} spent on Meta and generic Google ads to LinkedIn ads and partner referrals."},
        {"id": "q1", "big": f"{h['morning_pct']:.0f}%", "line": "of lookups on weekday mornings wait more than 2 minutes to start. At other times almost none wait.",
         "do": "Find out what is using the workers between 07:00 and 11:00 UTC on weekdays, or add workers then."},
        {"id": "q5", "big": f"{h['people']:,}", "line": f"people in {h['records']:,} records from the three sources.",
         "do": f"Switch to the merged people table instead of the three separate sources. Refresh the vendor data, which is the oldest, and review the {h['possible']:,} possible duplicates."},
    ], by


def finding_cards(fs, by) -> str:
    out = []
    for f in fs:
        a = by[f["id"]]
        out.append(f"""<button class="fcard" data-f="{f['id']}"><span class="q">{escape(a['question'])}</span>
<b>{escape(f['big'])}</b><span>{escape(f['line'])}</span></button>""")
    return "".join(out)


def finding_panels(fs, by) -> str:
    out = []
    for f in fs:
        a = by[f["id"]]
        why = "".join(f"<li>{escape(w)}</li>" for w in a["why"])
        out.append(f"""<div class="fpanel" id="panel-{f['id']}" hidden>
<div class="num">{f['id'].upper()} · asked by {escape(a['asker'])}</div>
<h2>{escape(a['question'])}</h2>
<div class="bigline"><b>{escape(f['big'])}</b> {escape(f['line'])}</div>
<div class="do"><span>What to do</span>{escape(f['do'])}</div>
<div class="charts">{''.join(a['charts'])}</div>
<details><summary>Why <span class="dim">3 reasons</span></summary><ul>{why}</ul></details>
<details><summary>How it's calculated <span class="dim">definitions and limits</span></summary><p>{escape(a['how'])}</p></details>
</div>""")
    return "".join(out)


def todo(h) -> str:
    groups = [
        ("Stop losing money", [
            ("q4", m(h["churned_mrr"]), "MRR lost each month", "Win back the customers who left after the CRM redesign",
             f"{h['cancelled']} cancelled between 6 and 17 November, right after the 3 November redesign"),
            ("q7", m(h["failed"]), "not collected, Sep to Nov", "Retry failed payments automatically",
             "10 invoices failed and were never retried; those customers kept using the product"),
            ("q7", m(h["cancelled_paid"]), "not collected, Sep to Nov", "Move accounts to the free plan when they cancel",
             "4 customers kept their paid plan after cancelling and kept running lookups"),
            ("q3", f"−${abs(h['phone_loss']):.2f}", "lost on every phone number", "Reprice phone lookups on Scale",
             f"Each number found costs ${float(h['phone_cost']):.2f}; Scale customers pay ${float(h['phone_price']):.2f}"),
        ]),
        ("Spend better", [
            ("q6", m(h["weak_spend"]), "ad spend, Jun to Nov", "Move ad spend from Meta and generic Google to LinkedIn and partners",
             f"LinkedIn ads returned ${float(h['li_back']):.2f} per $1; generic Google $0.15; partner referrals cost nothing"),
        ]),
        ("Keep the product working", [
            ("q2", f"{h['e_runout']:%d %b}", "phone quota runs out again", "Raise the phone provider's quota, or send more lookups to the second phone provider",
             f"It used {h['e_pct']:.0f}% of its November quota"),
            ("q1", f"{h['morning_pct']:.0f}%", "of weekday-morning lookups wait 2+ min", "Find what is using the workers on weekday mornings",
             "Waiting only happens 07:00 to 11:00 UTC on weekdays; at other times almost none"),
        ]),
    ]
    out, n = [], 0
    for title, items in groups:
        rows = []
        for fid, big, unit, action, why in items:
            n += 1
            rows.append(f"""<li><div class="amt"><b>{escape(big)}</b><span>{escape(unit)}</span></div>
<div class="act"><strong>{n}. {escape(action)}</strong><span>{escape(why)}</span></div>
<button class="why" data-goto="{fid}">See why →</button></li>""")
        out.append(f'<section class="group"><h3>{escape(title)}</h3><ol class="todo">{"".join(rows)}</ol></section>')
    return "".join(out)


def main():
    with psycopg.connect() as conn:
        answers = [R.q1(conn), R.q2(conn), R.q3(conn), R.q4(conn), R.q5(conn), R.q6(conn), R.q7(conn)]
        h = headlines(conn)
    fs, by = findings(h, answers)

    page = (HERE / "story_template.html").read_text(encoding="utf-8")
    values = {
        "PLOTLY": get_plotlyjs(),
        "TODO": todo(h),
        "PEOPLE": f"{h['people']:,}",
        "RECORDS": f"{h['records']:,}",
        "CARDS": finding_cards(fs, by),
        "PANELS": finding_panels(fs, by),
    }
    needed = set(re.findall(r"%%([A-Z_]+)%%", page))
    assert needed == set(values), f"placeholders mismatch: {needed ^ set(values)}"
    for k, v in values.items():
        if k != "PLOTLY":
            page = page.replace("%%" + k + "%%", v)
    page = page.replace("%%PLOTLY%%", values["PLOTLY"])  # last, so its text is never scanned
    OUT.write_text(page, encoding="utf-8")
    (ROOT / "docs" / "case-study.html").write_text(page, encoding="utf-8")  # served by GitHub Pages
    print(f"Wrote {OUT} and docs/case-study.html ({OUT.stat().st_size // 1024} KB)")


if __name__ == "__main__":
    main()
