import Foundation

/// Text in the Mac's language. The key is the English text; translations live in
/// Resources/<language>.lproj/Localizable.strings. A missing translation shows in English.
func L(_ key: String, _ args: CVarArg...) -> String {
    let t = NSLocalizedString(key, comment: "")
    return args.isEmpty ? t : String(format: t, arguments: args)
}

/// "35 %" or "35%", depending on the language.
func percentText(_ v: Double) -> String { L("%d%%", Int(v.rounded())) }

private let decimalMark = Locale.current.decimalSeparator ?? "."
private let groupMark = Locale.current.groupingSeparator ?? ","

func decimal(_ v: Double, _ digits: Int = 1) -> String {
    String(format: "%.\(digits)f", v).replacingOccurrences(of: ".", with: decimalMark)
}

func rpmText(_ v: Double) -> String {
    let n = Int(v.rounded())
    return n >= 1000 ? "\(n / 1000)\(groupMark)\(String(format: "%03d", n % 1000))" : "\(n)"
}
