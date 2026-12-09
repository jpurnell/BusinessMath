#!/usr/bin/env python3
"""Reference values for RealDecimal128's elementary functions, from mpmath.

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    python3 -m venv .venv && .venv/bin/pip install -r requirements-decimal.txt
    .venv/bin/python generate_decimal_functions.py

Writes Tests/BusinessMathTests/Fixtures/decimalFunctions.json, and decimalKernels.json beside
it: the internal pieces `sinPi`, `sineSeries` and `cosineSeries`, which no public function exposes
yet but which the gamma reflection formula and the future trigonometric functions rest on.

Each case is a function name, one or two arguments as decimal numerals, and the function's
value correctly rounded to 34 significant digits (round half to even), which is what an IEEE
754 decimal128 result would be if the function were correctly rounded. mpmath works at 90
digits here, so the 34-digit value is not in doubt unless the true value lies within 1e-56
of a rounding boundary; `_rounded` refuses a case that does.

The arguments are not a uniform sample. They are chosen where the implementation changes
method, because that is where it can be wrong while a sample of ordinary values is right:

- `exp`: both sides of each reduction by a multiple of ln 10, tiny and huge arguments.
- `log`: mantissas either side of sqrt(10), where the centring changes the exponent; values
  within 1e-30 of one, where the logarithm is small; exponents out to 1e6000.
- `expm1`, `log1p`, `sinh`, `tanh`, `atanh`: either side of the argument at which the series
  hands over to the exponential or the logarithm, and arguments down to 1e-30.
- whole-number powers: `(1 + r)^n` for short rates and for 34-digit rates, at n of 12, 120,
  360 and 10950, so both the exact repeated squaring and the fall-back are exercised.
- `pow`: results from 1e-300 to 1e300, where an error in the logarithm is multiplied.

- `erf`, `erfc`: either side of 6, where the series gives way to the continued fraction;
  arguments down to 1e-6170 (where the result is subnormal) and out to 119.2313, where `erfc`
  underflows to zero; 8.73, past which `erf` rounds to one.
- `gamma`, `logGamma`: either side of 80, where the argument is no longer shifted up before
  Stirling's series; within 1e-30 of 1 and 2, the zeros of `logGamma`; within 1e-30 of the
  negative integers, where the reflection formula meets a pole; out to 2124.5, where `gamma`
  overflows, and to 1e6140 for `logGamma`.

A value below 1e-6143 is subnormal in decimal128, which keeps fewer than 34 digits, so it is
rounded to a multiple of 1e-6176; a value that rounds to zero is left out.

`WORST` holds the arguments with the largest errors that sweeps have found for each function. The
first entry of each function (and, for `erf`, `erfc`, `gamma` and `logGamma`, the first four) come
from sweeps run on 2026-12-08 and 2026-12-09 with Python's `random`, which cannot be reproduced;
they are kept because an argument is just a numeral and they are known to be hard. The later
entries are the three largest errors of the committed, reproducible sweep
(`sweep_decimal_functions.py --worst 3`, seed 20261209, 10,000 arguments per function). A random
sample of a few dozen does not reach those, and the test's ceilings are only as honest as the worst
case the fixture contains.

Every random choice comes from the `decimal-sweep draws` executable (see `decimal_sweep_tool.py`),
seeded with the literal `SEED` below, so a regeneration that changes nothing produces no diff.
"""

import hashlib
import json
import sys
from pathlib import Path

import mpmath
from mpmath import mp, mpf

sys.path.insert(0, str(Path(__file__).resolve().parent))
import decimal_sweep_tool  # noqa: E402

mp.dps = 90

# Every random choice below is asked of the `decimal-sweep draws` executable, which draws from
# SwiftDeterminism's Xoshiro256StarStar by documented rules (Sources/DecimalSweep/SweepDraws.swift).
# This script imports no random module, so a regeneration with an unchanged generator and seed
# writes identical files on any machine. The executable is built when the script starts.
SEED = 20261208
RNG = decimal_sweep_tool.DrawServer(decimal_sweep_tool.build_tool(), SEED)

