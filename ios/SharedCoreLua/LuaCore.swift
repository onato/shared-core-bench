import Foundation
@_exported import SharedCoreLuaBridge

public enum LuaCore {
    /// The directory `scb_open` loads `shared_core` from: `core-lua/src`, copied into this framework.
    public static let directory = Bundle(for: Anchor.self).bundleURL.appending(path: "src")

    private final class Anchor {}
}
