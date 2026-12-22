#!/usr/bin/env python3
"""Which `DistributionMyerson<Double>` values moved when `z` was taken from the tail, and whether each moved toward the true
value (2026-12-22).

`DoubleSamplingPinTests` pins `Myerson(low: 1, mode: 3, high: 10)` (probability 0.9) by bit pattern. The initialiser used to form
`z = Φ⁻¹(1 - (1 - p)/2)`, which rounds `1 - (1 - p)/2` to 0.95 before the quantile mirrors it back to the tail as
`1 - 0.95 = 0.050000000000000044`; it now takes `z = -Φ⁻¹((1 - p)/2)` at the exact `0.04999999999999998889...`. (The other two
changes of that commit, `b - 1` from the exact arm difference and `1 + d` in two words below one half, change no draw or
quantile: `b` is 3.5 exactly, and the quantile never forms `1 + d`. The density and distribution function at 0.3, 0.5 and 1, where
`1 + d` is 0.036, 0.11 and 0.29, take the two-word path, so those six values carry both changes.) `z` moved by about 1.5 units in its
last place, and every quantile, draw, density and distribution value goes through it.

The table is every probe value (the 200 draws of seed 20261210 with the uniform each was given, the density and the distribution
function at the 10 grid points and the quantile at the 7 grid probabilities), with the old and new bit patterns, recorded from the
two versions of the code running the same probe (a test that calls `next(using:)` on the pinned generator and records the uniform
from a second generator of the same seed, run before and after the change). This script checks that each column reproduces the
recorded digests, measures every moved value against mpmath at 60 digits at the exact `Double` argument, and prints the
distance from the true value in units in the last place of the true value and which is nearer.

    PYTHONPATH=<mpmath> python3 myerson_pin_change.py

It draws nothing. Exit status 1 if a column misses its recorded digest.
"""

import struct
import sys

import mpmath
from mpmath import mp, mpf

mp.dps = 60

LOW, MODE, HIGH = mpf(1), mpf(3), mpf(10)
PROBABILITY = mpf(0.9)  # the Double nearest 0.9, exactly as the initialiser holds it
OLD_PIN = (0x81758f403c5251de, 0x299b00c5a9bd5fe8)
NEW_PIN = (0x382193a20e9c7c6e, 0xfa153821c5ca3ea4)

