#!/usr/bin/env python3
"""Build the endgame dictionary that the Sylver Coinage page uses to recommend moves.

Run it from the SylverCoinage folder, which holds the page and its endgame.json:

    python3 tools/build_endgame_dictionary.py                    # positions with up to 24 moves left
    python3 tools/build_endgame_dictionary.py --moves-left 20 --out endgame-20.json

It needs only the Python standard library. Up to 24 moves left takes a few seconds;
up to 30 takes about two minutes.

How it works
------------
Once the numbers named so far have greatest common divisor 1, only finitely many
numbers can still be named. The numbers that can be made from the named ones form a
numerical semigroup S, and the legal moves are its gaps: the positive integers that
are not in S. So the number of moves left is the genus of S. 1 is always a gap, and
whoever names it loses.

A position is lost for the player to move when every move other than 1 leaves the
opponent a position they can win. The position whose only gap is 1 is lost.

Every numerical semigroup of genus g + 1 comes from exactly one semigroup of genus g,
by taking away one of its minimal generators that is larger than its largest gap
(the tree of numerical semigroups). So we go through the tree one genus at a time.
Every move leads to a position with fewer moves left, which is already classified,
so each position is lost exactly when none of its moves leads to a lost position.

A position is kept as a bitmask with bit g set when g is a gap.

The output lists only the lost positions. Any position with at most --moves-left
moves left that is not listed is won, and from a position with one more move left
than that, every move leads to a listed one or a won one, so the page can recommend
moves there too.
"""
import argparse
import json
import time

DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"


def to_base36(n: int) -> str:
    text = ""
    while True:
        n, r = divmod(n, 36)
        text = DIGITS[r] + text
        if n == 0:
            return text


def key(gaps: int) -> str:
    """How the page writes a position: the sum of 2^(g-2) over its gaps g >= 2, in base 36."""
    return to_base36(gaps >> 2)


def after_naming(gaps: int, x: int) -> int:
    """The gaps left after naming x: those that cannot be written as s + k*x with s in S."""
    largest_gap = gaps.bit_length() - 1
    window = (1 << (largest_gap + 1)) - 1          # everything above the largest gap is in S already
    made = window & ~gaps                          # S, up to the largest gap
    step = x
    while step <= largest_gap:                     # adds x, 2x, 3x, ... by doubling the step
        made |= (made << step) & window
        step <<= 1
    return gaps & ~made


def children(gaps: int) -> list:
    """The semigroups one level down the tree: S with one minimal generator x > largest gap taken away."""
    largest_gap = gaps.bit_length() - 1
    nonzero = ~gaps & ~1                           # the nonzero elements of S, as an endless bitmask
    multiplicity = (nonzero & -nonzero).bit_length() - 1   # the smallest of them
    top = largest_gap + multiplicity               # every minimal generator is at most this
    elements = nonzero & ((1 << (top + 1)) - 1)    # the nonzero elements of S, up to top
    sums = 0                                       # elements of S, up to top, that are sums of two
    for a in range(multiplicity, top // 2 + 1):
        if elements >> a & 1:
            sums |= elements << a
    return [gaps | 1 << x for x in range(largest_gap + 1, top + 1) if not sums >> x & 1]


def is_lost(gaps: int, lost: set) -> bool:
    """Lost for the player to move: no move other than 1 leaves the opponent a lost position."""
    x = gaps.bit_length() - 1
    while x > 1:
        if gaps >> x & 1 and after_naming(gaps, x) in lost:
            return False
        x -= 1
    return True


def build(moves_left: int) -> dict:
    """The lost positions with 1 to moves_left moves left, by number of moves left."""
    lost = set()
    by_moves_left = {}
    level = [0b10]                                 # the position whose only gap is 1
    for genus in range(1, moves_left + 1):
        start = time.time()
        found = [gaps for gaps in level if is_lost(gaps, lost)]
        lost.update(found)
        by_moves_left[genus] = sorted(found)
        print(f"{genus:3} moves left: {len(level):9,} positions, {len(found):7,} lost  ({time.time() - start:.1f}s)")
        if genus < moves_left:
            level = [child for gaps in level for child in children(gaps)]
    return by_moves_left


def main() -> None:
    parser = argparse.ArgumentParser(description="Build the Sylver Coinage endgame dictionary.")
    parser.add_argument("--moves-left", type=int, default=24,
                        help="list the lost positions with up to this many moves left (default 24)")
    parser.add_argument("--out", default="endgame.json", help="where to write it (default endgame.json)")
    args = parser.parse_args()
    # A position with g moves left has no gap above 2g - 1, so its key is below 2^(2g - 2). The page
    # works keys out with ordinary JavaScript numbers, which are exact only below 2^53.
    if not 1 <= args.moves_left <= 27:
        parser.error("--moves-left must be between 1 and 27 (the page can't read longer keys exactly)")

    by_moves_left = build(args.moves_left)
    n = args.moves_left
    document = {
        "about": f"Sylver Coinage endgame dictionary: every position with at most {n} moves left that is lost "
                 "for the player to move, with best play by both sides. Once the numbers named so far have "
                 "greatest common divisor 1, the numbers that can be made from them form a numerical semigroup, "
                 "and the legal moves are its gaps, so the number of moves left is its genus. A position is lost "
                 "when every move other than 1 leaves the opponent a position they can win; the position whose "
                 f"only gap is 1 is lost. Any position with at most {n} moves left that is not listed is won. "
                 f"Built by SylverCoinage/tools/build_endgame_dictionary.py.",
        "key": "Positions are grouped by the number of moves left. Each is written as the sum of 2^(g-2) "
               "over its gaps g >= 2 (1 is always a gap), in base 36.",
        "maxMovesLeft": n,
        "losing": {str(g): " ".join(key(gaps) for gaps in found) for g, found in by_moves_left.items()},
    }
    with open(args.out, "w") as file:
        file.write(json.dumps(document, indent=1) + "\n")
    total = sum(len(found) for found in by_moves_left.values())
    print(f"Wrote {total:,} lost positions to {args.out}")


if __name__ == "__main__":
    main()