OUTPUT = (Path(__file__).resolve().parents[2]
          / "Tests" / "BusinessMathTests" / "Fixtures" / "decimalFunctions.json")


KERNEL_OUTPUT = OUTPUT.with_name("decimalKernels.json")


def _rounded(value):
    """`value` rounded half to even to 34 significant digits, or to a multiple of 1e-6176 if
    that is coarser, as `<digits>e<exponent>`; `None` if it rounds to zero."""
    sign = "-" if value < 0 else ""
    magnitude = abs(value)
    exponent = int(mpmath.floor(mpmath.log10(magnitude)))
    quantum = max(exponent - 33, -6176)
    scaled = magnitude * mpf(10) ** (-quantum)
    if scaled >= mpf(10) ** 34:
        exponent += 1
        quantum = max(exponent - 33, -6176)
        scaled = magnitude * mpf(10) ** (-quantum)
    whole = int(mpmath.floor(scaled))
    fraction = scaled - whole
    distance = abs(fraction - mpf("0.5"))
    if distance < mpf(10) ** -20:
        raise ValueError(f"{value} is too close to a rounding boundary to settle at 90 digits")
    if fraction > mpf("0.5"):
        whole += 1
    if whole == 0:
        return None
    if whole == 10 ** 34:
        whole = 10 ** 33
        quantum += 1
    return f"{sign}{whole}e{quantum}"


def _random(low, high, digits=34, sign=1):
    """A numeral with `digits` significant digits and a decimal exponent in [low, high]."""
    body = RNG.digits(digits)
    exponent = RNG.integer(low, high)
    negative = sign < 0 or (sign == 0 and RNG.coin())
    return f"{'-' if negative else ''}{body[0]}.{body[1:] or '0'}e{exponent}"


def _short(low, high, sign=1):
    return _random(low, high, digits=RNG.integer(1, 6), sign=sign)


def _near(center, sign=0):
    """A 34-digit numeral within a few percent of `center`, to straddle a method change."""
    offset = mpf(RNG.integer(-10 ** 6, 10 ** 6)) / mpf(10) ** 8
    value = mpf(center) * (1 + offset)
    if sign < 0 or (sign == 0 and RNG.coin()):
        value = -value
    return mpmath.nstr(value, 34, strip_zeros=False)


LN10 = mpmath.log(10)
N = 24

