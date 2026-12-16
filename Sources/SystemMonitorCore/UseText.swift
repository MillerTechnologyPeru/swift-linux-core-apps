//
//  UseText.swift
//  CoreApps
//

import FilesCore

/// How the figures are written.
public enum UseText {

    /// "37%", and "0.4%" for less than ten.
    public static func percent(_ fraction: Double) -> String {
        let value = max(0, fraction.isFinite ? fraction : 0) * 100
        guard value < 9.95 else { return "\(Int(value.rounded()))%" }
        let tenths = Int((value * 10).rounded())
        return tenths % 10 == 0 ? "\(tenths / 10)%" : "\(tenths / 10).\(tenths % 10)%"
    }

    /// "1.5 MB/s".
    public static func rate(_ bytes: Double) -> String {
        ByteCount.format(Int64(max(0, bytes.isFinite ? bytes : 0).rounded())) + "/s"
    }
}
