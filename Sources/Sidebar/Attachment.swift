import AppKit
import ImageIO
import PDFKit
import UniformTypeIdentifiers

/// A file or picture the user added to a message. It's kept in memory only and forgotten with the chat.
struct Attachment: Identifiable, Equatable, Sendable {
  /// What Claude gets to see. `none` is a file it can't read, which it can still upload.
  enum Content: Equatable, Sendable { case image(Data), pdf(Data), text(String), folder(AttachedFolder), none }
  struct Problem: Error { var text: String }

  static let largest = 10 << 20, mostFiles = 10, mostSent = 20 << 20, longestText = 100_000
  let id = UUID()
  /// How Claude names it in file_upload. Set when the message is sent.
  var key = ""
  var name: String
  let data: Data, content: Content, kind: String
  let thumbnail: Data?

  /// Reads a file the user picked. A folder is only counted: Claude looks inside when it needs to.
  init(file: URL) throws {
    let folder = try? file.resolvingSymlinksInPath().resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
    if folder?.isDirectory == true, folder?.isPackage != true {
      self.init(folder: try AttachedFolder(file))
      return
    }
    let shown = Self.clean(file.lastPathComponent), info = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
    guard info?.isRegularFile == true else { throw Problem(text: "“\(shown)” isn't a file or folder.") }
    guard (info?.fileSize ?? .max) <= Self.largest else { throw Problem(text: "“\(shown)” is larger than 10 MB.") }
    guard let data = try? Data(contentsOf: file) else { throw Problem(text: "“\(shown)” couldn't be read.") }
    try self.init(name: shown, data: data)
  }

  private init(folder f: AttachedFolder) { name = Self.clean(f.name); data = Data(); content = .folder(f); kind = "Folder"; thumbnail = nil }

  init(name: String, data: Data) throws {
    let name = Self.clean(name)
    guard !data.isEmpty else { throw Problem(text: "“\(name)” is empty.") }
    guard data.count <= Self.largest else { throw Problem(text: "“\(name)” is larger than 10 MB.") }
    let type = UTType(filenameExtension: (name as NSString).pathExtension)
    self.name = name; self.data = data
    var kind = type?.preferredFilenameExtension?.uppercased() ?? "File"
    if type?.conforms(to: .svg) != true, let small = Self.picture(data, 1568, 0.88) {
      content = .image(small); thumbnail = Self.picture(data, 128, 0.8)
    } else if data.starts(with: Data("%PDF".utf8)) {
      let pdf = PDFDocument(data: data), first = pdf?.isLocked == false ? pdf?.page(at: 0)?.thumbnail(of: CGSize(width: 128, height: 128), for: .cropBox).tiffRepresentation : nil
      content = pdf?.isLocked == false && (1...100).contains(pdf?.pageCount ?? 0) ? .pdf(data) : .none; thumbnail = first; kind = "PDF"
    } else { content = Self.text(data, type).map(Content.text) ?? .none; thumbnail = nil }
    self.kind = kind
  }