# (what, argument bits: the uniform of a draw or the grid point, old value bits, new value bits)
VALUES = [
    ("draw 1", 0x3fd74c2e11bfb109, 0x4002c9cc26eb3592, 0x4002c9cc26eb3592),
    ("draw 2", 0x3fedd4adfd2ce8f2, 0x4021da2e0ac26f0c, 0x4021da2e0ac26f0a),
    ("draw 3", 0x3fe2a5ac98910c66, 0x400bdcc816aacd58, 0x400bdcc816aacd58),
    ("draw 4", 0x3feee5811ad69788, 0x4026c605a14ca420, 0x4026c605a14ca41c),
    ("draw 5", 0x3fe738d30e83cb92, 0x40127c51136abc69, 0x40127c51136abc68),
    ("draw 6", 0x3fcac3a3158994ee, 0x3ffb61e1fcaca158, 0x3ffb61e1fcaca159),
    ("draw 7", 0x3fdda6104024bd91, 0x40067b0ac2837fd9, 0x40067b0ac2837fd9),
    ("draw 8", 0x3fd6a50ab7f084f7, 0x40026f42f1673736, 0x40026f42f1673737),
    ("draw 9", 0x3fe08fc40375ad0e, 0x4008c371bc37f0db, 0x4008c371bc37f0db),
    ("draw 10", 0x3fe00074c467056e, 0x4008009c0db359a2, 0x4008009c0db359a2),
    ("draw 11", 0x3fee8ddce39697b6, 0x4024bd4855316b2e, 0x4024bd4855316b2c),
    ("draw 12", 0x3feeb79a2667f8ba, 0x4025a0fb7649d0c6, 0x4025a0fb7649d0c2),
    ("draw 13", 0x3f51ff308a61dd00, 0x3fde32186f3e1240, 0x3fde32186f3e1248),
    ("draw 14", 0x3fe4dad8f16b470a, 0x400fbf0961c2c06a, 0x400fbf0961c2c069),
    ("draw 15", 0x3fc5c023a3563b7e, 0x3ff8db0f69331eec, 0x3ff8db0f69331eed),
    ("draw 16", 0x3fbd4be2b77ec604, 0x3ff51e164bc012ee, 0x3ff51e164bc012f0),
    ("draw 17", 0x3fc2940a12e1876e, 0x3ff738a184d09339, 0x3ff738a184d0933b),
    ("draw 18", 0x3fea7ef415e74180, 0x4017d376f1fed4c2, 0x4017d376f1fed4c0),
    ("draw 19", 0x3febd6f35f58a5c2, 0x401b35e5c67f1f38, 0x401b35e5c67f1f35),
    ("draw 20", 0x3f8d9361f636ce20, 0x3fe75d5fe6f95474, 0x3fe75d5fe6f95474),
    ("draw 21", 0x3fbb4f760fd91004, 0x3ff490a9b94b5ef9, 0x3ff490a9b94b5efb),
    ("draw 22", 0x3fec93613ba22624, 0x401da7d3981e1e4f, 0x401da7d3981e1e4e),
    ("draw 23", 0x3fe9c7de37e2ce3c, 0x401664d8a2873a08, 0x401664d8a2873a06),
    ("draw 24", 0x3f9e1ba611c93ff0, 0x3feba544563a8760, 0x3feba544563a8764),
    ("draw 25", 0x3fc3096efa76b35a, 0x3ff775cf89e5a948, 0x3ff775cf89e5a949),
    ("draw 26", 0x3fef533049cd5456, 0x402ab6e05890c10b, 0x402ab6e05890c107),
    ("draw 27", 0x3fe45430f02d0664, 0x400ec02e9a2cf458, 0x400ec02e9a2cf458),
    ("draw 28", 0x3fe147a877a6d7a4, 0x4009c7d25b286100, 0x4009c7d25b286100),
    ("draw 29", 0x3f9feeb07e8b1750, 0x3fec11f4f1681934, 0x3fec11f4f1681934),
    ("draw 30", 0x3fcad35e31728aaa, 0x3ffb69c1a10e4c78, 0x3ffb69c1a10e4c78),
    ("draw 31", 0x3faea40fb0c9bd58, 0x3ff0e53bd5f5245c, 0x3ff0e53bd5f5245e),
    ("draw 32", 0x3fd9fc7f9cef2c7f, 0x40044a355fac352e, 0x40044a355fac352e),
    ("draw 33", 0x3fee66ac9cc24f1a, 0x4024013db41d8b6e, 0x4024013db41d8b6a),
    ("draw 34", 0x3fbe65edaa2b8cd4, 0x3ff56b7188596a04, 0x3ff56b7188596a04),
    ("draw 35", 0x3fbc7f551d7fc2bc, 0x3ff4e58278b8da24, 0x3ff4e58278b8da26),
    ("draw 36", 0x3fed2576b4317786, 0x4020021740fb0244, 0x4020021740fb0242),
    ("draw 37", 0x3fd3822a8d47de79, 0x4000c87a11e6b87f, 0x4000c87a11e6b880),
    ("draw 38", 0x3fd4eaa1d6bdd6b3, 0x4001840bcb9fb513, 0x4001840bcb9fb514),
    ("draw 39", 0x3fe6f83d558e0718, 0x40122c0720c7cec6, 0x40122c0720c7cec6),
    ("draw 40", 0x3fd23b9cfa074bd1, 0x4000211a95f876e4, 0x4000211a95f876e5),
    ("draw 41", 0x3fc4804916a0092a, 0x3ff8377cac361f04, 0x3ff8377cac361f06),
    ("draw 42", 0x3fe067ef70e528e6, 0x40088c9de5f0d2ec, 0x40088c9de5f0d2ec),
    ("draw 43", 0x3fe99333d025dc62, 0x4016044b606d9bde, 0x4016044b606d9bdc),
    ("draw 44", 0x3f9c0b771f7568b0, 0x3feb2654fcf14a78, 0x3feb2654fcf14a7c),
    ("draw 45", 0x3fe1b25ed479a5de, 0x400a64c8cc091938, 0x400a64c8cc091938),
    ("draw 46", 0x3feb03c9939d125e, 0x401901a79ec22c90, 0x401901a79ec22c8e),
    ("draw 47", 0x3fccfd93d766707e, 0x3ffc7eebac1c16ce, 0x3ffc7eebac1c16cf),
    ("draw 48", 0x3fd9e1261d4a9a55, 0x40043a8a88ca83e6, 0x40043a8a88ca83e7),
    ("draw 49", 0x3fd19f0690258ced, 0x3fffa3184a749f77, 0x3fffa3184a749f79),
    ("draw 50", 0x3fd9425f99b922b1, 0x4003e0447f141c4f, 0x4003e0447f141c4f),
    ("draw 51", 0x3fd35c48cc76e8d7, 0x4000b4f273c728d9, 0x4000b4f273c728d9),
    ("draw 52", 0x3fcdc534b5447b7a, 0x3ffce2c06c894a51, 0x3ffce2c06c894a52),
    ("draw 53", 0x3fd916c705440f17, 0x4003c7adbb839bfb, 0x4003c7adbb839bfc),
    ("draw 54", 0x3fdba3233124f835, 0x400541063bf21a1c, 0x400541063bf21a1c),
    ("draw 55", 0x3fec5317817700cc, 0x401cc20556a2da00, 0x401cc20556a2d9fd),
    ("draw 56", 0x3fc63bee1057aa96, 0x3ff91a0646418699, 0x3ff91a064641869c),
    ("draw 57", 0x3fd0558214effc07, 0x3ffe568f8e391cf3, 0x3ffe568f8e391cf5),
    ("draw 58", 0x3fe027c2d4b8d220, 0x4008356254f7b9d4, 0x4008356254f7b9d4),
    ("draw 59", 0x3fa80489ab7815e8, 0x3fef6861db0c40c8, 0x3fef6861db0c40d0),
    ("draw 60", 0x3fe16252ae3a4fca, 0x4009ee9edda17b4a, 0x4009ee9edda17b49),
    ("draw 61", 0x3fe7112dc1cf464c, 0x40124abae34f7de0, 0x40124abae34f7de0),
    ("draw 62", 0x3f9fecbdd7ad52f0, 0x3fec11828af10214, 0x3fec11828af1021c),
    ("draw 63", 0x3fe964c74c476a1a, 0x4015b213a8329804, 0x4015b213a8329803),
    ("draw 64", 0x3fe1c0623bfb39d2, 0x400a79bcfd27a14b, 0x400a79bcfd27a14b),
    ("draw 65", 0x3fded701aa19017d, 0x40073ce16e76a13f, 0x40073ce16e76a13f),
    ("draw 66", 0x3fa0c1d023f8bce8, 0x3fec6dc1d286d898, 0x3fec6dc1d286d89c),
    ("draw 67", 0x3fe2e9b4a0953dbc, 0x400c4addf96eae62, 0x400c4addf96eae62),
    ("draw 68", 0x3feb2ed8fd2ee42e, 0x40196b7e07cdcdec, 0x40196b7e07cdcdea),
    ("draw 69", 0x3fe3aab6f1c15c84, 0x400d906b30eb146e, 0x400d906b30eb146e),
    ("draw 70", 0x3fba26579f6cc414, 0x3ff43cb28014049e, 0x3ff43cb2801404a0),
    ("draw 71", 0x3fb9b0ed09d570fc, 0x3ff41b385c9ecdcb, 0x3ff41b385c9ecdcc),
    ("draw 72", 0x3fce75b1a0843206, 0x3ffd3b0f9f25af86, 0x3ffd3b0f9f25af88),
    ("draw 73", 0x3fb8f257d2df9edc, 0x3ff3e48098999db0, 0x3ff3e48098999db1),
    ("draw 74", 0x3fea6043abb9a50a, 0x4017924fe6569f83, 0x4017924fe6569f81),
    ("draw 75", 0x3feff2b3d6834cd0, 0x403a8c2d9ff3ebb6, 0x403a8c2d9ff3ebb4),
    ("draw 76", 0x3fc03ee3d51d041e, 0x3ff5fc87a30305c6, 0x3ff5fc87a30305c8),
    ("draw 77", 0x3fdfd9f1fc8a9d51, 0x4007e6a0dd15feaf, 0x4007e6a0dd15feaf),
    ("draw 78", 0x3fe1c787d3574912, 0x400a8474caf6e988, 0x400a8474caf6e988),
    ("draw 79", 0x3fcbea55bf0dfd22, 0x3ffbf54de42f3359, 0x3ffbf54de42f335b),
    ("draw 80", 0x3fec9e85808fe1cc, 0x401dd1a53e079d57, 0x401dd1a53e079d54),
    ("draw 81", 0x3fee8c5decd0e68c, 0x4024b5af6a705e64, 0x4024b5af6a705e61),
    ("draw 82", 0x3fe9a67b30471410, 0x40162738c64dcfe7, 0x40162738c64dcfe6),
    ("draw 83", 0x3fe855af731bc284, 0x401400561e3f18be, 0x401400561e3f18bc),
    ("draw 84", 0x3feb9b547f57e37a, 0x401a8a4733d23f40, 0x401a8a4733d23f3c),
    ("draw 85", 0x3fe14f0a3ba401aa, 0x4009d28902fa93bc, 0x4009d28902fa93bc),
    ("draw 86", 0x3fc4a94e6addc696, 0x3ff84c8b2bca12ec, 0x3ff84c8b2bca12ef),
    ("draw 87", 0x3fe5b4afc80da7c8, 0x4010bc2da2cefc40, 0x4010bc2da2cefc40),
    ("draw 88", 0x3fd1930cda8e5fb1, 0x3fff96f56c54b48a, 0x3fff96f56c54b48d),
    ("draw 89", 0x3fe10daaddd43de6, 0x400974611ec84690, 0x400974611ec84690),
    ("draw 90", 0x3febb9799c5707da, 0x401adfb23bffcca0, 0x401adfb23bffcc9e),
    ("draw 91", 0x3fdc4b17a4df642d, 0x4005a5bcd9acc672, 0x4005a5bcd9acc672),
    ("draw 92", 0x3fd906d7b030a0a5, 0x4003beb63aca71ca, 0x4003beb63aca71ca),
    ("draw 93", 0x3fe2ea2c3ca94bf2, 0x400c4ba193a68f4b, 0x400c4ba193a68f4a),
    ("draw 94", 0x3fd3351001e29075, 0x4000a0c2811ed00c, 0x4000a0c2811ed00d),
    ("draw 95", 0x3febc6e9714f3fbe, 0x401b06a76a7c874c, 0x401b06a76a7c874a),
    ("draw 96", 0x3fd8c8c59e820e5f, 0x40039be35de70502, 0x40039be35de70503),
    ("draw 97", 0x3fecf54eab81ccd0, 0x401f2e7a67e512c6, 0x401f2e7a67e512c3),
    ("draw 98", 0x3fc46ad62920c032, 0x3ff82c778a754808, 0x3ff82c778a754809),
    ("draw 99", 0x3fc0947bc50eec56, 0x3ff62a68ff59da20, 0x3ff62a68ff59da20),
    ("draw 100", 0x3fd18f1deff17a95, 0x3fff92f93b1532b1, 0x3fff92f93b1532b3),
    ("draw 101", 0x3fea3c171ab6d740, 0x40174789bbbe084c, 0x40174789bbbe084a),
    ("draw 102", 0x3fe772836e3019c2, 0x4012c64016e87879, 0x4012c64016e87878),
    ("draw 103", 0x3fa3013f2084bb68, 0x3fed67dcf8b78fac, 0x3fed67dcf8b78fb0),
    ("draw 104", 0x3fcade40b466c84e, 0x3ffb6f343ced3d14, 0x3ffb6f343ced3d15),
    ("draw 105", 0x3fef21049b2c0096, 0x4028a178747c5c63, 0x4028a178747c5c60),
    ("draw 106", 0x3fd61ea7fb1405b5, 0x40022729b2b8a49b, 0x40022729b2b8a49c),
    ("draw 107", 0x3fb469c43c6d5194, 0x3ff28b4909059d24, 0x3ff28b4909059d28),
    ("draw 108", 0x3fe007c0ee5ba350, 0x40080a5f0547efc2, 0x40080a5f0547efc2),
    ("draw 109", 0x3fecf53fd6601822, 0x401f2e3afa6cf155, 0x401f2e3afa6cf152),
    ("draw 110", 0x3fee2cf6a274085e, 0x40230f851e9d4cd5, 0x40230f851e9d4cd2),
    ("draw 111", 0x3fdbf98efac1f163, 0x400574a61f40cdc0, 0x400574a61f40cdc0),
    ("draw 112", 0x3fa0dbfee470e858, 0x3fec79793a8dec44, 0x3fec79793a8dec44),
    ("draw 113", 0x3fee6fd5706729dc, 0x40242b40c6ae11d4, 0x40242b40c6ae11d2),
    ("draw 114", 0x3fd7fd2db068caf3, 0x40032acacc9e0619, 0x40032acacc9e061a),
    ("draw 115", 0x3fe211ad1bd82b98, 0x400af4ee23670a30, 0x400af4ee23670a2f),
    ("draw 116", 0x3fd4c7ec773abfdd, 0x400171d6cab9b9df, 0x400171d6cab9b9e0),
    ("draw 117", 0x3fe91c84ba007f3c, 0x4015371abc62c132, 0x4015371abc62c131),
    ("draw 118", 0x3fe987d43f27592e, 0x4015efe89c137657, 0x4015efe89c137655),
    ("draw 119", 0x3fe16fb2a97d4150, 0x400a022fadc7c6ce, 0x400a022fadc7c6ce),
    ("draw 120", 0x3fec3868160375d6, 0x401c67efcb4a8b07, 0x401c67efcb4a8b06),
    ("draw 121", 0x3fe1dc3928a845f0, 0x400aa39c07eabcfe, 0x400aa39c07eabcfd),
    ("draw 122", 0x3fddeca7b0dd8821, 0x4006a75c2cd2301c, 0x4006a75c2cd2301c),
    ("draw 123", 0x3fd745db2fb99f1d, 0x4002c65a9227990e, 0x4002c65a9227990f),
    ("draw 124", 0x3fd99cee09a88e3b, 0x4004139d102143aa, 0x4004139d102143aa),
    ("draw 125", 0x3fe49c800b6b2470, 0x400f4774df46b8d2, 0x400f4774df46b8d2),
    ("draw 126", 0x3fde75182633f9c3, 0x4006fdf427a7aec2, 0x4006fdf427a7aec2),
    ("draw 127", 0x3fe905f3230b3f96, 0x401511df4628ae58, 0x401511df4628ae57),
    ("draw 128", 0x3fdec7f54112ecc3, 0x4007332a5c4bf664, 0x4007332a5c4bf665),
    ("draw 129", 0x3fc714af961f68f2, 0x3ff987e302378304, 0x3ff987e302378304),
    ("draw 130", 0x3fd93a0f48b832dd, 0x4003db926f8305d4, 0x4003db926f8305d5),
    ("draw 131", 0x3fe91ec07867478c, 0x40153ad184b8b5b0, 0x40153ad184b8b5ae),
    ("draw 132", 0x3feef9d0059c1e88, 0x402759f474cfe00f, 0x402759f474cfe00b),
    ("draw 133", 0x3f46257749408200, 0x3fdc67fba5f613d8, 0x3fdc67fba5f613e0),
    ("draw 134", 0x3fe7fe3c12dcbc90, 0x401382ca4df5eb04, 0x401382ca4df5eb03),
    ("draw 135", 0x3fee194fa8956d5a, 0x4022c510f643b85e, 0x4022c510f643b85c),
    ("draw 136", 0x3febc67a7ed40cba, 0x401b0563814b933e, 0x401b0563814b933d),
    ("draw 137", 0x3fd364d54035fe25, 0x4000b959fb3b82ba, 0x4000b959fb3b82ba),
    ("draw 138", 0x3fb15ce58bc88ce4, 0x3ff194041c915370, 0x3ff194041c915373),
    ("draw 139", 0x3fcda052c27b3666, 0x3ffcd04dc04f5f77, 0x3ffcd04dc04f5f79),
    ("draw 140", 0x3fdea6642b5b377d, 0x40071d8d781e9432, 0x40071d8d781e9432),
    ("draw 141", 0x3fc82ab641e3f556, 0x3ffa14327e953fbe, 0x3ffa14327e953fc0),
    ("draw 142", 0x3fd3e89f8bea0d0b, 0x4000fd7665c87a23, 0x4000fd7665c87a24),
    ("draw 143", 0x3f864958260c83a0, 0x3fe6024236857ff4, 0x3fe6024236857ff4),
    ("draw 144", 0x3fefa4c193af7568, 0x40302a47e3c9ad52, 0x40302a47e3c9ad4e),
    ("draw 145", 0x3fd96ee5490fd7e3, 0x4003f9773ccc2a6e, 0x4003f9773ccc2a6e),
    ("draw 146", 0x3fec23002d69fb46, 0x401c21bc8fc7cbbb, 0x401c21bc8fc7cbba),
    ("draw 147", 0x3fb23b74ba6d0824, 0x3ff1dc00779a734e, 0x3ff1dc00779a7350),
    ("draw 148", 0x3fe1296a08d6edd4, 0x40099c2550d1042e, 0x40099c2550d1042e),
    ("draw 149", 0x3fe194ba873da7ae, 0x400a38ba2edf80db, 0x400a38ba2edf80db),
    ("draw 150", 0x3fe2cd428ec13b46, 0x400c1c8e9dbcf1b0, 0x400c1c8e9dbcf1af),
    ("draw 151", 0x3fe9d4c06c8e96d2, 0x40167d06161444e2, 0x40167d06161444e0),
    ("draw 152", 0x3fc703bb616987aa, 0x3ff97f4f5860af16, 0x3ff97f4f5860af18),
    ("draw 153", 0x3fe1a431c76f6480, 0x400a4fab6bc6fb56, 0x400a4fab6bc6fb56),
    ("draw 154", 0x3fce66b63d00b65a, 0x3ffd338fdacd0f69, 0x3ffd338fdacd0f69),
    ("draw 155", 0x3fecd0937cb0f38a, 0x401e959296443396, 0x401e959296443392),
    ("draw 156", 0x3fe8071c265f2640, 0x40138f40c372af42, 0x40138f40c372af42),
    ("draw 157", 0x3fbf4019b85e22bc, 0x3ff5a6cc53039fbb, 0x3ff5a6cc53039fbc),
    ("draw 158", 0x3f8502857c40e3e0, 0x3fe5befed6da12a0, 0x3fe5befed6da12a4),
    ("draw 159", 0x3fd929efb5111cab, 0x4003d2796de54ac2, 0x4003d2796de54ac3),
    ("draw 160", 0x3fdaf2e12404d993, 0x4004d8fbea94eef6, 0x4004d8fbea94eef6),
    ("draw 161", 0x3fe4a2761fd4165e, 0x400f52c513c57e4f, 0x400f52c513c57e4e),
    ("draw 162", 0x3fee9a51387cc650, 0x4024fdf52cd48d8a, 0x4024fdf52cd48d86),
    ("draw 163", 0x3fe0488240a61db2, 0x400861bb0b9b1084, 0x400861bb0b9b1083),
    ("draw 164", 0x3fe87edd2b1ff38e, 0x40143daad444e70c, 0x40143daad444e70c),
    ("draw 165", 0x3fc843c7d0c5f41e, 0x3ffa20d1f1a61df6, 0x3ffa20d1f1a61df8),
    ("draw 166", 0x3fef64da471b5a42, 0x402b9f4c7252a6c3, 0x402b9f4c7252a6be),
    ("draw 167", 0x3fa5db79c0fb1478, 0x3fee92176dbf9b94, 0x3fee92176dbf9b94),
    ("draw 168", 0x3fe85ca1be3e3600, 0x40140a94576a09a5, 0x40140a94576a09a4),
    ("draw 169", 0x3fac4b6c6e4a9668, 0x3ff07ca68e52053e, 0x3ff07ca68e520540),
    ("draw 170", 0x3fe2b824e1c5133a, 0x400bfa7119bb7865, 0x400bfa7119bb7864),
    ("draw 171", 0x3fc9089a75729656, 0x3ffa83ca26649978, 0x3ffa83ca26649979),
    ("draw 172", 0x3fe404352b90d864, 0x400e2e96e403f88e, 0x400e2e96e403f88d),
    ("draw 173", 0x3fd260ff2b1a3af1, 0x40003428b61d8372, 0x40003428b61d8373),
    ("draw 174", 0x3fdcdc658e3d8277, 0x4005fe2d022007e9, 0x4005fe2d022007e9),
    ("draw 175", 0x3fd9604a6dee591b, 0x4003f130a8fc4125, 0x4003f130a8fc4125),
    ("draw 176", 0x3fe0806a6fe92456, 0x4008ae4059902462, 0x4008ae4059902462),
    ("draw 177", 0x3fdc2706f43d8b25, 0x40058ffa3a9ce45a, 0x40058ffa3a9ce45a),
    ("draw 178", 0x3fde6ff095499949, 0x4006faa8ce271621, 0x4006faa8ce271621),
    ("draw 179", 0x3fe04c553ccb5fca, 0x400866ee936c47ca, 0x400866ee936c47ca),
    ("draw 180", 0x3fde0f98a1359ae3, 0x4006bd6ad3e67508, 0x4006bd6ad3e67508),
    ("draw 181", 0x3feb4189e04205ce, 0x40199ac56a35813d, 0x40199ac56a35813c),
    ("draw 182", 0x3fa3498bbf89b7c8, 0x3fed86460920ee64, 0x3fed86460920ee68),
    ("draw 183", 0x3fdbc976300c79d5, 0x400557dde7f97102, 0x400557dde7f97102),
    ("draw 184", 0x3fd867367e189d95, 0x4003657b9efee749, 0x4003657b9efee749),
    ("draw 185", 0x3fdd7e66fe1daf47, 0x40066248947abf46, 0x40066248947abf46),
    ("draw 186", 0x3feaea42f032f80e, 0x4018c4d8461ef258, 0x4018c4d8461ef257),
    ("draw 187", 0x3fe5e54fa3802da8, 0x4010f029bf61d417, 0x4010f029bf61d416),
    ("draw 188", 0x3fe485216561d5f0, 0x400f1b584fb68461, 0x400f1b584fb68460),
    ("draw 189", 0x3fb5df1985910c2c, 0x3ff2fcd863492e39, 0x3ff2fcd863492e3b),
    ("draw 190", 0x3fca66eff5f2e346, 0x3ffb3378a6a3ef30, 0x3ffb3378a6a3ef31),
    ("draw 191", 0x3fd87f869ea92595, 0x400373012254feef, 0x400373012254feef),
    ("draw 192", 0x3fd98e3846d4ad37, 0x40040b3f67a3a4fa, 0x40040b3f67a3a4fa),
    ("draw 193", 0x3feb97aa3e393836, 0x401a8012fa9c992a, 0x401a8012fa9c9928),
    ("draw 194", 0x3fb0ec4801d16cac, 0x3ff16f131d219a29, 0x3ff16f131d219a2b),
    ("draw 195", 0x3fe51335ce0f81f0, 0x401016cd44eb5c31, 0x401016cd44eb5c30),
    ("draw 196", 0x3fef1211a6359758, 0x40281d349f43378e, 0x40281d349f43378a),
    ("draw 197", 0x3fe9043714fb20ee, 0x40150f0864e7c59c, 0x40150f0864e7c59c),
    ("draw 198", 0x3fe1ff134ec17636, 0x400ad87de20e7b91, 0x400ad87de20e7b91),
    ("draw 199", 0x3fe2505db8eb80c4, 0x400b55e824d2ddc8, 0x400b55e824d2ddc8),
    ("draw 200", 0x3fea84445d097dc6, 0x4017dee947c83288, 0x4017dee947c83286),
    ("pdf", 0xc000000000000000, 0x0, 0x0),
    ("pdf", 0xbfe0000000000000, 0x0, 0x0),
    ("pdf", 0x0, 0x0, 0x0),
    ("pdf", 0x3fd3333333333333, 0x3f37f019a4895411, 0x3f37f019a48953f8),
    ("pdf", 0x3fe0000000000000, 0x3f9840d14cb0ea84, 0x3f9840d14cb0ea67),
    ("pdf", 0x3ff0000000000000, 0x3fc5aa9a518013fc, 0x3fc5aa9a518013f4),
    ("pdf", 0x4000000000000000, 0x3fcf7ac0a1699ced, 0x3fcf7ac0a1699cf0),
    ("pdf", 0x400c000000000000, 0x3fc3d994991e40e8, 0x3fc3d994991e40e9),
    ("pdf", 0x401c000000000000, 0x3fa402127dcb70bd, 0x3fa402127dcb70bd),
    ("pdf", 0x4039000000000000, 0x3f36ead97d968327, 0x3f36ead97d968317),
    ("cdf", 0xc000000000000000, 0x0, 0x0),
    ("cdf", 0xbfe0000000000000, 0x0, 0x0),
    ("cdf", 0x0, 0x0, 0x0),
    ("cdf", 0x3fd3333333333333, 0x3ed973c33a468a50, 0x3ed973c33a468a25),
    ("cdf", 0x3fe0000000000000, 0x3f5b87dabc7172a3, 0x3f5b87dabc717275),
    ("cdf", 0x3ff0000000000000, 0x3fa99999999999ae, 0x3fa9999999999998),
    ("cdf", 0x4000000000000000, 0x3fd1fa8da6cb9b76, 0x3fd1fa8da6cb9b74),
    ("cdf", 0x400c000000000000, 0x3fe2bb97fc9a0a25, 0x3fe2bb97fc9a0a25),
    ("cdf", 0x401c000000000000, 0x3fec1884a126734b, 0x3fec1884a126734c),
    ("cdf", 0x4039000000000000, 0x3fefeedc33c8733b, 0x3fefeedc33c8733b),
    ("quantile", 0x3e112e0be826d695, 0x3fcd51c4dc5af480, 0x3fcd51c4dc5af480),
    ("quantile", 0x3f847ae147ae147b, 0x3fe5a260c49daffc, 0x3fe5a260c49db000),
    ("quantile", 0x3fb999999999999a, 0x3ff4148c7a242e5c, 0x3ff4148c7a242e5e),
    ("quantile", 0x3fe0000000000000, 0x4008000000000000, 0x4008000000000000),
    ("quantile", 0x3feccccccccccccd, 0x401e864f2d6fe1a3, 0x401e864f2d6fe1a1),
    ("quantile", 0x3fefae147ae147ae, 0x4030ab097afb3551, 0x4030ab097afb354e),
    ("quantile", 0x3fefffffff768fa1, 0x4070e0198054c1e1, 0x4070e0198054c1d8),
]


