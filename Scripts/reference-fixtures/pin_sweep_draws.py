#!/usr/bin/env python3
"""Re-derive, without Swift, the values `DecimalSweepDrawsTests` pins.

    python3 pin_sweep_draws.py

An independent implementation of the draw rules in `Sources/DecimalSweep/SweepDraws.swift`, from
their definitions: SplitMix64 seeding four state words, xoshiro256** (Blackman and Vigna), the
FNV-1a label hash that `DeterministicContext.makeGenerator(for:)` xors into the seed, and the
rejection rule for a bounded integer. It imports no random module. If this prints different
numbers from the ones in the test, one of the two implementations is wrong.
"""

MASK = (1 << 64) - 1


def splitmix64(state):
    """Yield SplitMix64 outputs for a starting state."""
    while True:
        state = (state + 0x9E3779B97F4A7C15) & MASK
        z = state
        z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & MASK
        z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & MASK
        yield z ^ (z >> 31)


def rotl(value, amount):
    return ((value << amount) | (value >> (64 - amount))) & MASK


def fnv1a64(text):
    value = 0xCBF29CE484222325
    for byte in text.encode("utf-8"):
        value ^= byte
        value = (value * 0x00000100000001B3) & MASK
    return value


class Stream:
    """xoshiro256** seeded as `Xoshiro256StarStar(seed: seed ^ fnv1a64(label))`."""

    def __init__(self, seed, label):
        mixer = splitmix64(seed ^ fnv1a64(label))
        self.s = [next(mixer) for _ in range(4)]

    def word(self):
        s = self.s
        result = (rotl((s[1] * 5) & MASK, 7) * 9) & MASK
        t = (s[1] << 17) & MASK
        s[2] ^= s[0]
        s[3] ^= s[1]
        s[1] ^= s[2]
        s[0] ^= s[3]
        s[2] ^= t
        s[3] = rotl(s[3], 45)
        return result

    def below(self, bound):
        threshold = ((1 << 64) - bound) % bound     # 2^64 mod bound
        while True:
            word = self.word()
            if word >= threshold:
                return word % bound

    def integer(self, low, high):
        return low + self.below(high - low + 1)

    def coin(self):
        return self.below(2) == 1

    def digits(self, count):
        text = str(1 + self.below(9))
        for _ in range(count - 1):
            text += str(self.below(10))
        return text


if __name__ == "__main__":
    raw = Stream(20261209, "exp")
    print("first three raw words of seed 20261209, label exp:",
          [f"0x{raw.word():016X}" for _ in range(3)])
    bounded = Stream(20261209, "exp")
    print("below(10) x8:", [bounded.below(10) for _ in range(8)])
    argument = Stream(20261209, "exp")
    body = argument.digits(34)
    exponent = argument.integer(-3, 0)
    negative = argument.coin()
    print("first exp argument:", ("-" if negative else "") + body[0] + "." + body[1:] + "e" + str(exponent))
    again = Stream(7, "gamma")
    print("integer(1...220) x4 of seed 7, label gamma:", [again.integer(1, 220) for _ in range(4)])
