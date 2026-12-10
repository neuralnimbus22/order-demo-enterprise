"""Split an amount of money into equal shares that add up exactly.

Two versions of the same function:

- split_fixed hands out the leftover cents one by one. The shares always add
  up to the total and differ by at most one cent.
- split_buggy rounds each share on its own. It looks right for most inputs,
  but the shares do not always add up. The property tests find an input where
  they don't, and shrink it to the smallest one.

MONEY_IMPL picks the version that split() uses: "fixed" (the default) or "buggy".
"""
import os


def split_fixed(total_cents: int, parts: int) -> list[int]:
    if parts <= 0:
        raise ValueError("parts must be at least 1")
    base, extra = divmod(total_cents, parts)
    return [base + 1 if i < extra else base for i in range(parts)]


def split_buggy(total_cents: int, parts: int) -> list[int]:
    if parts <= 0:
        raise ValueError("parts must be at least 1")
    share = round(total_cents / parts)
    return [share] * parts


def split(total_cents: int, parts: int) -> list[int]:
    if os.environ.get("MONEY_IMPL", "fixed") == "buggy":
        return split_buggy(total_cents, parts)
    return split_fixed(total_cents, parts)
