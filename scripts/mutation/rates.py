"""The kill rate as the mutation runner's reports print it (#459): the run's
report, the importers' line, a listed run's totals and a bulk run's report.
"""

from fractions import Fraction


def kill_rate(counts):
    """The kill rate of counts that hold "killed", "timed_out" and
    "survived", as a percentage with one decimal, or "none" when no mutant
    was judged: (killed + timed out) / (killed + timed out + survived),
    rounded once, from the counts. A summary's "score" is that fraction
    rounded to four places; printed again, it would be rounded twice, and 14
    of 17 would read 82.3%, not 82.4%. The fraction is exact, not a float:
    23 of 80 is 28.75%, but the float 23 / 80 lies just under it and would
    print as 28.7%. A rate halfway between two tenths goes to the even one,
    as Python's round() does."""
    killed = counts["killed"] + counts["timed_out"]
    judged = killed + counts["survived"]
    if not judged:
        return "none"
    tenths = round(Fraction(1000 * killed, judged))
    return f"{tenths // 10}.{tenths % 10}%"
