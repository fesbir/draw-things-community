import SwiftUI

struct StyleLibrary: View {
  @Binding var texts: PromptPair
  @Binding var shown: Bool
  @ViewState private var query = ""
  @ViewState private var grid = true
  @ViewState private var name = ""
  @ViewState private var custom: [PromptStyle] = []
  private let key = "WorkspacePromptStyles"
  private var filtered: [PromptStyle] {
    (custom + PromptStyle.presets).filter {
      query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)
    }
  }
  private func store() {
    if let data = try? JSONEncoder().encode(custom) { UserDefaults.standard.set(data,forKey:key) }
  }
  var body: some View {
    VStack(spacing:10) {
      HStack {
        TextField("Buscar",text:$query).textFieldStyle(.roundedBorder)
        Picker("Vista",selection:$grid) {
          Image(systemName:"square.grid.2x2").tag(true).accessibilityLabel("Cuadrícula")
          Image(systemName:"list.bullet").tag(false).accessibilityLabel("Lista")
        }.labelsHidden().pickerStyle(.segmented).frame(width:75)
      }
      ScrollView {
        LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:grid ? 2 : 1),spacing:7) {
          ForEach(filtered) { style in
            Button {
              texts = style.apply(to:texts)
              shown = false
            } label: {
              HStack {
                Image(systemName:style.symbol).foregroundStyle(.secondary)
                Text(style.name).lineLimit(2)
                Spacer(minLength:0)
              }.padding(8).frame(maxWidth:.infinity,minHeight:grid ? 52 : 32)
                .background(.white,in:RoundedRectangle(cornerRadius:8)).contentShape(Rectangle())
            }.buttonStyle(.plain).help(style.texts.positive + "\n" + style.texts.negative)
              .contextMenu {
                if custom.contains(where:{ $0.id == style.id }) {
                  Button("Quitar de mis estilos") { custom.removeAll { $0.id == style.id }; store() }
                }
              }
          }
        }
        if filtered.isEmpty { Text("Sin coincidencias").foregroundStyle(.secondary) }
      }
      Divider()
      Text("Guarda ambos textos en este Mac. Usa {prompt} para insertar el texto actual al aplicar el estilo.")
        .font(.caption).foregroundStyle(.secondary)
      HStack {
        TextField("Nombre del estilo",text:$name)
        Button("Guardar") {
          custom.insert(PromptStyle(name:name,texts:texts),at:0)
          store()
          name = ""
          query = ""
        }.disabled(name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || texts.empty)
      }
    }.padding(12).frame(width:332,height:358).background(Color(white:0.96))
      .onAppear {
        if let data = UserDefaults.standard.data(forKey:key),
          let styles = try? JSONDecoder().decode([PromptStyle].self,from:data) { custom = styles }
      }
  }
}

struct Timeline: View {
  let index: Int
  let count: Int
  let title: String
  let move: (Int) -> Void
  @ViewState private var preview: Int?
  var thumbnail: ((Int) -> Revision?)? = nil
  var textPreview: ((Int) -> PromptPair?)? = nil
  var body: some View {
    HStack(spacing:10) {
      HStack(spacing:0) {
        Button { move(index-1) } label: { Image(systemName:"arrow.uturn.backward").frame(width:30,height:23) }
          .disabled(index <= 0).accessibilityLabel("Anterior · " + title)
        Divider().frame(height:23)
        Button { move(index+1) } label: { Image(systemName:"arrow.uturn.forward").frame(width:30,height:23) }
          .disabled(index+1 >= count).accessibilityLabel("Siguiente · " + title)
      }.buttonStyle(.plain).font(.caption).overlay(Capsule().stroke(.black.opacity(0.14)))
      Slider(value:Binding(get:{ Double(preview ?? index) },set:{ preview = Int($0.rounded()) }),
        in:0...Double(max(1,count-1)),step:1,onEditingChanged:{ changing in
          if !changing, let target = preview { preview = nil; move(target) }
        }).disabled(count < 2).accessibilityLabel(title)
        .opacity(0.02)
        .overlay {
          GeometryReader { area in
            let ratio = min(1,max(0,Double(preview ?? index)/Double(max(1,count-1))))
            let x = max(0,area.size.width-14)*ratio
            ZStack(alignment:.leading) {
              Capsule().fill(.black.opacity(0.085)).frame(height:4.5)
              if count > 1 { Capsule().fill(Color(red:0.39,green:0.7,blue:0.94)).frame(width:x+7,height:4.5) }
              Circle().fill(count > 1 ? Color.white : Color(white:0.95)).frame(width:13,height:13)
                .overlay(Circle().stroke(.black.opacity(0.075),lineWidth:0.5))
                .shadow(color:.black.opacity(0.19),radius:1,y:1).offset(x:x)
            }.frame(height:area.size.height)
          }.allowsHitTesting(false).accessibilityHidden(true)
        }
        .accessibilityAdjustableAction { move(index + ($0 == .increment ? 1 : -1)) }
        .overlay(alignment:.bottom) {
          if let preview {
            VStack {
              if let entry = thumbnail?(preview) {
                RevisionThumbnail(entry:entry).frame(width:105,height:85)
                Text(entry.title).font(.caption)
              }
              if let pair = textPreview?(preview) {
                VStack(alignment:.leading,spacing:4) {
                  if pair.empty { Text("Sin descripción").foregroundStyle(.secondary) }
                  if !pair.positive.isEmpty { Text(verbatim:pair.positive).lineLimit(3) }
                  if !pair.negative.isEmpty {
                    Label(pair.negative,systemImage:"minus.circle").lineLimit(2).foregroundStyle(.secondary)
                  }
                }.font(.caption).frame(maxWidth:204,alignment:.leading)
              }
              Text("\(preview+1) / \(count)").font(.caption).monospacedDigit()
            }.padding(7).background(.regularMaterial,in:RoundedRectangle(cornerRadius:10))
              .shadow(radius:5).offset(y:-28).allowsHitTesting(false)
          }
        }
    }.padding(.horizontal,13).frame(height:42)
  }
}