ARGUMENTS = {
    "exp": ([(_random(-3, 0, sign=0),) for _ in range(N)]
            + [(_random(1, 3, sign=0),) for _ in range(N)]
            + [(_short(-2, 1, 0),) for _ in range(N)]
            + [(_near(LN10 * (k + mpf("0.5"))),) for k in (0, 1, 7, 100, 3000) for _ in range(4)]
            + [(_random(-30, -10, sign=0),) for _ in range(6)]
            + [("14100",), ("-14100",), ("1",), ("-1",)]),
    "expMinusOne": ([(_random(-30, -1, sign=0),) for _ in range(N)]
                    + [(_random(0, 1, sign=0),) for _ in range(N)]
                    + [(_near("1.2"),) for _ in range(12)]),
    "log": ([(_random(-1, 0),) for _ in range(N)]
            + [(_random(-30, 30),) for _ in range(N)]
            + [(_random(-6000, 6000),) for _ in range(N)]
            + [(_short(-3, 6),) for _ in range(N)]
            + [(_near(mpmath.sqrt(10), sign=1),) for _ in range(12)]
            + [(_near(1 / mpmath.sqrt(10), sign=1),) for _ in range(12)]
            + [(f"1.{'0' * k}1",) for k in (1, 5, 12, 20, 30)]
            + [(f"0.{'9' * k}",) for k in (2, 6, 13, 21, 31)]
            + [("2",), ("10.00000000000000000000000000000001",)]),
    "logOnePlus": ([(_random(-30, -1, sign=0),) for _ in range(N)]
                   + [(_random(0, 5),) for _ in range(N)]
                   + [(_near("2.2", sign=1),) for _ in range(8)]
                   + [(_near("0.68", sign=-1),) for _ in range(8)]),
    "log10": ([(_random(-30, 30),) for _ in range(N)] + [(_short(-3, 6),) for _ in range(N)]),
    "log2": ([(_random(-30, 30),) for _ in range(N)] + [(_short(-3, 6),) for _ in range(N)]),
    "exp10": ([(_random(-3, 2, sign=0),) for _ in range(N)] + [(_short(-2, 2, 0),) for _ in range(12)]),
    "pow": ([(_random(-1, 1), _random(-1, 1, sign=0)) for _ in range(N)]
            + [(_short(-1, 1), _short(-1, 1, 0)) for _ in range(N)]
            + [(_random(-2, 2), _random(1, 2, sign=0)) for _ in range(N)]
            + [(_random(-3000, 3000), _random(-1, 0, sign=0)) for _ in range(12)]),
    "wholePower": ([(_random(0, 0), str(RNG.integer(2, 8))) for _ in range(N)]
                   + [(f"1.{RNG.integer(1, 99999):06d}", str(n)) for n in (12, 60, 120, 360, 3650, 10950) for _ in range(4)]
                   + [("1.000" + "".join(str(RNG.integer(0, 9)) for _ in range(30)), str(n)) for n in (12, 360, 10950) for _ in range(4)]
                   + [(_random(-1, 1, sign=0), str(RNG.integer(-400, 400))) for _ in range(N)]),
    "root": ([(_random(-5, 20), str(RNG.integer(3, 12))) for _ in range(N)]
             + [(_short(0, 6), str(RNG.integer(3, 12))) for _ in range(N)]),
    "sinh": ([(_random(-30, -1, sign=0),) for _ in range(N)] + [(_random(0, 1, sign=0),) for _ in range(N)]
             + [(_near("1.2"),) for _ in range(12)]),
    "cosh": ([(_random(-3, 1, sign=0),) for _ in range(N)] + [(_near("1.2"),) for _ in range(12)]),
    "tanh": ([(_random(-30, -1, sign=0),) for _ in range(N)] + [(_random(0, 1, sign=0),) for _ in range(N)]
             + [(_near("0.6"),) for _ in range(12)]),
    "asinh": ([(_random(-30, 0, sign=0),) for _ in range(N)] + [(_random(1, 30, sign=0),) for _ in range(N)]),
    "acosh": ([(_random(0, 0),) for _ in range(N)]
              + [(f"1.{RNG.integer(1, 10 ** 12):015d}",) for _ in range(N)]
              + [(_random(1, 30),) for _ in range(N)]),
    "atanh": ([(_random(-30, -1, sign=0),) for _ in range(N)]
              + [(f"0.{RNG.integer(9 * 10 ** 11, 10 ** 12 - 1)}",) for _ in range(N)]
              + [(_near("0.52"),) for _ in range(12)]),
}


def _between(low, high):
    """A 34-digit numeral uniform on [low, high]."""
    unit = mpf(int(RNG.fraction(34))) / mpf(10) ** 34
    return mpmath.nstr(mpf(low) + (mpf(high) - mpf(low)) * unit, 34, strip_zeros=False)


def _numeral(value):
    """`value` as a 34-digit numeral."""
    return mpmath.nstr(value, 34, strip_zeros=False)


def _around(center, offsets):
    """Numerals `center + offset` for each decimal offset, written exactly."""
    return [(_numeral(mpf(center) + mpf(offset)),) for offset in offsets]


