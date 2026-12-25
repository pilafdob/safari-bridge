import AppKit
import SwiftUI

/// Before an update: what's new, and the user's yes. After it: what changed, and how the skill is doing.
@MainActor final class UpdateModel: ObservableObject {
  enum Stage: Equatable { case offer, installing, failed(String), done }
  enum SkillStage: Equatable { case none, old, updating, updated, failed }
  @Published var stage: Stage
  @Published var skill = SkillStage.none
  /// Where the skill is older than this version.
  @Published var places: [Assistant] = [.claude]
  var whereabouts: String { places.map(\.place).joined(separator: ", ") }
  /// The user's answer about the skill, asked before the update.
  @Published var withSkill = true
  let from: String, to: String, notes: String
  var install: () -> Void = {}, updateSkill: () -> Void = {}, close: () -> Void = {}
  init(_ stage: Stage, from: String, to: String, notes: String = "") { self.stage = stage; self.from = from; self.to = to; self.notes = notes }
}

struct UpdateView: View {
  @ObservedObject var model: UpdateModel

  var body: some View {
    VStack(spacing: 0) {
      Span(from: model.from, to: model.to, isMoving: model.stage == .installing, isDone: model.stage == .done).frame(height: 176)
      VStack(alignment: .leading, spacing: 14) {
        VStack(alignment: .leading, spacing: 4) {
          Text(title).font(.system(size: 22, weight: .semibold)).accessibilityAddTraits(.isHeader)
          Text(line).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        if model.stage == .done { news } else if !model.notes.isEmpty { notes }
        skill
        buttons
      }.padding(22)
    }.frame(width: 460).font(.system(size: 13))
  }

  private var title: String {
    switch model.stage {
    case .offer: "\(Product.name) \(model.to) is ready"
    case .installing: "Installing \(Product.name) \(model.to)"
    case .failed: "The update wasn't installed"
    case .done: "\(Product.name) is now \(model.to)"
    }
  }
  private var line: String {
    switch model.stage {
    case .offer: "Installing it restarts \(Product.name) and clears the chat in the sidebar. Safari stays open."
    case .installing: "Downloading it and checking that it comes from the maker of this copy. \(Product.name) restarts by itself."
    case .failed(let why): "\(why) You still have version \(model.from)."
    case .done: "Your settings and site rules are as you left them."
    }
  }

  private var news: some View {
    VStack(alignment: .leading, spacing: 12) {
      ForEach(Version.news, id: \.title) { n in
        HStack(alignment: .top, spacing: 12) {
          Image(systemName: n.symbol).font(.system(size: 17)).foregroundStyle(Span.orange).frame(width: 24).accessibilityHidden(true)
          VStack(alignment: .leading, spacing: 2) { Text(n.title).fontWeight(.semibold); Text(n.text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        }.accessibilityElement(children: .combine)
      }
    }
  }
  private var notes: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 7) {
        ForEach(Array(Markdown.blocks(model.notes).enumerated()), id: \.offset) { _, b in
          switch b {
          case .heading(let s): Text(Markdown.inline(s)).fontWeight(.semibold).padding(.top, 3)
          case .bullet(let s, let mark, let depth): HStack(alignment: .firstTextBaseline, spacing: 7) { Text(mark).foregroundStyle(.secondary); Text(Markdown.inline(s)) }.padding(.leading, CGFloat(depth) * 14)
          case .paragraph(let s), .quote(let s), .code(let s): Text(Markdown.inline(s))
          case .rule: Divider()
          }
        }
      }.frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
    }.frame(maxHeight: 170).fixedSize(horizontal: false, vertical: true).environment(\.openURL, OpenURLAction { _ in .discarded })
  }

  @ViewBuilder private var skill: some View {
    switch (model.skill, model.stage) {
    case (.none, _): EmptyView()
    case (.old, .offer), (.old, .failed):
      Toggle(isOn: $model.withSkill) {
        VStack(alignment: .leading, spacing: 1) {
          Text("Also update the \(Product.name) skill in \(model.whereabouts)")
          Text("It explains how to use the new features.").foregroundStyle(.secondary)
        }
      }
    case (.old, .done):
      HStack { Text("The skill in \(model.whereabouts) is older."); Spacer(); Button("Update Skill") { model.updateSkill() } }.padding(10).background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 8))
    case (.updating, _): HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Updating the skill in \(model.whereabouts)…") }
    case (.updated, _): Label("The skill in \(model.whereabouts) is up to date. Restart it to use the new one.", systemImage: "checkmark.circle.fill").symbolRenderingMode(.multicolor)
    case (.failed, _):
      Text("The skill in \(model.whereabouts) couldn't be updated. You can try again in \(Product.name)'s settings.").fixedSize(horizontal: false, vertical: true)
    case (.old, .installing): EmptyView()
    }
  }

  private var buttons: some View {
    HStack {
      Spacer()
      switch model.stage {
      case .offer, .failed:
        Button("Not Now") { model.close() }.keyboardShortcut(.cancelAction)
        Button(model.stage == .offer ? "Install and Restart" : "Try Again") { model.install() }.keyboardShortcut(.defaultAction)
      case .installing: ProgressView().controlSize(.small).accessibilityLabel("Installing")
      case .done: Button("Done") { model.close() }.keyboardShortcut(.defaultAction)
      }
    }.controlSize(.large).padding(.top, 2)
  }
}

