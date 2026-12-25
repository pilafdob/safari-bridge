import AppKit
import SwiftUI

/// Laid out like the panel people know from Chrome: chat above, message box with mode, model and Send or Stop below.
struct SidebarView: View {
  @ObservedObject var model: SidebarModel
  @FocusState private var typing: Bool

  var body: some View {
    VStack(spacing: 0) {
      header
      if model.items.isEmpty { welcome } else { chat }
      VStack(spacing: 8) {
        if let q = model.questions.first { QuestionCard(question: q, more: model.questions.count - 1, model: model) }
        if let v = model.update { updateRow(v) }
        composer
        Text("Unofficial. \(model.assistant.name) can make mistakes, so check its work.").font(Theme.tiny).foregroundStyle(Theme.muted).lineLimit(1).minimumScaleFactor(0.8)
      }.padding(.horizontal, 12).padding(.bottom, 9)
    }
    .font(Theme.ui).foregroundStyle(Theme.text).tint(Theme.link)
    .frame(minWidth: 300, maxWidth: .infinity, minHeight: 320, maxHeight: .infinity)
    .background(Theme.surface)
    .environment(\.openURL, OpenURLAction { Self.open($0); return .handled })
    .onAppear { typing = true; model.prepare() }
    .onExitCommand { model.stop() }
  }

  private var header: some View {
    HStack(spacing: 2) {
      Text(model.title).font(.system(size: 14, weight: .medium)).lineLimit(1).truncationMode(.tail)
      Spacer(minLength: 8)
      Button { model.newChat(); typing = true } label: { Image(systemName: "square.and.pencil") }.help("New chat").accessibilityLabel("New chat").keyboardShortcut("n")
      if let settings = model.openSettings { Button(action: settings) { Image(systemName: "gearshape") }.help("Settings").accessibilityLabel("Settings") }
      Button { model.close() } label: { Image(systemName: "xmark") }.help("Close").accessibilityLabel("Close sidebar").keyboardShortcut("w")
    }
    .buttonStyle(GhostButton()).padding(.leading, 16).padding(.trailing, 8).frame(height: 46)
  }

  private var welcome: some View {
    VStack(spacing: 14) {
      Spacer()
      Logo(image: model.logo, size: 34)
      Text("What should \(model.assistant.name) do in Safari?").font(.system(size: 24)).multilineTextAlignment(.center)
      Text("I can see and use the tabs you have open, except private windows and blocked sites.").font(Theme.small).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
      Spacer(); Spacer()
    }.padding(24).frame(maxWidth: .infinity)
  }

