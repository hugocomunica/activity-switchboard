import Foundation

/// Texto en el idioma del Mac. La clave es el texto en español; las traducciones están en
/// Recursos/<idioma>.lproj/Localizable.strings. Si falta una traducción, sale en español.
func L(_ es: String, _ args: CVarArg...) -> String {
    let t = NSLocalizedString(es, comment: "")
    return args.isEmpty ? t : String(format: t, arguments: args)
}

/// "35 %" o "35%", según el idioma.
func percentText(_ v: Double) -> String { L("%d %%", Int(v.rounded())) }

private let decimalMark = Locale.current.decimalSeparator ?? "."
private let groupMark = Locale.current.groupingSeparator ?? ","

func decimal(_ v: Double, _ digits: Int = 1) -> String {
    String(format: "%.\(digits)f", v).replacingOccurrences(of: ".", with: decimalMark)
}

func rpmText(_ v: Double) -> String {
    let n = Int(v.rounded())
    return n >= 1000 ? "\(n / 1000)\(groupMark)\(String(format: "%03d", n % 1000))" : "\(n)"
}
