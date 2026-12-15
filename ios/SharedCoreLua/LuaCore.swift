import Foundation
@_exported import SharedCoreLuaBridge

public enum LuaCore {
    /// The directory `scb_open` loads `shared_core` from: `core-lua/src`, copied into this framework.
    public static let directory = bundle.appending(path: "src")
    /// The directory that holds `dkjson.lua`, which `shared_core.workloads` requires and `scb_open` doesn't look for.
    public static let dkjsonDirectory = bundle

    private static let bundle = Bundle(for: Anchor.self).bundleURL

    private final class Anchor {}
}