  private var chat: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        ForEach(model.items) { ItemView(item: $0, model: model) }
        if let s = status { HStack(spacing: 8) { Working(image: model.logo); Text(s).foregroundStyle(Theme.muted) } }
      }.padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 18).frame(maxWidth: .infinity, alignment: .leading)
    }.defaultScrollAnchor(.bottom).defaultScrollAnchor(.top, for: .alignment).scrollBounceBehavior(.basedOnSize)
  }
  private var status: String? {
    if model.state == .stopping { return "Stopping…" }
    guard model.state == .working, model.questions.isEmpty else { return nil }
    return model.isThinking ? "Thinking…" : "Working…"
  }

  private func updateRow(_ version: String) -> some View {
    HStack(spacing: 8) {
      VStack(alignment: .leading, spacing: 1) {
        Text("Version \(version) is ready").foregroundStyle(Theme.secondary)
        Text("See what's new before you install it").foregroundStyle(Theme.muted)
      }.lineLimit(1)
      Spacer(minLength: 0)
      Button("See update") { model.installUpdate() }.buttonStyle(FilledButton())
    }.font(Theme.small).padding(.horizontal, 4)
  }

  private var composer: some View {
    VStack(alignment: .leading, spacing: 10) {
      if !model.attached.isEmpty {
        ScrollView(.horizontal) { HStack(spacing: 6) { ForEach(model.attached) { a in FileChip(file: a) { model.remove(a) } } } }.scrollIndicators(.never)
      }
      if let p = model.attachProblem { Text(p).font(Theme.small).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4) }
      TextField("", text: $model.draft, prompt: Text(model.items.isEmpty ? "Ask \(model.assistant.name) to do something in Safari" : "Reply to \(model.assistant.name)").foregroundStyle(Theme.muted), axis: .vertical)
        .textFieldStyle(.plain).font(.system(size: 15)).lineLimit(1...9).focused($typing).accessibilityLabel("Message")
        .onSubmit { model.send(); typing = true }
        .padding(.horizontal, 4).padding(.top, 3)
      HStack(spacing: 2) {
        Button { model.chooseFiles() } label: {
          if model.isAttaching { ProgressView().controlSize(.small) } else { Image(systemName: "paperclip") }
        }.buttonStyle(GhostButton()).disabled(model.isAttaching).help("Attach files or a folder. You can also paste or drop them here").accessibilityLabel("Attach files or a folder")
        Menu {
          Picker("Mode", selection: Binding { acts ? SidebarModel.Mode.act : .ask } set: { model.choose(mode: $0) }) {
            Label("Ask before acting", systemImage: "hand.raised").tag(SidebarModel.Mode.ask)
            Label("Act without asking", systemImage: "forward").tag(SidebarModel.Mode.act)
          }.pickerStyle(.inline)
          Text("Blocked sites and private fields stay off limits either way.")
        } label: { pill(acts ? "forward" : "hand.raised", acts ? "Act without asking" : "Ask before acting", acts ? Theme.warning : Theme.secondary) }
          .help(model.allowedForChat ? "You allowed all actions for this chat" : "What \(model.assistant.name) may do without asking")
        Spacer(minLength: 0)
        Menu {
          Picker("Model", selection: Binding { model.model } set: { model.choose(model: $0) }) {
            ForEach(model.models, id: \.id) { Text($0.name).tag($0.id) }
          }.pickerStyle(.inline)
        } label: { pill(nil, modelName, Theme.secondary) }.disabled(model.models.isEmpty).help("Model").accessibilityLabel("Model: \(modelName)")
        if model.state == .idle {
          let empty = !model.canSend
          Button { model.send(); typing = true } label: { round("arrow.up", Theme.accent.opacity(empty ? 0.45 : 1), Theme.onAccent) }.disabled(empty).help("Send").accessibilityLabel("Send message")
        } else {
          Button { model.stop() } label: { round("stop.fill", Theme.text, Theme.surface).opacity(model.state == .stopping ? 0.4 : 1) }.disabled(model.state == .stopping).help("Stop (Esc)").accessibilityLabel("Stop \(model.assistant.name)")
        }
      }.menuStyle(.button).menuIndicator(.hidden).buttonStyle(.plain)
    }
    .padding(8)
    .background(RoundedRectangle(cornerRadius: 14).fill(Theme.raised).shadow(color: .black.opacity(0.06), radius: 8, y: 3))
    .overlay {
      if model.isDropTarget {
        RoundedRectangle(cornerRadius: 14).fill(Theme.raised)
        RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.accent, lineWidth: 2)
        Label("Drop to attach", systemImage: "paperclip").foregroundStyle(Theme.text)
      } else { RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.line) }
    }
  }
  private func pill(_ symbol: String?, _ s: String, _ color: Color) -> some View {
    HStack(spacing: 5) {
      if let symbol { Image(systemName: symbol).font(.system(size: 12)) }
      Text(s).font(Theme.small).lineLimit(1)
      Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).opacity(0.7)
    }.foregroundStyle(color).padding(.horizontal, 6).frame(height: 30).contentShape(Rectangle())
  }
  private func round(_ symbol: String, _ fill: Color, _ ink: Color) -> some View {
    Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(ink).frame(width: 30, height: 30).background(RoundedRectangle(cornerRadius: 8).fill(fill)).contentShape(Rectangle())
  }
  private var acts: Bool { model.mode == .act || model.allowedForChat }
  private var modelName: String { model.models.first { $0.id == model.model }?.name.replacing(" (recommended)", with: "") ?? "Model" }

  /// A link in an answer can come from a page, so show where it really goes before opening it in the user's own Safari.
  private static func open(_ url: URL) {
    guard Markdown.isWeb(url) else { return }
    let alert = NSAlert()
    alert.messageText = "Open this link?"; alert.informativeText = url.absoluteString
    alert.addButton(withTitle: "Cancel"); alert.addButton(withTitle: "Open")
    if alert.runModal() == .alertSecondButtonReturn { NSWorkspace.shared.open(url) }
  }
}