TINY = ["1e-30", "-1e-30", "1e-33", "-1e-33"]
INTEGERS = [str(n) for n in list(range(1, 41)) + [50, 79, 80, 81, 100, 170, 171, 172, 500, 1000, 2000, 2100, 2124]]
NEGATIVE_INTEGER_OFFSETS = ["1e-33", "-1e-33", "1e-20", "-1e-20", "1e-9", "-1e-9", "0.001", "-0.001"]
SWITCH = ["79.99999999999999999999999999999999", "80", "80.00000000000000000000000000000001"]

ARGUMENTS.update({
    "erf": ([(_random(-30, -1, sign=0),) for _ in range(N)]
            + [(_random(-6100, -40, sign=0),) for _ in range(12)]
            + [("1.5e-6170",), ("-1.5e-6170",), ("3e-6175",), ("1e-6176",)]
            + [(_random(-1, 0, sign=0),) for _ in range(N)]
            + [(_random(0, 0, sign=0),) for _ in range(N)]
            + [(_short(-1, 1, 0),) for _ in range(12)]
            + [(_near("6"),) for _ in range(12)]
            + [("5.999999999999999999999999999999999",), ("6",), ("6.000000000000000000000000000000001",), ("-6",)]
            + [(_near("8.73"),) for _ in range(12)]
            + [("9.5",), ("-9.5",), ("30",), ("1e10",), ("-1e100",)]),
    "erfc": ([(_random(-1, 1, sign=-1),) for _ in range(N)]
             + [(_near("-6"),) for _ in range(8)]
             + [("-7",), ("-10",), ("-30",), ("-1e5",)]
             + [(_random(-40, -1, sign=0),) for _ in range(N)]
             + [(_random(-1, 0),) for _ in range(N)]
             + [(_random(0, 0),) for _ in range(N)]
             + [(_short(-1, 1),) for _ in range(12)]
             + [(_near("6"),) for _ in range(12)]
             + [("5.999999999999999999999999999999999",), ("6",), ("6.000000000000000000000000000000001",)]
             + [(_random(0, 1),) for _ in range(N)]
             + [(_near("30"),) for _ in range(8)]
             + [(_near("119.2"),) for _ in range(8)]
             + [("100",), ("119",), ("119.2",), ("119.23",), ("119.2313",), ("119.2314",)]
             + [("1e10",), ("1e100",)]),
    "gamma": ([(n,) for n in INTEGERS]
              + [(_random(-30, -1),) for _ in range(N)]
              + [(_random(-6143, -40),) for _ in range(8)]
              + [("1e-6143",), ("1e-6140",)]
              + [(_random(-1, 0),) for _ in range(N)]
              + [(_random(0, 1),) for _ in range(N)]
              + [(_random(1, 2),) for _ in range(N)]
              + [(_short(-1, 3),) for _ in range(N)]
              + [(_numeral(1 + mpf(d)),) for d in ("1e-30", "-1e-30", "1e-33", "1e-10", "-1e-10")]
              + [(_numeral(2 + mpf(d)),) for d in ("1e-30", "-1e-30", "1e-33", "1e-10", "-1e-10")]
              + [("0.5",), ("1.5",), ("2.5",), ("0.1",)]
              + [(_near("80", sign=1),) for _ in range(12)] + [(x,) for x in SWITCH]
              + [(_random(2, 2),) for _ in range(N)]
              + [(_random(3, 3),) for _ in range(12)]
              + [("2124.5",), ("2124.54",), ("2124.549",), ("2124.5499",), ("2100.5",)]
              + [(_random(-1, 0, sign=-1),) for _ in range(N)]
              + [(_random(0, 1, sign=-1),) for _ in range(N)]
              + [(_random(1, 2, sign=-1),) for _ in range(N)]
              + [(_random(3, 3, sign=-1),) for _ in range(12)]
              + [(_numeral(-n + mpf(d)),) for n in (1, 2, 3, 7, 20, 79, 80, 81, 1000, 2000) for d in NEGATIVE_INTEGER_OFFSETS]
              + [("-1e-30",), ("-1e-300",), ("-1e-6000",)]
              + [(_near("-80", sign=-1),) for _ in range(8)]
              + [("-2124.5",), ("-2150.5",), ("-2170.5",), ("-2180.5",), ("-2190.5",), ("-2200.5",), ("-2150.25",)]),
    "logGamma": ([(n,) for n in INTEGERS]
                 + [(_random(-30, -1),) for _ in range(N)]
                 + [(_random(-6143, -40),) for _ in range(8)]
                 + [(_random(-1, 0),) for _ in range(N)]
                 + [(_random(0, 1),) for _ in range(N)]
                 + [(_random(1, 2),) for _ in range(N)]
                 + [(_short(-1, 3),) for _ in range(N)]
                 + [(_numeral(1 + mpf(d)),) for d in ("1e-30", "-1e-30", "1e-33", "-1e-33", "1e-20", "-1e-20", "1e-10", "-1e-10", "0.1", "-0.1")]
                 + [(_numeral(2 + mpf(d)),) for d in ("1e-30", "-1e-30", "1e-33", "-1e-33", "1e-20", "-1e-20", "1e-10", "-1e-10", "0.1", "-0.1")]
                 + [("0.5",), ("1.5",), ("2.5",), ("0.1",)]
                 + [(_near("80", sign=1),) for _ in range(12)] + [(x,) for x in SWITCH]
                 + [(_random(2, 3),) for _ in range(N)]
                 + [(_random(4, 6000),) for _ in range(N)]
                 + [("1e10",), ("1e30",), ("1e100",), ("1e1000",), ("1e6000",), ("5e6139",), ("1e6140",)]
                 + [(_random(-1, 0, sign=-1),) for _ in range(N)]
                 + [(_random(0, 1, sign=-1),) for _ in range(N)]
                 + [(_random(1, 2, sign=-1),) for _ in range(N)]
                 + [(_random(3, 3, sign=-1),) for _ in range(12)]
                 + [(_numeral(-n + mpf(d)),) for n in (1, 2, 3, 7, 20, 79, 80, 81, 1000, 2000) for d in NEGATIVE_INTEGER_OFFSETS]
                 + [("-1e-30",), ("-1e-300",), ("-1e-6000",)]
                 + [(_near("-80", sign=-1),) for _ in range(8)]
                 + [("-2.4570247382208005860",), ("-2.7476826467274126920",), ("-1e10",), ("-1.5e30",), ("-1e1000000",)]),
})

