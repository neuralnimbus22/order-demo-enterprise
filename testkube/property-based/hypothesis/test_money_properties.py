"""Property-based tests for split(), written with Hypothesis.

Each test states a rule that must hold for every total and every number of
parts. Hypothesis generates the inputs. When a rule breaks, it shrinks the
input to the smallest one that still breaks it.
"""
from hypothesis import given, strategies as st

from money import split

totals = st.integers(min_value=0, max_value=10_000_000)  # 0.00 to 100,000.00, in cents
parts = st.integers(min_value=1, max_value=50)


@given(totals, parts)
def test_shares_add_up_to_the_total(total, n):
    assert sum(split(total, n)) == total


@given(totals, parts)
def test_shares_differ_by_at_most_one_cent(total, n):
    shares = split(total, n)
    assert max(shares) - min(shares) <= 1


@given(totals, parts)
def test_one_share_per_part(total, n):
    assert len(split(total, n)) == n