/// The picture the app hands us, or a plain symbol if there is none.
private struct Logo: View {
  let image: NSImage?, size: CGFloat
  var body: some View {
    if let image { Image(nsImage: image).resizable().interpolation(.high).scaledToFit().frame(width: size, height: size).accessibilityHidden(true) }
    else { Image(systemName: "sparkle").font(.system(size: size * 0.8)).foregroundStyle(Theme.accent).accessibilityHidden(true) }
  }
}
private struct Working: View {
  let image: NSImage?
  @Environment(\.accessibilityReduceMotion) private var still
  var body: some View {
    TimelineView(.animation(minimumInterval: 1.0 / 20, paused: still)) { t in
      let wave = still ? 1 : sin(t.date.timeIntervalSinceReferenceDate * 4) / 2 + 0.5
      Logo(image: image, size: 17).opacity(0.55 + 0.45 * wave).scaleEffect(0.9 + 0.1 * wave)
    }
  }
}

private struct ItemView: View {
  let item: ChatItem
  @ObservedObject var model: SidebarModel

  var body: some View {
    switch item.kind {
    case .user(let s, let files):
      VStack(alignment: .trailing, spacing: 6) {
        ForEach(files) { FileChip(file: $0) }
        if !s.isEmpty {
          Text(s).lineSpacing(3).textSelection(.enabled).padding(.horizontal, 13).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.wash))
        }
      }
        .frame(maxWidth: .infinity, alignment: .trailing).padding(.leading, 40)
    case .answer(let s):
      VStack(alignment: .leading, spacing: 11) { ForEach(Array(Markdown.blocks(s).enumerated()), id: \.offset) { block($0.element) } }
        .font(Theme.answer).lineSpacing(5).textSelection(.enabled)
    case .steps(let s): steps(s)
    case .notice(let s, let isError):
      if isError {
        Text(s).font(Theme.small).foregroundStyle(Theme.warning).textSelection(.enabled).padding(.horizontal, 12).padding(.vertical, 9)
          .frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 10).fill(Theme.warning.opacity(0.09)))
      } else { Text(s).font(Theme.small).foregroundStyle(Theme.muted) }
    }
  }

  private func words(_ s: String) -> some View { Text(Markdown.inline(s)).fixedSize(horizontal: false, vertical: true) }
  @ViewBuilder private func block(_ b: Markdown.Block) -> some View {
    switch b {
    case .paragraph(let s): words(s)
    case .heading(let s): words(s).font(.system(size: 17, weight: .semibold, design: .serif)).padding(.top, 3)
    case .bullet(let s, let mark, let depth):
      HStack(alignment: .firstTextBaseline, spacing: 8) { Text(mark).foregroundStyle(Theme.secondary); words(s) }.padding(.leading, 4 + CGFloat(depth) * 16).padding(.vertical, -3)
    case .code(let s):
      ScrollView(.horizontal) { Text(s).font(.system(size: 12.5, design: .monospaced)).lineSpacing(3).padding(10) }.background(RoundedRectangle(cornerRadius: 8).fill(Theme.wash)).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.line))
    case .quote(let s): words(s).foregroundStyle(Theme.secondary).padding(.leading, 12).overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 1).fill(Theme.line).frame(width: 3) }
    case .rule: Rectangle().fill(Theme.line).frame(height: 1)
    }
  }

  /// Long runs of steps fold up; the newest stays in view.
  @ViewBuilder private func steps(_ s: [Step]) -> some View {
    let open = model.expanded.contains(item.id), foldable = s.count > 1 || s.contains { $0.image != nil || !$0.detail.isEmpty }
    VStack(alignment: .leading, spacing: 9) {
      if foldable {
        Button { if open { model.expanded.remove(item.id) } else { model.expanded.insert(item.id) } } label: {
          HStack(spacing: 5) {
            Text(open ? "Hide steps" : s.count == 1 ? "1 step" : "\(s.count) steps"); Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).rotationEffect(.degrees(open ? 90 : 0))
          }.font(Theme.small).foregroundStyle(Theme.muted).contentShape(Rectangle())
        }.buttonStyle(.plain)
      }
      ForEach(open ? s : Array(s.suffix(1))) { row($0, open) }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }

  private func row(_ s: Step, _ open: Bool) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 9) {
      Image(systemName: s.symbol).font(.system(size: 12)).frame(width: 16).foregroundStyle(Theme.muted)
      VStack(alignment: .leading, spacing: 4) {
        Text(s.title).foregroundStyle(Theme.secondary).lineLimit(open ? 8 : 2).truncationMode(.middle)
        if let n = s.pageName { Text(n).font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(open ? 3 : 1) }
        if !s.detail.isEmpty { Text(s.detail).font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(open ? 12 : 2) }
        if open, let d = s.image, let i = NSImage(data: d) {
          Image(nsImage: i).resizable().scaledToFit().frame(maxHeight: 180).clipShape(RoundedRectangle(cornerRadius: 8)).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.line)).accessibilityLabel("Screenshot")
        }
      }
      Spacer(minLength: 0)
      switch s.state {
      case .running: ProgressView().controlSize(.mini).accessibilityLabel("Running")
      case .waiting: mark("hand.raised", Theme.warning, "Needs approval")
      case .done: mark("checkmark", Theme.muted, "Done")
      case .failed: mark("xmark", Theme.danger, "Not done")
      case .stopped: mark("stop", Theme.muted, "Stopped")
      }
    }.font(Theme.small)
  }
  private func mark(_ symbol: String, _ color: Color, _ label: String) -> some View { Image(systemName: symbol).font(.system(size: 11, weight: .medium)).foregroundStyle(color).accessibilityLabel(label) }
}