WORST = {
    "exp": [("8.e-2",), ("17.15932019753392323290093418396527",), ("5.376480047439898991313214337245156e-12",), ("0.080",)],
    "expMinusOne": [("-3.146411554981382375817305864085574e0",), ("2.386017967762821600159322524245570",), ("2.385341320297373947953587707921040",), ("2.379910907711968182042464458450755",), ("-1.193213796",), ("-1.18823496",), ("1.191707220",), ("-1.190814408",)],
    "log": [("1.3e1",), ("6.616740183274397021046285995090834e-5",), ("0.00492",), ("0.051203",)],
    "logOnePlus": [("2.980473531798250928720007346784818e3",), ("9.830526742439897941645284516708554",), ("9.862749250908079407886046829744991",), ("9.921483653874556192441065985980696",)],
    "log10": [("4.73e0",), ("0.2935386759928570824643784606065474",), ("3.59",), ("8.7",)],
    "log2": [("6.30e-2",), ("0.00857668",), ("13",)],
    "exp10": [("2.672640689273514207261759976130096e2",), ("-0.002491382553742885706818257494252917",), ("7.532788331815397306555113005454048",), ("959.0075207445472194584278314912923",)],
    "pow": [("1.467e0", "-8.10e-1",), ("69.3", "-0.60",), ("0.04462764913814068480677474697555496", "994.6204827193247640567999041641271",), ("2.287513111453086708736873043879244e-2886", "-0.1437754512393013788789363815850795",)],
    "wholePower": [("9.620291139308355674154547297156224e0", "6",), ("1.089304", "10950",), ("3.031299518782713645028122317974120", "8",), ("1.070697", "10950",)],
    "root": [("8.85e5", "11",), ("3.2e+4", "9",), ("37577065.56950907188200526276853415", "10",), ("1.109161870048840569602833837183886e+17", "9",)],
    "sinh": [("-3.519223890387470264891437053064018e0",), ("44.46870999776905181811933897010481",), ("-30.81563449215653041912924908237262",), ("6.159880618002001869976332804374017e-9",)],
    "cosh": [("1.130427434916834826657696831879212e-1",), ("1.642968658643574966429104854489656",), ("54.90731285011031096637627082944679",), ("0.3539772585098553629126922930586658",)],
    "tanh": [("-6.862409028432438870608734084090377e-1",), ("0.8711468307403909774078735778841948",), ("-0.6600997298890644391138937406908632",), ("-0.9313121098143264284296395160955412",)],
    "asinh": [("9.796035397927225161252180259007792e-2",), ("0.09635551912573285390401586134334896",), ("-0.09610299548698045374677913597984862",), ("-0.09951981853135046351526508296419262",)],
    "acosh": [("1.427494006819864588656744574736499e0",), ("1.447457964730452317962576367276786",), ("1.000049628425349",), ("1.313713905959524881762478099773035",)],
    "atanh": [("6.630143059498741925745846470059173e-1",), ("0.7235978417151085780882661049063882",), ("-0.5242702972",), ("-0.5241770976",)],
    "erf": [("1.851719603725282310795683096644075e-1128",), ("7.447789754176042116768367593913552e0",), ("-6.488817260324426011318506333578036e-4824",), ("6.144133866532064409381618740410991e0",), ("-6.128822461263403283725841087549152",), ("8.7312707388",), ("4.854435921255316376859005538533136",)],
    "erfc": [("1.140726377288833130248554598152610e2",), ("-7.951327143382751026222665292398895e0",), ("1.224213775447647648421494989164997e1",), ("1.009578636193562115725989247274674e0",), ("-4.231470769264882423983531321521669",), ("-0.62932694901987045221543389499180",), ("-6.05173998",)],
    "gamma": [("9.996035162110165392951588158869796e-2720",), ("-1.012000000000000000000000200000000e3",), ("5.894550139867851118494277353610955e-1",), ("-3.455293525761910615845359091214051e1",), ("80.58261680",), ("4.729361287826040490578219353770792e-879",), ("7.138825208107861601195545722633440e-1792",)],
    "logGamma": [("8.514027410452266446169299749969772e-2",), ("1.441001127168645340680295978686743e3",), ("-7.000000000000000000000100000000000e1",), ("-3.582287114365319872913104210654933e-1",), ("-69.06277093668652543760337577291583",), ("-79.77658080",), ("60.86418417517195651391284614292079",)],
}

