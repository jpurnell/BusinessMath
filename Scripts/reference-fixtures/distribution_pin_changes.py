#!/usr/bin/env python3
"""Which `Double` values of `DistributionGeneral`, `DistributionStudentT` and `DistributionLevy` moved when their quantiles
(and the General density) stopped losing digits, and whether each moved toward the true value (2026-12-10).

`DoubleSamplingPinTests` pins these three by bit pattern: `General(lower: -1, upper: 10, values: [2, 5, 8], weights:
[1, 3, 2])`, `StudentT(degreesOfFreedom: 5.5)` and `Levy(location: -1, scale: 2)`, each as the first six draws of the
seeded stream (inverse transform: the draw is the quantile of the stream's uniform), a digest of 200 draws and a digest of
`pdf`, `cdf` and `quantile` on a grid. The tables below are every value that differs between the code before and after the
change, with the probability or argument as a bit pattern, and the old and new bit patterns, recorded by running the same
probe against the two versions of the library. This script measures each against mpmath at the exact `Double` argument
and prints, per family, how many moved, how many are nearer the true value after, equal, and farther, and the worst
distance before and after in units in the last place of the true value.

    .venv/bin/python distribution_pin_changes.py

It draws nothing.
"""

import struct

import mpmath
from mpmath import mp, mpf

import generate_distribution_small_losses as g

mp.dps = 70

# (what, function, argument or probability bits, old bits, new bits)
GENERAL = [
    ("draw 2", "quantile", 0x3fe2a5ac98910c66, 0x40175da178ac4c43, 0x40175da178ac4c44),
    ("draw 57", "quantile", 0x3fe027c2d4b8d220, 0x40157937a0f542cd, 0x40157937a0f542ce),
    ("draw 60", "quantile", 0x3fe7112dc1cf464c, 0x401b0647cfb1503c, 0x401b0647cfb1503d),
    ("draw 62", "quantile", 0x3fe964c74c476a1a, 0x401d2665c04ab249, 0x401d2665c04ab24a),
    ("draw 67", "quantile", 0x3feb2ed8fd2ee42e, 0x401ee826256b9181, 0x401ee826256b9182),
    ("draw 74", "quantile", 0x3feff2b3d6834cd0, 0x402387b7e220e5cd, 0x402387b7e220e5cc),
    ("draw 80", "quantile", 0x3fee8c5decd0e68c, 0x402184200a28ba73, 0x402184200a28ba72),
    ("draw 86", "quantile", 0x3fe5b4afc80da7c8, 0x4019d9ade38eefe4, 0x4019d9ade38eefe3),
    ("draw 109", "quantile", 0x3fee2cf6a274085e, 0x40213729de7a7683, 0x40213729de7a7682),
    ("draw 114", "quantile", 0x3fe211ad1bd82b98, 0x4016eac6c5c38a0b, 0x4016eac6c5c38a0a),
    ("draw 119", "quantile", 0x3fec3868160375d6, 0x401ffbeeef9724fe, 0x401ffbeeef9724fd),
    ("draw 126", "quantile", 0x3fe905f3230b3f96, 0x401ccceb4842f784, 0x401ccceb4842f783),
    ("draw 133", "quantile", 0x3fe7fe3c12dcbc90, 0x401bd9ec07bc81ce, 0x401bd9ec07bc81cd),
    ("draw 134", "quantile", 0x3fee194fa8956d5a, 0x402128520c71c3e9, 0x402128520c71c3e8),
    ("draw 135", "quantile", 0x3febc67a7ed40cba, 0x401f8421cd8884e2, 0x401f8421cd8884e3),
    ("draw 145", "quantile", 0x3fec23002d69fb46, 0x401fe53f1996c496, 0x401fe53f1996c497),
    ("draw 148", "quantile", 0x3fe194ba873da7ae, 0x40168b026b8f78b6, 0x40168b026b8f78b5),
    ("draw 149", "quantile", 0x3fe2cd428ec13b46, 0x40177c9ebc821788, 0x40177c9ebc821789),
    ("draw 150", "quantile", 0x3fe9d4c06c8e96d2, 0x401d91938513c01a, 0x401d91938513c019),
    ("draw 154", "quantile", 0x3fecd0937cb0f38a, 0x40205218d7d398d3, 0x40205218d7d398d2),
    ("draw 160", "quantile", 0x3fe4a2761fd4165e, 0x4018f52102267ec6, 0x4018f52102267ec5),
    ("draw 167", "quantile", 0x3fe85ca1be3e3600, 0x401c2ff3375a775a, 0x401c2ff3375a7759),
    ("draw 169", "quantile", 0x3fe2b824e1c5133a, 0x40176c134ab5555b, 0x40176c134ab5555a),
    ("draw 171", "quantile", 0x3fe404352b90d864, 0x4018742d42e9ff0b, 0x4018742d42e9ff0c),
    ("draw 178", "quantile", 0x3fe04c553ccb5fca, 0x40159444f4b70237, 0x40159444f4b70236),
    ("draw 185", "quantile", 0x3feaea42f032f80e, 0x401ea2d3305669db, 0x401ea2d3305669da),
    ("draw 195", "quantile", 0x3fef1211a6359758, 0x40220335535ce40b, 0x40220335535ce40a),
    ("draw 196", "quantile", 0x3fe9043714fb20ee, 0x401ccb4b05b284a6, 0x401ccb4b05b284a7),
    ("draw 198", "quantile", 0x3fe2505db8eb80c4, 0x40171b3c636d20b1, 0x40171b3c636d20b2),
    ("grid quantile", "quantile", 0x3fefffffff768fa1, 0x4023ffe7d4de5bbb, 0x4023ffe7d4de5864),
    ("grid pdf", "pdf", 0x401c000000000000, 0x3fc1919191919192, 0x3fc1919191919191),
]

