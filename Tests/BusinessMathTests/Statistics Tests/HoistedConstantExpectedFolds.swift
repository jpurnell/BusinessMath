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
///
/// **All 18 were recorded again on 2026-12-25** (`agent/noncentral-residuals`), when the incomplete gamma and beta and their
/// inverses changed in their last digits on purpose (the step terms and expansions in two words, the solvers' fixed-point
/// acceptance). A fold cannot say whether a value moved towards the truth, so before the recording every one of the 13,800
/// `Double` and 6,120 decimal values behind these folds was compared with mpmath at 50 digits
/// (`Scripts/reference-fixtures/check_rerecorded_values.py` on the values `ReRecordDumpTests` writes): the forward functions are
/// within 0.50 units in the last place (1.74 for the incomplete beta) where the values they replace were up to 3,214 off, and
/// every inverse is within its bound. The output is `Scripts/reference-fixtures/evidence/2026-12-25_rerecord/check_all_final.txt`.
enum HoistedConstantExpectedFolds {
	static let table: [String: String] = [
		"decimal.large.invBeta": "b22271bb03470f26:80",
		"decimal.large.invGammaLower": "1060dbb7db68618c:80",
		"decimal.large.invGammaUpper": "28e050f2e866629f:80",
		"decimal.main.invBeta": "cbe3b8e925016c15:4000",
		"decimal.main.invGammaLower": "a724f4dc065a7fdd:4000",
		"decimal.main.invGammaUpper": "1344b1ff8b9ea127:4000",
		"double.large.beta": "2047e2a73aaa4b91:300",
		"double.large.gammaLower": "6ff29b30acaf4acb:300",
		"double.large.gammaUpper": "21865b3d1647b14c:300",
		"double.large.invBeta": "ebf7273695dcee6d:300",
		"double.large.invGammaLower": "36ac758e3a48a59a:300",
		"double.large.invGammaUpper": "4ec28e5dc4acb48d:300",
		"double.main.beta": "1640ce21ab3895c3:2000",
		"double.main.gammaLower": "a32569886c8480dd:2000",
		"double.main.gammaUpper": "ba6eaea244dd6c4e:2000",
		"double.main.invBeta": "1f3e140a328cf707:2000",
		"double.main.invGammaLower": "9efb6368f8042ea9:2000",
		"double.main.invGammaUpper": "7e62cb312542f631:2000",
	]
}
