// Prints the window number of the named app, for `screencapture -l`.
import CoreGraphics

let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
let match = windows.first { ($0["kCGWindowOwnerName"] as? String) == CommandLine.arguments[1] && ($0["kCGWindowLayer"] as? Int) == 0 }
if let id = match?["kCGWindowNumber"] as? Int { print(id) }