struct PromptEditor: View {
  @ObservedObject var session: Session
  @Binding var negative: Bool
  let height: CGFloat
  @Binding var history: PromptHistory
  @ViewState private var splitRatio:CGFloat = 0.5
  @GestureState private var splitDrag:CGFloat = 0
  @FocusState private var focusedNegative:Bool?
  @ViewState private var pending: Task<Void,Never>?

  private func editor(_ minus:Bool) -> some View {
    TextEditor(text:minus ? $session.flow.negative : $session.flow.prompt)
      .focused($focusedNegative,equals:minus)
      .font(.system(size:13)).lineSpacing(4).foregroundStyle(Color(red:0.13,green:0.14,blue:0.18)).scrollContentBackground(.hidden)
      .accessibilityLabel(minus ? "Descripción negativa" : "Descripción positiva")
      .overlay(alignment:.topLeading) {
        if (minus ? session.flow.negative : session.flow.prompt).isEmpty {
          Text(minus ? "Qué evitar…" : "Describe la escena…").foregroundStyle(.tertiary)
            .padding(.leading,5).allowsHitTesting(false)
        }
      }
  }

  private var separator:some View {
    ZStack {
      Divider()
      Capsule().fill(Color.gray.opacity(0.4)).frame(width:24,height:3)
    }.frame(height:9).contentShape(Rectangle())
      .gesture(DragGesture(minimumDistance:2,coordinateSpace:.global)
        .updating($splitDrag) { value,state,_ in state = value.translation.height }
        .onEnded { value in
          splitRatio = PromptSplit(height:height,ratio:splitRatio,translation:value.translation.height).ratio
        })
      .onTapGesture(count:2) { splitRatio = 0.5 }
      .help("Arrastra para repartir el espacio entre las descripciones. Doble clic para igualarlas.")
      .accessibilityElement().accessibilityLabel("Espacio de la descripción positiva")
      .accessibilityValue(Double(PromptSplit(height:height,ratio:splitRatio).ratio).formatted(.percent.precision(.fractionLength(0))))
      .accessibilityAdjustableAction { direction in
        splitRatio = PromptSplit(height:height,ratio:splitRatio,translation:direction == .increment ? 10 : -10).ratio
      }
  }

  var body: some View {
    let split = PromptSplit(height:height,ratio:splitRatio,translation:splitDrag)
    let timeline = history.including(session.flow.texts)
    return VStack(spacing:0) {
      VStack(spacing:0) {
        editor(false).frame(height:negative ? split.positive : height-5)
        if negative {
          separator
          HStack(alignment:.top,spacing:2) {
            Image(systemName:"minus.circle").foregroundStyle(.red).font(.caption).padding(.top,3)
            editor(true)
          }.frame(height:split.negative)
        }
      }.padding(.horizontal,10).padding(.bottom,5).frame(height:height)
      Divider()
      Timeline(index:timeline.index,count:timeline.items.count,title:"Historial de texto",move:{ target in
        pending?.cancel()
        var current = history.including(session.flow.texts)
        let restored = current.move(target)
        history = current
        session.flow.texts = restored
        if !restored.negative.isEmpty { negative = true }
      },textPreview:{ timeline.items.indices.contains($0) ? timeline.items[$0] : nil })
    }.task(id:negative) {
      // Wait for the new TextEditor to enter the focus chain.
      await Task.yield()
      if !Task.isCancelled { focusedNegative = negative }
    }.onAppear {
      history.append(session.flow.texts)
    }.onChange(of:session.flow.texts) { pair in
      pending?.cancel()
      guard pair != history.items[history.index] else { return }
      pending = Task { @MainActor in
        try? await Task.sleep(nanoseconds:400_000_000)
        if !Task.isCancelled && session.flow.texts == pair { history.append(pair) }
      }
    }.onDisappear { pending?.cancel() }
  }
}