/// The app icon's bridge, stretched from the old version to the new one. The deck is finished once the update is in.
private struct Span: View {
  static let orange = Color(red: 0.93, green: 0.43, blue: 0.23)
  let from: String, to: String, isMoving: Bool, isDone: Bool
  @Environment(\.accessibilityReduceMotion) private var still
  @StateObject private var arrival = Arrival()
  private let cream = Color(red: 0.95, green: 0.94, blue: 0.91)

  var body: some View {
    ZStack {
      LinearGradient(colors: [Color(red: 0.24, green: 0.25, blue: 0.27), Color(red: 0.15, green: 0.16, blue: 0.18)], startPoint: .top, endPoint: .bottom)
      Cable().stroke(cream.opacity(0.55), lineWidth: 3)
      Deck(part: 1).stroke(cream.opacity(0.35), style: StrokeStyle(lineWidth: 3, dash: [2, 9], dashPhase: 1))
      Deck(part: arrival.isOver ? 1 : 0.27).stroke(cream, style: StrokeStyle(lineWidth: 8))
      Towers().stroke(cream, style: StrokeStyle(lineWidth: 10, lineCap: .round))
      TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !isMoving || still)) { t in
        let swing = isMoving && !still ? sin(t.date.timeIntervalSinceReferenceDate * 2.6) * 38 : 0
        Needle().fill(cream).overlay(Needle().fill(Self.orange).mask(alignment: .top) { Rectangle().frame(height: 21) }).frame(width: 15, height: 42).rotationEffect(.degrees(arrival.isOver ? 90 : 35 + swing))
      }.padding(12).background(Circle().fill(Color(red: 0.18, green: 0.19, blue: 0.21))).overlay(Circle().stroke(Color(white: 0.62), lineWidth: 7)).frame(width: 78, height: 78).offset(y: -26)
      HStack { Text(from).foregroundStyle(cream.opacity(isDone ? 0.7 : 1)); Spacer(); Text(to).foregroundStyle(cream.opacity(arrival.isOver ? 1 : 0.7)) }
        .font(.custom("DIN Alternate", size: 17)).padding(.horizontal, 20).frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 12)
    }
    .accessibilityElement().accessibilityLabel(isDone ? "Updated from version \(from) to \(to)" : "From version \(from) to \(to)")
    .task(id: isDone) {
      guard isDone else { return }
      if !still { try? await Task.sleep(for: .milliseconds(450)) }
      withAnimation(still ? nil : .easeInOut(duration: 1.1)) { arrival.isOver = true }
    }
  }
  /// A class, because @State needs a compiler plugin that only comes with Xcode.
  @MainActor private final class Arrival: ObservableObject { @Published var isOver = false }
  private nonisolated static func towers(_ r: CGRect) -> (CGFloat, CGFloat) { (r.width * 0.27, r.width * 0.73) }
  private struct Cable: Shape {
    func path(in r: CGRect) -> Path {
      let (a, b) = Span.towers(r), top: CGFloat = 38, deck = r.height - 48
      return Path { p in
        p.move(to: CGPoint(x: 0, y: deck - 8)); p.addQuadCurve(to: CGPoint(x: a, y: top), control: CGPoint(x: a * 0.72, y: deck - 22))
        p.addQuadCurve(to: CGPoint(x: b, y: top), control: CGPoint(x: r.midX, y: deck * 2 - top - 14))
        p.addQuadCurve(to: CGPoint(x: r.width, y: deck - 8), control: CGPoint(x: r.width - a * 0.72, y: deck - 22))
      }
    }
  }
  private struct Towers: Shape {
    func path(in r: CGRect) -> Path { let (a, b) = Span.towers(r); return Path { p in for x in [a, b] { p.move(to: CGPoint(x: x, y: 34)); p.addLine(to: CGPoint(x: x, y: r.height - 26)) } } }
  }
  private struct Deck: Shape {
    var part: CGFloat
    var animatableData: CGFloat { get { part } set { part = newValue } }
    func path(in r: CGRect) -> Path { Path { p in p.move(to: CGPoint(x: 0, y: r.height - 48)); p.addLine(to: CGPoint(x: r.width * part, y: r.height - 48)) } }
  }
  private struct Needle: Shape {
    func path(in r: CGRect) -> Path { Path { p in p.move(to: CGPoint(x: r.midX, y: 0)); p.addLine(to: CGPoint(x: r.maxX, y: r.midY)); p.addLine(to: CGPoint(x: r.midX, y: r.maxY)); p.addLine(to: CGPoint(x: 0, y: r.midY)); p.closeSubpath() } }
  }
}
