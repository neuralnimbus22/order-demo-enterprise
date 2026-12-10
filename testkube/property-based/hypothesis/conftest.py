"""Hypothesis settings profiles.

- "ci" is built into Hypothesis. It loads by itself when the CI environment
  variable is set, and it uses the same inputs on every run, so a pull-request
  gate never fails at random.
- "nightly" is for the long run on several pods: many more random inputs per
  test. pytest picks it with --hypothesis-profile=nightly.
"""
from hypothesis import settings

settings.register_profile(
    "nightly",
    max_examples=5000,  # inputs per test, instead of the default 100
    derandomize=False,  # new random inputs on every run and on every pod
    deadline=None,      # no time limit per input on shared pods
    print_blob=True,    # print a @reproduce_failure line for each failure
)