  /// A smaller copy without the picture's hidden details, such as where a photo was taken. Uploads use the original.
  static func picture(_ data: Data, _ side: Int, _ quality: Double) -> Data? {
    let how = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: side] as [CFString: Any]
    guard let source = CGImageSourceCreateWithData(data as CFData, nil), let type = CGImageSourceGetType(source), UTType(type as String)?.conforms(to: .image) == true,
          let image = CGImageSourceCreateThumbnailAtIndex(source, 0, how as CFDictionary),
          let page = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
    let all = CGRect(x: 0, y: 0, width: image.width, height: image.height)
    page.setFillColor(.white); page.fill(all); page.draw(image, in: all)  // transparent parts would turn black
    return page.makeImage().flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .jpeg, properties: [.compressionFactor: quality]) }
  }

  static func wholeText(_ data: Data, _ type: UTType?) -> String? {
    let word = UTType(filenameExtension: "docx")
    let rich: NSAttributedString.DocumentType? = type == nil ? nil : type == .rtf ? .rtf : type == word ? .officeOpenXML : nil
    let all = rich.map { (try? NSAttributedString(data: data, options: [.documentType: $0], documentAttributes: nil))?.string } ?? (data.contains(0) ? nil : String(data: data, encoding: .utf8))
    return all?.allSatisfy(\.isWhitespace) == false ? all : nil
  }
  private static func text(_ data: Data, _ type: UTType?) -> String? {
    guard let all = wholeText(data, type) else { return nil }
    return all.count > longestText ? all.prefix(longestText) + "\n---\nCut at \(longestText) characters." : all
  }

  /// A name is shown to the user and to Claude, so it can't hide anything or start a new line.
  private static func clean(_ s: String) -> String {
    let bad = CharacterSet.controlCharacters.union(.newlines).union(.illegalCharacters).union(CharacterSet(charactersIn: "/"))
    let one = String(String.UnicodeScalarView(s.unicodeScalars.map { bad.contains($0) ? "_" : $0 }))
    return one.isEmpty ? "File" : one.count <= 120 ? one : one.prefix(80) + "…" + one.suffix(30)
  }

  var folder: AttachedFolder? { if case .folder(let f) = content { f } else { nil } }
  var details: String { folder?.details ?? "\(kind), \(ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file))" }
  /// About how much of a message it takes up.
  var weight: Int { switch content { case .image(let d), .pdf(let d): d.count; case .text(let s): s.utf8.count; case .folder, .none: 0 } }

  /// The parts of the message that hold it.
  var blocks: [[String: Any]] {
    func label(_ s: String) -> [String: Any] { ["type": "text", "text": "Attached file \(name.debugDescription) (\(key)). \(s)"] }
    func file(_ kind: String, _ type: String, _ d: Data) -> [String: Any] { ["type": kind, "source": ["type": "base64", "media_type": type, "data": d.base64EncodedString()]] }
    switch content {
    case .image(let d): return [label("The picture:"), file("image", "image/jpeg", d)]
    case .pdf(let d): return [label("The document:"), file("document", "application/pdf", d)]
    case .text(let s): return [label("Its text:"), ["type": "document", "source": ["type": "text", "media_type": "text/plain", "data": s]]]
    case .folder(let f): return [["type": "text", "text": f.label]]
    case .none: return [label("You can't read this kind of file, but you can upload it.")]
    }
  }
}

/// What a paste or a drop holds.
@MainActor enum Pasted {
  static let types: [NSPasteboard.PasteboardType] = [.fileURL, .png, .tiff, .string]
  static func files(_ p: NSPasteboard) -> [URL] { p.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? [] }
  static func picture(_ p: NSPasteboard) -> Data? {
    if let png = p.data(forType: .png) { return png }
    return p.data(forType: .tiff).flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:])
  }
}

/// Holds the sidebar and takes whatever is dropped anywhere on it.
final class DropView: NSView {
  private let model: SidebarModel
  init(_ content: NSView, _ model: SidebarModel) {
    self.model = model; super.init(frame: content.frame)
    content.frame = bounds; content.autoresizingMask = [.width, .height]; addSubview(content)
    registerForDraggedTypes(Pasted.types)
  }
  required init?(coder: NSCoder) { nil }
  override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { model.isDropTarget = s.draggingSourceOperationMask.contains(.copy); return model.isDropTarget ? .copy : [] }
  override func draggingExited(_ s: NSDraggingInfo?) { model.isDropTarget = false }
  override func draggingEnded(_ s: NSDraggingInfo) { model.isDropTarget = false }
  override func performDragOperation(_ s: NSDraggingInfo) -> Bool {
    let p = s.draggingPasteboard, files = Pasted.files(p)
    if !files.isEmpty { model.attach(files) } else if let d = Pasted.picture(p) { model.attach(picture: d) }
    else if let t = p.string(forType: .string) { model.draft += t } else { return false }
    return true
  }
}
