"""The kill rate as the mutation runner's reports print it (#459): the run's
report, the importers' line, a listed run's totals and a bulk run's report.
"""


def kill_rate(counts):
    """The kill rate of counts that hold "killed", "timed_out" and
    "survived", as a percentage with one decimal, or "none" when no mutant
    was judged: (killed + timed out) / (killed + timed out + survived),
    rounded once, from the counts. A summary's "score" is that fraction
    rounded to four places; printed again, it would be rounded twice, and 14
    of 17 would read 82.3%, not 82.4%."""
    killed = counts["killed"] + counts["timed_out"]
    judged = killed + counts["survived"]
    return f"{killed / judged:.1%}" if judged else "none"