/// An attached file: a small picture of it, its name and size.
private struct FileChip: View {
  let file: Attachment
  var remove: (() -> Void)?
  var body: some View {
    HStack(spacing: 8) {
      Group {
        if let i = file.thumbnail.flatMap(NSImage.init(data:)) { Image(nsImage: i).resizable().scaledToFill() }
        else { Image(systemName: file.folder == nil ? "doc" : "folder").font(.system(size: 15)).foregroundStyle(Theme.secondary) }
      }.frame(width: 34, height: 34).background(Theme.wash).clipShape(RoundedRectangle(cornerRadius: 6)).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 1) {
        Text(file.name).font(Theme.small).lineLimit(1).truncationMode(.middle)
        Text(file.details).font(Theme.tiny).foregroundStyle(Theme.muted).lineLimit(1)
      }.frame(maxWidth: 130, alignment: .leading).fixedSize(horizontal: true, vertical: false)
      if let remove {
        Button(action: remove) { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.secondary).frame(width: 22, height: 22).contentShape(Rectangle()) }
          .buttonStyle(.plain).help("Remove").accessibilityLabel("Remove \(file.name)")
      }
    }
    .padding(4).padding(.trailing, remove == nil ? 8 : 0).help(file.folder?.path ?? file.name)
    .background(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.line)).accessibilityElement(children: .contain)
  }
}

private struct QuestionCard: View {
  let question: SidebarModel.Question, more: Int
  @ObservedObject var model: SidebarModel
  private var deny: some View { Button("Deny") { model.answer(.deny) }.buttonStyle(FilledButton()) }
  private var chat: some View { Button("Allow for this chat") { model.answer(.chat) }.buttonStyle(FilledButton()).help("\(model.assistant.name) won't ask again until you start a new chat") }
  private var once: some View { Button("Allow once") { model.answer(.once) }.buttonStyle(FilledButton(look: .primary)) }

  var body: some View {
    VStack(alignment: .leading, spacing: 11) {
      Text("\(model.assistant.name) wants to act" + (more > 0 ? " (\(more) more waiting)" : "")).font(.system(size: 14, weight: .semibold))
      HStack(alignment: .firstTextBaseline, spacing: 9) {
        Image(systemName: question.step.symbol).font(.system(size: 13)).foregroundStyle(Theme.secondary)
        VStack(alignment: .leading, spacing: 3) {
          Text(question.step.title).lineLimit(6).truncationMode(.middle).textSelection(.enabled)
          if let n = question.step.pageName { Text("The page calls it: \(n)").font(.system(size: 12)).foregroundStyle(Theme.secondary).lineLimit(3) }
        }
      }
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 6) { deny; Spacer(minLength: 0); chat; once }
        VStack(alignment: .leading, spacing: 6) { chat; HStack(spacing: 6) { once; deny } }
      }.disabled(!model.answerable)
    }
    .padding(13).frame(maxWidth: .infinity, alignment: .leading)
    .background(RoundedRectangle(cornerRadius: 14).fill(Theme.raised).shadow(color: .black.opacity(0.06), radius: 8, y: 3)).overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.line))
    .accessibilityElement(children: .contain).accessibilityLabel("\(model.assistant.name) needs your approval")
  }
}