def double(bits):
    return struct.unpack(">d", struct.pack(">Q", bits))[0]


def digest(patterns):
    value = 0xcbf29ce484222325
    for b in patterns:
        for _ in range(8):
            value ^= b & 0xff
            value = (value * 0x100000001b3) & 0xffffffffffffffff
            b >>= 8
    return value


def parts():
    b = (HIGH - MODE) / (MODE - LOW)
    z = mp.sqrt(2) * mpmath.erfinv(PROBABILITY)
    return b, z


def quantile(p):
    b, z = parts()
    r = mpmath.sqrt(2) * mpmath.erfinv(2 * p - 1) / z
    return MODE + (HIGH - MODE) * (b ** r - 1) / (b - 1)


def standard(x):
    b, z = parts()
    d = (x - MODE) * (b - 1) / (HIGH - MODE)
    return z * mp.log(1 + d) / mp.log(b), 1 + d


def cdf(x):
    s, inner = standard(x)
    return mpf(0) if inner <= 0 else mpmath.ncdf(s)


def pdf(x):
    b, z = parts()
    s, inner = standard(x)
    if inner <= 0:
        return mpf(0)
    slope = z / mp.log(b) / inner * (b - 1) / (HIGH - MODE)
    return mpmath.npdf(s) * abs(slope)


