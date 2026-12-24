//
//  SeekSymbol.swift
//  UnwatchedShared
//

public enum SeekSymbol {
    private static let numbered: Set<Double> = [5, 10, 15, 30, 45, 60, 75, 90]

    public static func name(forward: Bool, seconds: Double) -> String {
        let base = forward ? "goforward" : "gobackward"
        return numbered.contains(seconds) ? "\(base).\(Int(seconds))" : base
    }
}
