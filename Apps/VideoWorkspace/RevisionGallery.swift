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
      }.stroke(lineWidth:1.35).frame(width:14,height:14)
    } else {
      Image(systemName:filter.symbol)
    }
  }
}

struct RevisionGallery: View {
  @ObservedObject var session: Session
  @Binding var filter: RevisionFilter
  @Environment(\.dismiss) private var dismiss
  private let coral = Color(red:0.99,green:0.37,blue:0.30)

  var body: some View {
    let entries = session.history.gallery(filter)
    VStack(spacing:0) {
      HStack {
        Text(filter.heading(entries)).font(.system(size:14,weight:.semibold))
        Spacer()
        Button { dismiss() } label: {
          Image(systemName:"xmark").font(.system(size:15)).frame(width:24,height:24)
        }.buttonStyle(.plain).keyboardShortcut(.cancelAction).accessibilityLabel("Cerrar historial")
      }.padding(.leading,19).padding(.trailing,11).frame(height:40)
      Divider()
      ScrollView {
        LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:4),count:3),spacing:10) {
          ForEach(entries) { entry in
            let selected = session.displayedRevision == entry.id
            Button {
              session.open(entry)
              if session.displayedRevision == entry.id { dismiss() }
            } label: {
              Color.clear.aspectRatio(1,contentMode:.fit)
                .overlay(RevisionThumbnail(entry:entry,large:true).padding(4))
                .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(.black.opacity(selected ? 0.34 : 0),lineWidth:1.5))
                .contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(session.running)
              .accessibilityLabel(entry.title + " · " + entry.date.formatted())
              .accessibilityAddTraits(selected ? .isSelected : [])
              .help(entry.title + " · " + entry.date.formatted())
          }
        }.padding(.horizontal,13).padding(.vertical,14)
      }.id(filter)
      Divider()
      HStack(spacing:0) {
        ForEach(RevisionFilter.allCases,id:\.self) { option in
          Button { filter = option } label: {
            VStack(spacing:4) {
              HistorySymbol(filter:option).font(.system(size:14)).frame(height:17)
              Text(option.title).font(.system(size:10))
            }.frame(maxWidth:.infinity,minHeight:52)
              .foregroundStyle(filter == option ? coral : Color(red:0.39,green:0.43,blue:0.49))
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