SINE_PI_OFFSETS = ["1e-33", "-1e-33", "1e-20", "-1e-20", "1e-9", "-1e-9", "0.001", "-0.001"]

KERNEL_ARGUMENTS = {
    # sin(pi x) for a non-integer x: tiny, ordinary, near a whole number, and large.
    "sinPi": ([(_random(-30, -1, sign=0),) for _ in range(N)]
              + [(_random(-1, 1, sign=0),) for _ in range(N)]
              + [(_random(2, 5, sign=0),) for _ in range(12)]
              + [(_numeral(n + mpf(d)),) for n in (-1000, -7, -1, 0, 1, 2, 3, 80, 1000) for d in SINE_PI_OFFSETS]
              + [("0.5",), ("-0.5",), ("0.25",), ("1.5",), ("0.49999999999999999999999999999999",)]),
    # sin(t)/t for 0 < t <= pi/2, the range the kernel is given.
    "sineSeries": ([(_random(-30, -2),) for _ in range(N)] + [(_between("0.01", "1.5707963"),) for _ in range(2 * N)]
                   + [("1.570796326794896619231321691639751",), ("1.5",), ("1",), ("0.5",)]),
    # cos(t) for 0 <= t <= 1, the range the kernel is given.
    "cosineSeries": ([(_random(-30, -2),) for _ in range(N)] + [(_between("0.01", "1"),) for _ in range(2 * N)]
                     + [("1",), ("0.5",), ("0.9999999999999999999999999999999999",)]),
}

