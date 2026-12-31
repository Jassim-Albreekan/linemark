"""Merges several ranked lists into one (Reciprocal Rank Fusion)."""

from collections.abc import Hashable, Sequence


def fuse(rankings: Sequence[Sequence[Hashable]], k: int = 60) -> list[Hashable]:
    """score = sum of 1 / (k + rank). Only the position counts, so the two kinds of search scores, which
    cannot be compared, never have to be. An item that is good in both lists beats one that is top in one."""
    scores: dict[Hashable, float] = {}
    for ranking in rankings:
        for rank, item in enumerate(ranking, start=1):
            scores[item] = scores.get(item, 0) + 1 / (k + rank)
    return sorted(scores, key=scores.get, reverse=True)
