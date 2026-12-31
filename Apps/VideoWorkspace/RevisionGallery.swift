import SwiftUI

struct HistorySymbol: View {
  let filter: RevisionFilter
  var body: some View {
    if filter == .recent {
      Path { path in
        path.addEllipse(in:CGRect(x:0,y:10,width:4,height:4))
        path.move(to:CGPoint(x:3.5,y:10.5))
        path.addLine(to:CGPoint(x:10.5,y:3.5))
        path.addEllipse(in:CGRect(x:10,y:0,width:4,height:4))
      }.stroke(lineWidth:1.05).frame(width:14,height:14).scaleEffect(0.78)
    } else if filter == .generated {
      Path { p in
        p.move(to:CGPoint(x:1,y:5))
        p.addLine(to:CGPoint(x:11,y:5))
        p.addCurve(to:CGPoint(x:1,y:5),control1:CGPoint(x:12,y:15),control2:CGPoint(x:0,y:15))
        p.move(to:CGPoint(x:11,y:5))
        p.addCurve(to:CGPoint(x:10,y:10),control1:CGPoint(x:15,y:5),control2:CGPoint(x:14,y:10))
        p.move(to:CGPoint(x:1,y:12.5))
        p.addLine(to:CGPoint(x:12,y:12.5))
        for x in [4,6,8] {
          p.move(to:CGPoint(x:x,y:1))
          p.addLine(to:CGPoint(x:x,y:3))
        }
      }.stroke(style:StrokeStyle(lineWidth:1,lineCap:.round,lineJoin:.round)).frame(width:14,height:14)
    } else {
      Image(systemName:filter.symbol)
    }
  }
}

struct RevisionGallery<Actions:View>: View {
  @ObservedObject var session: Session
  @Binding var filter: RevisionFilter
  let actions:(Revision) -> Actions
  @ViewState private var cursor:UUID?
  @Environment(\.dismiss) private var dismiss
  private let coral = Color(red:0.99,green:0.37,blue:0.30)

  var body: some View {
    let entries = session.history.gallery(filter)
    VStack(spacing:0) {
      HStack {
        Text(filter.heading(entries)).font(.system(size:14,weight:.medium))
        Spacer()
        Button { dismiss() } label: {
          Image(systemName:"xmark").font(.system(size:15,weight:.light)).frame(width:24,height:24)
        }.buttonStyle(.plain).keyboardShortcut(.cancelAction).accessibilityLabel("Cerrar historial")
      }.padding(.leading,19).padding(.trailing,11).frame(height:40)
      Divider()
      ScrollViewReader { proxy in
        ScrollView {
          LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:4),count:GalleryStep.columns),spacing:10) {
            ForEach(entries) { entry in
              let selected = (cursor ?? session.displayedRevision) == entry.id
              Button {
                session.open(entry)
                if session.displayedRevision == entry.id { dismiss() }
              } label: {
                Color.clear.aspectRatio(1,contentMode:.fit)
                  .overlay(RevisionThumbnail(entry:entry,large:true).padding(4))
                  .overlay(RoundedRectangle(cornerRadius:11).strokeBorder(Color(red:0.72,green:0.75,blue:0.78).opacity(selected ? 1 : 0),lineWidth:1.5))
                  .contentShape(Rectangle())
              }.buttonStyle(.plain).disabled(session.running)
                .accessibilityLabel(entry.title + " · " + entry.date.formatted())
                .accessibilityAddTraits(selected ? .isSelected : [])
                .overlay(alignment:.bottomTrailing) {
                  ClipButton(session:session,entry:entry,badge:true,opened:{ dismiss() }).padding(9)
                }
                .contextMenu { actions(entry) }
                .help(entry.title + " · " + entry.date.formatted())
            }
          }.padding(.horizontal,13).padding(.vertical,14)
        }.id(filter)
          .onAppear {
            if let selected = session.displayedRevision, entries.contains(where:{ $0.id == selected }) {
              proxy.scrollTo(selected)
            }
          }
          .onChange(of:filter) { _ in cursor = nil }
          .background {
            GalleryKeys { step in
              guard !session.running, !entries.isEmpty else { return }
              let index = entries.firstIndex { $0.id == (cursor ?? session.displayedRevision) }
              if let step {
                let target = index.flatMap { step.destination(from:$0,count:entries.count) } ?? 0
                cursor = entries[target].id
                proxy.scrollTo(entries[target].id)
              } else if let index {
                let entry = entries[index]
                session.open(entry)
                if session.displayedRevision == entry.id { dismiss() }
              }
            }
          }
      }
      Divider()
      HStack(spacing:0) {
        ForEach(RevisionFilter.allCases,id:\.self) { option in
          Button { filter = option } label: {
            VStack(spacing:4) {
              HistorySymbol(filter:option).font(.system(size:14,weight:.light)).frame(height:17)
              Text(option.title).font(.system(size:10))
            }.frame(maxWidth:.infinity,minHeight:52)
              .foregroundStyle(filter == option ? coral : Color(red:0.33,green:0.37,blue:0.42))
              .overlay(alignment:.top) {
                if filter == option { Rectangle().fill(coral).frame(height:3) }
              }.contentShape(Rectangle())
          }.buttonStyle(.plain).accessibilityLabel(option.title)
            .accessibilityAddTraits(filter == option ? .isSelected : [])
        }
      }
    }.frame(width:447,height:493).background(Color(red:0.955,green:0.96,blue:0.97))
  }
}

// Scope shortcuts to the gallery sheet. Leave other windows and modified keys alone.
private struct GalleryKeys:NSViewRepresentable {
  let handle:(GalleryStep?) -> Void

  final class Receiver:NSView {
    var handle:((GalleryStep?) -> Void)?
    var monitor:Any?
    func stop() {
      if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
    }
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      stop()
      guard window != nil else { return }
      monitor = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
        guard let self, let window = self.window, event.window === window,
          window.attachedSheet == nil, !(window.firstResponder is NSTextView),
          event.modifierFlags.intersection([.command,.control,.option,.shift]).isEmpty
        else { return event }
        switch event.keyCode {
        case 123: self.handle?(.left)
        case 124: self.handle?(.right)
        case 125: self.handle?(.down)
        case 126: self.handle?(.up)
        case 36,76: self.handle?(nil)
        default: return event
        }
        return nil
      }
    }
  }
  func makeNSView(context:Context) -> Receiver { Receiver() }
  func updateNSView(_ view:Receiver,context:Context) { view.handle = handle }
  static func dismantleNSView(_ view:Receiver,coordinator:()) { view.stop(); view.handle = nil }
}