STUDENTT = [
    ("draw 0", "quantile", 0x3fd74c2e11bfb109, 0xbfd76c022b2da6de, 0xbfd76c022b2da6d8),
    ("draw 2", "quantile", 0x3fe2a5ac98910c66, 0x3fcc0803349a520d, 0x3fcc0803349a5200),
    ("draw 4", "quantile", 0x3fe738d30e83cb92, 0x3fe470d19a3d619b, 0x3fe470d19a3d619d),
    ("draw 6", "quantile", 0x3fdda6104024bd91, 0xbfb8b60c735e7c8a, 0xbfb8b60c735e7c87),
    ("draw 7", "quantile", 0x3fd6a50ab7f084f7, 0xbfd948fb33a26108, 0xbfd948fb33a26103),
    ("draw 8", "quantile", 0x3fe08fc40375ad0e, 0x3fa79311cae33aec, 0x3fa79311cae339a4),
    ("draw 9", "quantile", 0x3fe00074c467056e, 0x3f2323aae26ac129, 0x3f2323aae46d6dc7),
    ("draw 13", "quantile", 0x3fe4dad8f16b470a, 0x3fda4e8f16ddd801, 0x3fda4e8f16ddd7ff),
    ("draw 26", "quantile", 0x3fe45430f02d0664, 0x3fd74b96146b826c, 0x3fd74b96146b8270),
    ("draw 27", "quantile", 0x3fe147a877a6d7a4, 0x3fbae963113c2ecd, 0x3fbae963113c2e82),
    ("draw 31", "quantile", 0x3fd9fc7f9cef2c7f, 0xbfcfed9f85bad21a, 0xbfcfed9f85bad20e),
    ("draw 36", "quantile", 0x3fd3822a8d47de79, 0xbfe1509dd20c1dfc, 0xbfe1509dd20c1dfe),
    ("draw 37", "quantile", 0x3fd4eaa1d6bdd6b3, 0xbfde58133a281c37, 0xbfde58133a281c3a),
    ("draw 38", "quantile", 0x3fe6f83d558e0718, 0x3fe39d007419fdb2, 0x3fe39d007419fdb1),
    ("draw 39", "quantile", 0x3fd23b9cfa074bd1, 0xbfe3558bd2a0d879, 0xbfe3558bd2a0d87b),
    ("draw 41", "quantile", 0x3fe067ef70e528e6, 0x3fa10a2e3600a3bc, 0x3fa10a2e3600a568),
    ("draw 44", "quantile", 0x3fe1b25ed479a5de, 0x3fc1de21734b343f, 0x3fc1de21734b344d),
    ("draw 47", "quantile", 0x3fd9e1261d4a9a55, 0xbfd041420bf96de4, 0xbfd041420bf96de3),
    ("draw 48", "quantile", 0x3fd19f0690258ced, 0xbfe45542c7374d3c, 0xbfe45542c7374d3b),
    ("draw 49", "quantile", 0x3fd9425f99b922b1, 0xbfd1f37fe26c291e, 0xbfd1f37fe26c2922),
    ("draw 50", "quantile", 0x3fd35c48cc76e8d7, 0xbfe18b8a07f47724, 0xbfe18b8a07f47722),
    ("draw 52", "quantile", 0x3fd916c705440f17, 0xbfd26b60e2c06578, 0xbfd26b60e2c06581),
    ("draw 53", "quantile", 0x3fdba3233124f835, 0xbfc70763babb0f2b, 0xbfc70763babb0f30),
    ("draw 56", "quantile", 0x3fd0558214effc07, 0xbfe682a8e2f0b7c5, 0xbfe682a8e2f0b7c4),
    ("draw 57", "quantile", 0x3fe027c2d4b8d220, 0x3f8a11ddf0e75e7c, 0x3f8a11ddf0e7554d),
    ("draw 59", "quantile", 0x3fe16252ae3a4fca, 0x3fbd1cccae79c023, 0x3fbd1cccae79c011),
    ("draw 60", "quantile", 0x3fe7112dc1cf464c, 0x3fe3ee58d5a9be4b, 0x3fe3ee58d5a9be4c),
    ("draw 63", "quantile", 0x3fe1c0623bfb39d2, 0x3fc272e39dd52b46, 0x3fc272e39dd52b6b),
    ("draw 64", "quantile", 0x3fded701aa19017d, 0xbfa859d8d80cc309, 0xbfa859d8d80cc496),
    ("draw 66", "quantile", 0x3fe2e9b4a0953dbc, 0x3fcee84aa1ea0af8, 0x3fcee84aa1ea0b01),
    ("draw 68", "quantile", 0x3fe3aab6f1c15c84, 0x3fd39636b36ff93a, 0x3fd39636b36ff93d),
    ("draw 76", "quantile", 0x3fdfd9f1fc8a9d51, 0xbf78f34e30d97596, 0xbf78f34e30d966e8),
    ("draw 77", "quantile", 0x3fe1c787d3574912, 0x3fc2beccecf9c866, 0x3fc2beccecf9c86b),
    ("draw 84", "quantile", 0x3fe14f0a3ba401aa, 0x3fbb854cb62d7fa5, 0x3fbb854cb62d7f5c),
    ("draw 86", "quantile", 0x3fe5b4afc80da7c8, 0x3fdf541182f7e6c8, 0x3fdf541182f7e6c9),
    ("draw 87", "quantile", 0x3fd1930cda8e5fb1, 0xbfe4690bc7499961, 0xbfe4690bc749995f),
    ("draw 88", "quantile", 0x3fe10daaddd43de6, 0x3fb62215b8df5f7d, 0x3fb62215b8df5f23),
    ("draw 90", "quantile", 0x3fdc4b17a4df642d, 0xbfc387f1dcb90cb1, 0xbfc387f1dcb90c97),
    ("draw 91", "quantile", 0x3fd906d7b030a0a5, 0xbfd29744cea2887d, 0xbfd29744cea28878),
    ("draw 92", "quantile", 0x3fe2ea2c3ca94bf2, 0x3fceed5d24a65629, 0x3fceed5d24a65620),
    ("draw 93", "quantile", 0x3fd3351001e29075, 0xbfe1c8d261d8c6ba, 0xbfe1c8d261d8c6bb),
    ("draw 95", "quantile", 0x3fd8c8c59e820e5f, 0xbfd3429dcc187140, 0xbfd3429dcc187143),
    ("draw 101", "quantile", 0x3fe772836e3019c2, 0x3fe53153776435bc, 0x3fe53153776435bd),
    ("draw 105", "quantile", 0x3fd61ea7fb1405b5, 0xbfdacd1757a6465a, 0xbfdacd1757a64658),
    ("draw 107", "quantile", 0x3fe007c0ee5ba350, 0x3f64559c7c4fc629, 0x3f64559c7c4ef2ca),
    ("draw 110", "quantile", 0x3fdbf98efac1f163, 0xbfc53a0ad4c2eadd, 0xbfc53a0ad4c2eabf),
    ("draw 113", "quantile", 0x3fd7fd2db068caf3, 0xbfd5793314eb4a11, 0xbfd5793314eb4a0f),
    ("draw 114", "quantile", 0x3fe211ad1bd82b98, 0x3fc5d43bb4e7f619, 0x3fc5d43bb4e7f617),
    ("draw 115", "quantile", 0x3fd4c7ec773abfdd, 0xbfdebfef45669cea, 0xbfdebfef45669cec),
    ("draw 118", "quantile", 0x3fe16fb2a97d4150, 0x3fbe37a52511a1e3, 0x3fbe37a52511a22b),
    ("draw 120", "quantile", 0x3fe1dc3928a845f0, 0x3fc39ac3ae13fb50, 0x3fc39ac3ae13fb51),
    ("draw 121", "quantile", 0x3fddeca7b0dd8821, 0xbfb5cde733d0e16a, 0xbfb5cde733d0e1e1),
    ("draw 122", "quantile", 0x3fd745db2fb99f1d, 0xbfd77df227e18452, 0xbfd77df227e18459),
    ("draw 123", "quantile", 0x3fd99cee09a88e3b, 0xbfd0fb65077717de, 0xbfd0fb65077717e7),
    ("draw 124", "quantile", 0x3fe49c800b6b2470, 0x3fd8e793933bc740, 0x3fd8e793933bc73b),
    ("draw 125", "quantile", 0x3fde75182633f9c3, 0xbfb031ec71958d3e, 0xbfb031ec71958dd0),
    ("draw 127", "quantile", 0x3fdec7f54112ecc3, 0xbfa99603fc23729c, 0xbfa99603fc23731b),
    ("draw 129", "quantile", 0x3fd93a0f48b832dd, 0xbfd20a568b0dfa0d, 0xbfd20a568b0dfa14),
    ("draw 133", "quantile", 0x3fe7fe3c12dcbc90, 0x3fe711d88125529d, 0x3fe711d88125529f),
    ("draw 136", "quantile", 0x3fd364d54035fe25, 0xbfe17e383d1195cf, 0xbfe17e383d1195ce),
    ("draw 139", "quantile", 0x3fdea6642b5b377d, 0xbfac576b0f4af9ce, 0xbfac576b0f4af9fc),
    ("draw 144", "quantile", 0x3fd96ee5490fd7e3, 0xbfd1795e714fcf90, 0xbfd1795e714fcf92),
    ("draw 147", "quantile", 0x3fe1296a08d6edd4, 0x3fb86b137ee8925a, 0x3fb86b137ee89252),
    ("draw 148", "quantile", 0x3fe194ba873da7ae, 0x3fc0a3d41232e8b4, 0x3fc0a3d41232e8c5),
    ("draw 149", "quantile", 0x3fe2cd428ec13b46, 0x3fcdb3e42c33d903, 0x3fcdb3e42c33d8ef),
    ("draw 152", "quantile", 0x3fe1a431c76f6480, 0x3fc147c2134fcf22, 0x3fc147c2134fcf14),
    ("draw 158", "quantile", 0x3fd929efb5111cab, 0xbfd236a8fa7f13e6, 0xbfd236a8fa7f13e1),
    ("draw 159", "quantile", 0x3fdaf2e12404d993, 0xbfcab8b671bb55a4, 0xbfcab8b671bb55a8),
    ("draw 160", "quantile", 0x3fe4a2761fd4165e, 0x3fd909becf5af953, 0x3fd909becf5af959),
    ("draw 162", "quantile", 0x3fe0488240a61db2, 0x3f97c5ba75ae450b, 0x3f97c5ba75ae40f9),
    ("draw 169", "quantile", 0x3fe2b824e1c5133a, 0x3fcccf77ccba7e4c, 0x3fcccf77ccba7e3e),
    ("draw 171", "quantile", 0x3fe404352b90d864, 0x3fd588df0b4a5875, 0x3fd588df0b4a5871),
    ("draw 172", "quantile", 0x3fd260ff2b1a3af1, 0xbfe31949c9d469f0, 0xbfe31949c9d469f1),
    ("draw 173", "quantile", 0x3fdcdc658e3d8277, 0xbfc084d1784f3fe0, 0xbfc084d1784f3fee),
    ("draw 174", "quantile", 0x3fd9604a6dee591b, 0xbfd1a166601c1dbc, 0xbfd1a166601c1db5),
    ("draw 175", "quantile", 0x3fe0806a6fe92456, 0x3fa50e3f83b6a458, 0x3fa50e3f83b6a428),
    ("draw 176", "quantile", 0x3fdc2706f43d8b25, 0xbfc447d40988c230, 0xbfc447d40988c224),
    ("draw 177", "quantile", 0x3fde6ff095499949, 0xbfb06820365bd634, 0xbfb06820365bd633),
    ("draw 178", "quantile", 0x3fe04c553ccb5fca, 0x3f9906c46491089a, 0x3f9906c464910a81),
    ("draw 179", "quantile", 0x3fde0f98a1359ae3, 0xbfb45de3bf0dcc2b, 0xbfb45de3bf0dcc1d),
    ("draw 182", "quantile", 0x3fdbc976300c79d5, 0xbfc63aa3453a2f2e, 0xbfc63aa3453a2f30),
    ("draw 183", "quantile", 0x3fd867367e189d95, 0xbfd45136860ade4c, 0xbfd45136860ade48),
    ("draw 184", "quantile", 0x3fdd7e66fe1daf47, 0xbfba588e00376324, 0xbfba588e003762f3),
    ("draw 186", "quantile", 0x3fe5e54fa3802da8, 0x3fe03d402fa5b918, 0x3fe03d402fa5b919),
    ("draw 187", "quantile", 0x3fe485216561d5f0, 0x3fd861ee2bba6478, 0x3fd861ee2bba647e),
    ("draw 190", "quantile", 0x3fd87f869ea92595, 0xbfd40da035b5edea, 0xbfd40da035b5ede2),
    ("draw 191", "quantile", 0x3fd98e3846d4ad37, 0xbfd1239db9fafb7b, 0xbfd1239db9fafb7e),
    ("draw 194", "quantile", 0x3fe51335ce0f81f0, 0x3fdb964ce4d788b9, 0x3fdb964ce4d788b7),
    ("draw 197", "quantile", 0x3fe1ff134ec17636, 0x3fc50dda1c7830c8, 0x3fc50dda1c7830df),
    ("draw 198", "quantile", 0x3fe2505db8eb80c4, 0x3fc872a997868bff, 0x3fc872a997868c0d),
]

