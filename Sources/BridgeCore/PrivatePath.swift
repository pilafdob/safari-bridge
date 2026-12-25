import Foundation

/// Places Claude never gets files from. Keys, logins and app data live in hidden folders and in Library.
enum PrivatePath {
  static func reason(_ path: String) -> String? {
    let parts = path.split(separator: "/").map { $0.lowercased() }  // Mac file names ignore case
    if parts.contains(where: { $0.hasPrefix(".") }) { return "hidden, or in a hidden folder" }
    if let i = parts.firstIndex(of: "library"), !["mobile documents", "cloudstorage"].contains(parts.dropFirst(i + 1).first ?? "") { return "in a Library folder" }
    return nil
  }
  /// Such a name could show the user, or tell Claude, something other than where the file is.
  static func isMisleading(_ path: String) -> Bool { path.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) } }
}
