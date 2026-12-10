"""Build and drive the `decimal-sweep` executable (Sources/DecimalSweep).

Shared by `sweep_decimal_functions.py` and `generate_decimal_functions.py`. Neither script
draws a random number itself: every argument comes from that executable, which draws from
`SwiftDeterminism`'s `Xoshiro256StarStar` by documented rules (see `SweepDraws.swift`), so the
same seed gives the same arguments on every machine and toolchain.

Needs a Swift 6.4 toolchain on PATH (`source ~/.swiftly/env.sh`).
"""

import subprocess
from pathlib import Path

REPOSITORY = Path(__file__).resolve().parents[2]
PRODUCT = "decimal-sweep"


def build_tool():
    """Build the executable in release mode and return the path to it."""
    subprocess.run(["swift", "build", "-c", "release", "--product", PRODUCT],
                   cwd=REPOSITORY, check=True)
    shown = subprocess.run(["swift", "build", "-c", "release", "--show-bin-path"],
                           cwd=REPOSITORY, check=True, capture_output=True, text=True)
    return Path(shown.stdout.strip()) / PRODUCT


def sweep_lines(binary, function, seed, count):
    """The `function argument... result` lines of one sweep, as lists of words."""
    done = subprocess.run([str(binary), "sweep", function, str(seed), str(count)],
                          check=True, capture_output=True, text=True)
    return [line.split(" ") for line in done.stdout.splitlines() if line]


def argument_lines(binary, function, seed, count):
    """The `function argument...` lines of `decimal-sweep arguments`: the drawn arguments of a distribution
    sweep, as lists of words, without evaluating the function."""
    done = subprocess.run([str(binary), "arguments", function, str(seed), str(count)],
                          check=True, capture_output=True, text=True)
    return [line.split(" ") for line in done.stdout.splitlines() if line]


class DrawServer:
    """A running `decimal-sweep draws` process: the only source of randomness in a generator.

    The mappings from the generator's bits to the values returned here are the ones in
    `SweepDraws.swift`; Python only asks.
    """

    def __init__(self, binary, seed):
        self._process = subprocess.Popen([str(binary), "draws", str(seed)],
                                         stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)

    def _ask(self, request):
        self._process.stdin.write(request + "\n")
        self._process.stdin.flush()
        answer = self._process.stdout.readline().strip()
        if answer == "error" or answer == "":
            raise RuntimeError(f"decimal-sweep refused {request!r}")
        return answer

    def integer(self, low, high):
        """An integer uniform on [low, high]."""
        return int(self._ask(f"integer {low} {high}"))

    def coin(self):
        """True or False with equal probability."""
        return self._ask("coin") == "1"

    def digits(self, count):
        """A numeral of `count` significant digits, as a string with no point."""
        return self._ask(f"digits {count}")

    def fraction(self, count):
        """`count` decimal digits, to read as 0.d1d2..."""
        return self._ask(f"fraction {count}")

    def close(self):
        self._process.stdin.close()
        self._process.wait()