def exact(what, argument):
    if what.startswith("draw") or what == "quantile":
        return quantile(argument)
    return pdf(argument) if what == "pdf" else cdf(argument)


def ulps(value, truth):
    if truth == 0:
        return mpf(0) if value == 0 else mpf("inf")
    exponent = mpmath.floor(mpmath.log(abs(truth), 2))
    return abs(value - truth) / mpf(2) ** (exponent - 52)


def main():
    draws = [row for row in VALUES if row[0].startswith("draw")]
    grid = [row for row in VALUES if not row[0].startswith("draw")]
    failed = False
    for label, column, pin in (("old", 2, OLD_PIN), ("new", 3, NEW_PIN)):
        got = (digest([row[column] for row in draws]), digest([row[column] for row in grid]))
        print(f"{label}: draws digest {got[0]:#x}, functions digest {got[1]:#x}, recorded {pin[0]:#x}, {pin[1]:#x}: "
              f"{'match' if got == pin else 'MISMATCH'}")
        failed = failed or got != pin
    moved = [row for row in VALUES if row[2] != row[3]]
    nearer_new = nearer_old = 0
    worst_old = worst_new = mpf(0)
    for what, argument, old, new in moved:
        truth = exact(what, mpf(double(argument)))
        e_old, e_new = ulps(mpf(double(old)), truth), ulps(mpf(double(new)), truth)
        worst_old, worst_new = max(worst_old, e_old), max(worst_new, e_new)
        if e_new < e_old:
            nearer_new += 1
        elif e_old < e_new:
            nearer_old += 1
        print(f"{what:>10} {argument:#018x}: old {mpmath.nstr(e_old, 3):>6} ulp, new {mpmath.nstr(e_new, 3):>6} ulp")
    print(f"moved {len(moved)} of {len(VALUES)}; nearer: new {nearer_new}, old {nearer_old}; "
          f"worst old {mpmath.nstr(worst_old, 3)} ulp, worst new {mpmath.nstr(worst_new, 3)} ulp")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