KERNELS = {
    "sinPi": mpmath.sinpi,
    "sineSeries": lambda t: mpmath.sin(t) / t,
    "cosineSeries": mpmath.cos,
}

FUNCTIONS = {
    "exp": mpmath.exp,
    "expMinusOne": mpmath.expm1,
    "log": mpmath.log,
    "logOnePlus": mpmath.log1p,
    "log10": mpmath.log10,
    "log2": lambda x: mpmath.log(x, 2),
    "exp10": lambda x: mpf(10) ** x,
    "pow": lambda x, y: x ** y,
    "wholePower": lambda x, n: x ** int(n),
    "root": lambda x, n: mpmath.root(x, int(n)),
    "sinh": mpmath.sinh,
    "cosh": mpmath.cosh,
    "tanh": mpmath.tanh,
    "asinh": mpmath.asinh,
    "acosh": mpmath.acosh,
    "atanh": mpmath.atanh,
    "erf": mpmath.erf,
    "erfc": mpmath.erfc,
    "gamma": mpmath.gamma,
    "logGamma": lambda x: mpmath.loggamma(x) if x > 0 else mpmath.log(abs(mpmath.gamma(x))),
}


def kernels():
    cases = []
    for name, arguments in KERNEL_ARGUMENTS.items():
        for argument in arguments:
            value = KERNELS[name](*[mpf(a) for a in argument])
            if value == 0:
                continue
            cases.append({"function": name, "x": argument[0], "value": _rounded(value)})
    payload = {
        "name": "decimalKernels",
        "reference": f"mpmath {mpmath.__version__} at mp.dps = 90, rounded half-even to 34 digits",
        "note": "value is the correctly rounded decimal128 result; x is an exact numeral",
        "cases": cases,
    }
    text = json.dumps(payload, indent=1, sort_keys=True) + "\n"
    KERNEL_OUTPUT.write_text(text)
    print(f"// wrote {KERNEL_OUTPUT.name}: {len(cases)} cases, sha256 {hashlib.sha256(text.encode()).hexdigest()}")


def main():
    cases = []
    for name, arguments in ARGUMENTS.items():
        for argument in arguments + WORST[name]:
            try:
                value = FUNCTIONS[name](*[mpf(a) for a in argument])
            except (ValueError, ZeroDivisionError):
                continue
            if isinstance(value, mpmath.mpc) or not mpmath.isfinite(value) or value == 0:
                continue
            if abs(value) > mpf("9.999999999999999999999999999999999e6144"):
                continue
            rounded = _rounded(value)
            if rounded is None:
                continue
            case = {"function": name, "x": argument[0], "value": rounded}
            if len(argument) > 1:
                case["y"] = argument[1]
            cases.append(case)
    payload = {
        "name": "decimalFunctions",
        "reference": f"mpmath {mpmath.__version__} at mp.dps = 90, rounded half-even to 34 digits",
        "note": "value is the correctly rounded decimal128 result; x and y are exact numerals",
        "cases": cases,
    }
    text = json.dumps(payload, indent=1, sort_keys=True) + "\n"
    OUTPUT.write_text(text)
    print(f"// wrote {OUTPUT.name}: {len(cases)} cases, sha256 {hashlib.sha256(text.encode()).hexdigest()}")


if __name__ == "__main__":
    main()
    kernels()
