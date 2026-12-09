import Foundation

/// Fixed paths of the installed driver (the app does not touch it: it only calls the tools).
public enum CaminhosDriver {
    public static let pacote = "/Library/Filesystems/ntfsoficial.fs"
    public static let support = pacote + "/Contents/Resources/Support"
    public static let ntfsfix = support + "/ntfsfix"
    public static let probe = support + "/ntfs-3g.probe"
    public static let ntfsrecover = support + "/ntfsrecover"
    public static let mkntfs = support + "/mkntfs"
    public static let ntfslabel = support + "/ntfslabel"
    /// Driver preferences (the same ones ntfsoficial.util reads).
    public static let preferencias = "/Library/Preferences/com.danielmanske.ntfsoficial.plist"
    /// Where the mount dispatcher stores the "read-only" reason (<disk>.motivo).
    public static let pastaMotivos = "/private/var/tmp/ntfsoficial"
}
