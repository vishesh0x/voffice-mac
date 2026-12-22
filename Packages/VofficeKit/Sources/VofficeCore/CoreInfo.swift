// VofficeCore is the UniFFI binding of voffice-core. scripts/build-core.sh writes the binding, DocumentsFFI.swift,
// beside this file; it is generated on every build and never committed.

/// Facts about the core binding that do not come from the generated file.
public enum CoreInfo {
    /// The voffice-core version the app is built against is in Generated/CORE_VERSION; this is the version the app
    /// code expects (checked by a test).
    public static let expectedVersion = "2.4.0"
}