LEVY = [
    ("draw 0", "quantile", 0x3fd74c2e11bfb109, 0x3ff6d6386984efc2, 0x3ff6d6386984efc4),
    ("draw 5", "quantile", 0x3fcac3a3158994ee, 0x3fd121c11fabc790, 0x3fd121c11fabc78c),
    ("draw 6", "quantile", 0x3fdda6104024bd91, 0x4005bd5006493fa9, 0x4005bd5006493fae),
    ("draw 7", "quantile", 0x3fd6a50ab7f084f7, 0x3ff538eede37017e, 0x3ff538eede370182),
    ("draw 12", "quantile", 0x3f51ff308a61dd00, 0xbfe9fe25c0189d91, 0xbfe9fe25c0189d82),
    ("draw 15", "quantile", 0x3fbd4be2b77ec604, 0xbfc94390eae71878, 0xbfc94390eae71868),
    ("draw 19", "quantile", 0x3f8d9361f636ce20, 0xbfe54dc01262df41, 0xbfe54dc01262df3e),
    ("draw 20", "quantile", 0x3fbb4f760fd91004, 0xbfcda414a0618524, 0xbfcda414a061851c),
    ("draw 23", "quantile", 0x3f9e1ba611c93ff0, 0xbfe2824d302a5984, 0xbfe2824d302a5988),
    ("draw 24", "quantile", 0x3fc3096efa76b35a, 0xbfa4f012fdfcbb00, 0xbfa4f012fdfcbae0),
    ("draw 28", "quantile", 0x3f9feeb07e8b1750, 0xbfe23719988fb95c, 0xbfe23719988fb958),
    ("draw 29", "quantile", 0x3fcad35e31728aaa, 0x3fd14d9487ba43fc, 0x3fd14d9487ba4408),
    ("draw 30", "quantile", 0x3faea40fb0c9bd58, 0xbfdbdbd946882994, 0xbfdbdbd94688299c),
    ("draw 31", "quantile", 0x3fd9fc7f9cef2c7f, 0x3ffe59fc5f88ba3a, 0x3ffe59fc5f88ba42),
    ("draw 33", "quantile", 0x3fbe65edaa2b8cd4, 0xbfc6d0d7eaf76894, 0xbfc6d0d7eaf76880),
    ("draw 34", "quantile", 0x3fbc7f551d7fc2bc, 0xbfcb07b82090017c, 0xbfcb07b820900190),
    ("draw 36", "quantile", 0x3fd3822a8d47de79, 0x3fecc7849bb34316, 0x3fecc7849bb3431c),
    ("draw 37", "quantile", 0x3fd4eaa1d6bdd6b3, 0x3ff1486da64f4be6, 0x3ff1486da64f4be2),
    ("draw 39", "quantile", 0x3fd23b9cfa074bd1, 0x3fe7f66cd8b09172, 0x3fe7f66cd8b0917a),
    ("draw 43", "quantile", 0x3f9c0b771f7568b0, 0xbfe2d91cf25cf328, 0xbfe2d91cf25cf32a),
    ("draw 46", "quantile", 0x3fccfd93d766707e, 0x3fd78134d7551b44, 0x3fd78134d7551b30),
    ("draw 48", "quantile", 0x3fd19f0690258ced, 0x3fe5c828ade5a122, 0x3fe5c828ade5a130),
    ("draw 49", "quantile", 0x3fd9425f99b922b1, 0x3ffc2b50c48299fe, 0x3ffc2b50c4829a02),
    ("draw 52", "quantile", 0x3fd916c705440f17, 0x3ffbacd6ed13035e, 0x3ffbacd6ed13035a),
    ("draw 53", "quantile", 0x3fdba3233124f835, 0x4001e5007f83a280, 0x4001e5007f83a284),
    ("draw 55", "quantile", 0x3fc63bee1057aa96, 0x3fb4a78fe523fc40, 0x3fb4a78fe523fbf0),
    ("draw 56", "quantile", 0x3fd0558214effc07, 0x3fe1708df0a36fca, 0x3fe1708df0a36fc4),
    ("draw 58", "quantile", 0x3fa80489ab7815e8, 0xbfdf956b75199832, 0xbfdf956b7519982e),
    ("draw 61", "quantile", 0x3f9fecbdd7ad52f0, 0xbfe237692c251604, 0xbfe237692c251605),
    ("draw 64", "quantile", 0x3fded701aa19017d, 0x400859143a8f213e, 0x400859143a8f2138),
    ("draw 65", "quantile", 0x3fa0c1d023f8bce8, 0xbfe1f6f3928e5eb0, 0xbfe1f6f3928e5eae),
    ("draw 70", "quantile", 0x3fb9b0ed09d570fc, 0xbfd09727c1ee26b2, 0xbfd09727c1ee26b6),
    ("draw 72", "quantile", 0x3fb8f257d2df9edc, 0xbfd16695564bbc7a, 0xbfd16695564bbc7c),
    ("draw 76", "quantile", 0x3fdfd9f1fc8a9d51, 0x400aca8ed0fbe1aa, 0x400aca8ed0fbe1ac),
    ("draw 78", "quantile", 0x3fcbea55bf0dfd22, 0x3fd461ea512df93c, 0x3fd461ea512df948),
    ("draw 91", "quantile", 0x3fd906d7b030a0a5, 0x3ffb7f031bd5e1a6, 0x3ffb7f031bd5e1aa),
    ("draw 93", "quantile", 0x3fd3351001e29075, 0x3feb9b8a4d714500, 0x3feb9b8a4d714508),
    ("draw 95", "quantile", 0x3fd8c8c59e820e5f, 0x3fface841fa47238, 0x3fface841fa47232),
    ("draw 97", "quantile", 0x3fc46ad62920c032, 0x3f85e083e90b1f00, 0x3f85e083e90b2080),
    ("draw 98", "quantile", 0x3fc0947bc50eec56, 0xbfc09aadca517a24, 0xbfc09aadca517a3c),
    ("draw 102", "quantile", 0x3fa3013f2084bb68, 0xbfe1452f393f112e, 0xbfe1452f393f112c),
    ("draw 103", "quantile", 0x3fcade40b466c84e, 0x3fd16bf189a05ea8, 0x3fd16bf189a05ea0),
    ("draw 106", "quantile", 0x3fb469c43c6d5194, 0xbfd64f22c212ec32, 0xbfd64f22c212ec2e),
    ("draw 110", "quantile", 0x3fdbf98efac1f163, 0x40027ef6d40cabdc, 0x40027ef6d40cabd8),
    ("draw 111", "quantile", 0x3fa0dbfee470e858, 0xbfe1eeb8dd7a6e60, 0xbfe1eeb8dd7a6e63),
    ("draw 113", "quantile", 0x3fd7fd2db068caf3, 0x3ff8a142d15a499c, 0x3ff8a142d15a4998),
    ("draw 115", "quantile", 0x3fd4c7ec773abfdd, 0x3ff0fe22bd20fdbc, 0x3ff0fe22bd20fdc0),
    ("draw 121", "quantile", 0x3fddeca7b0dd8821, 0x400651c570912903, 0x400651c570912901),
    ("draw 122", "quantile", 0x3fd745db2fb99f1d, 0x3ff6c63c379e3ae0, 0x3ff6c63c379e3ae6),
    ("draw 123", "quantile", 0x3fd99cee09a88e3b, 0x3ffd37459d6838e2, 0x3ffd37459d6838dc),
    ("draw 127", "quantile", 0x3fdec7f54112ecc3, 0x400836746fee434c, 0x400836746fee4340),
    ("draw 129", "quantile", 0x3fd93a0f48b832dd, 0x3ffc13125ab3e9ce, 0x3ffc13125ab3e9d2),
    ("draw 132", "quantile", 0x3f46257749408200, 0xbfea7606619924c2, 0xbfea7606619924ae),
    ("draw 136", "quantile", 0x3fd364d54035fe25, 0x3fec54ba4b00d792, 0x3fec54ba4b00d79a),
    ("draw 137", "quantile", 0x3fb15ce58bc88ce4, 0xbfd99e4645e78ac8, 0xbfd99e4645e78ac6),
    ("draw 138", "quantile", 0x3fcda052c27b3666, 0x3fd96455e98c6d34, 0x3fd96455e98c6d28),
    ("draw 139", "quantile", 0x3fdea6642b5b377d, 0x4007e9df9197a583, 0x4007e9df9197a589),
    ("draw 140", "quantile", 0x3fc82ab641e3f556, 0x3fc43d6dd08c4928, 0x3fc43d6dd08c4910),
    ("draw 141", "quantile", 0x3fd3e89f8bea0d0b, 0x3fee5f0a8d9c5ab0, 0x3fee5f0a8d9c5aa0),
    ("draw 142", "quantile", 0x3f864958260c83a0, 0xbfe62159559f0eda, 0xbfe62159559f0ed6),
    ("draw 144", "quantile", 0x3fd96ee5490fd7e3, 0x3ffcae2946f841fa, 0x3ffcae2946f841f8),
    ("draw 146", "quantile", 0x3fb23b74ba6d0824, 0xbfd8ac0b53856ab6, 0xbfd8ac0b53856ab4),
    ("draw 153", "quantile", 0x3fce66b63d00b65a, 0x3fdbbc4c2d46bb04, 0x3fdbbc4c2d46bb0c),
    ("draw 156", "quantile", 0x3fbf4019b85e22bc, 0xbfc4e9375e8859e0, 0xbfc4e9375e8859fc),
    ("draw 157", "quantile", 0x3f8502857c40e3e0, 0xbfe6499614ffb1d0, 0xbfe6499614ffb1d4),
    ("draw 158", "quantile", 0x3fd929efb5111cab, 0x3ffbe438ef553fbc, 0x3ffbe438ef553fba),
    ("draw 164", "quantile", 0x3fc843c7d0c5f41e, 0x3fc4c0e535cd8e50, 0x3fc4c0e535cd8e48),
    ("draw 166", "quantile", 0x3fa5db79c0fb1478, 0xbfe06b53cf94b1e2, 0xbfe06b53cf94b1e6),
    ("draw 168", "quantile", 0x3fac4b6c6e4a9668, 0xbfdd296feb1c3cc0, 0xbfdd296feb1c3cba),
    ("draw 170", "quantile", 0x3fc9089a75729656, 0x3fc8d35328ab6208, 0x3fc8d35328ab61f8),
    ("draw 173", "quantile", 0x3fdcdc658e3d8277, 0x400427fe24f70771, 0x400427fe24f7076d),
    ("draw 174", "quantile", 0x3fd9604a6dee591b, 0x3ffc830cbc60f546, 0x3ffc830cbc60f542),
    ("draw 176", "quantile", 0x3fdc2706f43d8b25, 0x4002d1af890d5240, 0x4002d1af890d5243),
    ("draw 177", "quantile", 0x3fde6ff095499949, 0x40076f85e26b95cc, 0x40076f85e26b95cf),
    ("draw 179", "quantile", 0x3fde0f98a1359ae3, 0x40069c93dd048225, 0x40069c93dd048220),
    ("draw 181", "quantile", 0x3fa3498bbf89b7c8, 0xbfe12f441dfb97f0, 0xbfe12f441dfb97ec),
    ("draw 183", "quantile", 0x3fd867367e189d95, 0x3ff9bf6f25907468, 0x3ff9bf6f25907470),
    ("draw 184", "quantile", 0x3fdd7e66fe1daf47, 0x40056b6fc9102808, 0x40056b6fc9102811),
    ("draw 188", "quantile", 0x3fb5df1985910c2c, 0xbfd4bb86f6608000, 0xbfd4bb86f6608006),
    ("draw 189", "quantile", 0x3fca66eff5f2e346, 0x3fd020d288bc3144, 0x3fd020d288bc3140),
    ("draw 190", "quantile", 0x3fd87f869ea92595, 0x3ffa024800aa8c18, 0x3ffa024800aa8c1e),
    ("draw 191", "quantile", 0x3fd98e3846d4ad37, 0x3ffd0b4163f8907c, 0x3ffd0b4163f89076),
    ("draw 193", "quantile", 0x3fb0ec4801d16cac, 0xbfda19358769e2e8, 0xbfda19358769e2ea),
    ("grid quantile", "quantile", 0x3e112e0be826d695, 0xbfee490b2a725392, 0xbfee490b2a922a1e),
    ("grid quantile", "quantile", 0x3f847ae147ae147b, 0xbfe65aa1d815d6b5, 0xbfe65aa1d815d6b6),
    ("grid quantile", "quantile", 0x3fb999999999999a, 0xbfd0b091ef4df0ac, 0xbfd0b091ef4df0b0),
    ("grid quantile", "quantile", 0x3feccccccccccccd, 0x405f69ffc2920350, 0x405f69ffc2920363),
    ("grid quantile", "quantile", 0x3fefffffff768fa1, 0x43b1ab746dab6c6d, 0x43b1ab74af7e9b73),
]


