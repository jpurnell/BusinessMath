/// The folds `HoistedConstantBitIdentityTests` compares against, generated with `OPTION_H_PRINT=1` from the code before option H
/// (`fix/conformance-batch-4` at 37760d57). Each is `FNV-1a state in hex : words folded`.
///
/// The six `decimal.*` folds were regenerated on 2026-12-22 after the decimal fast paths landed (`exp` and `log` now round correctly
/// where they were wrong in the last digit, so every decimal inverse that calls them moves). They were taken from the fast-path
/// code WITHOUT option H (`agent/fast-path`, `4850df6e`), and the merged tree (fast path plus H) reproduces all 18 folds exactly, so
/// H remains bit-identical to what it replaced. The twelve `double.*` folds are unchanged from the original recording.
///
/// Since 2026-12-22 the inputs are read from `Fixtures/hoistedConstantDraws.json` (the same Darwin draws, as bit patterns), and all
/// 18 folds were reproduced from it on macOS unchanged. The six `decimal.*` folds also hold on Linux (Starscream, glibc, Swift 6.4.3)
/// with those inputs; the twelve `double.*` folds are Darwin's and are checked only there.
enum HoistedConstantExpectedFolds {
	static let table: [String: String] = [
		"decimal.large.invBeta": "fea4493f53978f99:80",
		"decimal.large.invGammaLower": "e9cfccf022d48af8:80",
		"decimal.large.invGammaUpper": "b3a100bd0843fa0b:80",
		"decimal.main.invBeta": "59bbd3973b62085c:4000",
		"decimal.main.invGammaLower": "f6b234ee2626e294:4000",
		"decimal.main.invGammaUpper": "36f092ceb6608a60:4000",
		"double.large.beta": "ab8c98546e3556a1:300",
		"double.large.gammaLower": "427f4c4920b9bd36:300",
		"double.large.gammaUpper": "6408a97a3a6004a8:300",
		"double.large.invBeta": "465aa744b9ddcc43:300",
		"double.large.invGammaLower": "49db25ab99b7589e:300",
		"double.large.invGammaUpper": "213886d7d5a77d90:300",
		"double.main.beta": "e80cdb18f23086b8:2000",
		"double.main.gammaLower": "9f5c9848d41869f:2000",
		"double.main.gammaUpper": "5e8f51201d3bd8c:2000",
		"double.main.invBeta": "5fba7827140dfe36:2000",
		"double.main.invGammaLower": "146c19ceded413a6:2000",
		"double.main.invGammaUpper": "aed662a2edc93fe4:2000",
	]
}