def double(bits):
    return struct.unpack(">d", struct.pack(">Q", bits))[0]


def units(bits, exact):
    """Distance of the `Double` with these bits from `exact`, in units in the last place of `exact`."""
    value = mpf(double(bits))
    if exact == 0:
        return abs(value) / mpf(2) ** -1074
    return abs(value - exact) / (mpf(2) ** (mp.floor(mp.log(abs(exact), 2)) - 52))


def exact_value(family, function, argument):
    x = mpf(double(argument))
    if family == "GENERAL":
        model = g.general_model(mpf(-1), mpf(10), [mpf(2), mpf(5), mpf(8)], [mpf(1), mpf(3), mpf(2)])
        return g.general_pdf(model, x) if function == "pdf" else g.general_quantile(model, x)
    if family == "STUDENTT":
        return g.t_quantile(mpf("5.5"), x)
    return g.levy_quantile(mpf(-1), mpf(2), x)


def main():
    for family, table in (("GENERAL", GENERAL), ("STUDENTT", STUDENTT), ("LEVY", LEVY)):
        nearer = equal = farther = 0
        worst_old = worst_new = mpf(0)
        for label, function, argument, old, new in table:
            exact = exact_value(family, function, argument)
            before, after = units(old, exact), units(new, exact)
            nearer, equal, farther = nearer + (after < before), equal + (after == before), farther + (after > before)
            worst_old, worst_new = max(worst_old, before), max(worst_new, after)
        print(f"{family:9s} {len(table):3d} moved: nearer after {nearer}, equal {equal}, nearer before {farther}; "
              f"worst {mpmath.nstr(worst_old, 4)} ulp before, {mpmath.nstr(worst_new, 4)} ulp after")


if __name__ == "__main__":
    main()
