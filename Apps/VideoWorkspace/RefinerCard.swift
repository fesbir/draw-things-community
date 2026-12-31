import SwiftUI

extension Session {
  func chooseRefiner(_ model:CatalogModel?) {
    guard !running else { return }
    if let model {
      guard let base = models.first(where:{ !$0.isAdapter && $0.file == flow.model }),
        model.canRefine(base), components.missing(model.components).isEmpty else { return }
    }
    guard flow.extras?.refinerModel != model?.file, preserveChanges() else { return }
    var next = flow
    next.setRefiner(model?.file)
    if model != nil {
      for file in next.adapterWeights(control:false).keys where next.adapterModes?[file] == nil {
        guard let lora = models.first(where:{ $0.file == file && $0.kind == "lora" }),
          let stages = stages(lora,request:next), stages.compatible else { continue }
        next.setAdapterStage(stages.preferred,for:file)
      }
    }
    flow = next
    record(action:model.map { "Refinador · " + $0.name } ?? "Desactivar refinador")
  }

  func reviewRefiner(_ file:String) {
    libraryFilter = 0
    inputFilter = .all
    search = file
    browsing = true
  }
}

struct RefinerCard:View {
  @ObservedObject var session:Session
  @ViewState private var choosing = false

  var body:some View {
    let flow = session.flow
    let selected = session.refinement(flow)
    let amount = Binding<Double>(get:{ session.flow.extras?.refinerStart ?? 0.85 },set:{ value in
      if value.isFinite { session.flow.extras?.refinerStart = min(1,max(0,(value*1000).rounded()/1000)) }
    })
    Card("Refinador","El modelo principal inicia la generación. El refinador toma el relevo en la parte final del muestreo. Ajusta cuándo empieza y qué LoRA usa cada etapa.") {
      Button { choosing = true } label: {
        HStack {
          Text(selected?.name ?? flow.extras?.refinerModel ?? "Desactivado")
            .lineLimit(1).truncationMode(.middle)
          Spacer()
          Image(systemName:"chevron.down").font(.caption)
        }.well().contentShape(Rectangle())
      }.buttonStyle(.plain).help(flow.extras?.refinerModel ?? "Elegir un segundo modelo")
        .popover(isPresented:$choosing,arrowEdge:.trailing) {
          RefinerList(session:session,shown:$choosing)
        }
      if let file = flow.extras?.refinerModel {
        if let selected {
          let missing = session.components.missing(selected.components)
          if !missing.isEmpty {
            Button("Revisar archivos pendientes (\(missing.count))") { session.reviewRefiner(file) }
              .font(.caption).help(missing.joined(separator:"\n"))
          }
          VStack(spacing:3) {
            HStack {
              Text("Inicio").font(.caption)
              Spacer()
              ParameterField(title:"Inicio del refinador",value:amount,range:0...1,percent:true)
                .id(file).frame(width:66).multilineTextAlignment(.trailing).textFieldStyle(.plain).font(.caption)
            }
            CoralSlider(value:amount,range:0...1).accessibilityLabel("Inicio del refinador")
          }.padding(.horizontal,9).padding(.bottom,5)
        } else {
          Text("Elige otro refinador o desactívalo. Este modelo no está disponible o es incompatible.")
            .font(.caption).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)
        }
        Button("Desactivar refinador") { session.chooseRefiner(nil) }
          .buttonStyle(.plain).font(.caption).padding(.horizontal,9).padding(.bottom,4)
      }
    }
  }
}

struct RefinerList:View {
  @ObservedObject var session:Session
  @Binding var shown:Bool
  @ViewState private var query = ""
  @FocusState private var focused:Bool

  private var compatible:[CatalogModel] {
    guard let base = session.models.first(where:{ !$0.isAdapter && $0.file == session.flow.model }) else { return [] }
    return session.models.filter { model in
      model.canRefine(base) && (query.isEmpty || [model.name,model.file,model.family]
        .contains(where:{ $0.localizedStandardContains(query) }))
    }
  }

  var body:some View {
    let items = compatible
    VStack(alignment:.leading,spacing:8) {
      TextField("Buscar refinador",text:$query).textFieldStyle(.roundedBorder).focused($focused)
      ScrollView {
        LazyVStack(alignment:.leading,spacing:5) {
          Button {
            shown = false
            session.chooseRefiner(nil)
          } label: {
            HStack {
              Text("Desactivado")
              Spacer()
              if session.flow.extras?.refinerModel == nil { Image(systemName:"checkmark") }
            }.well().contentShape(Rectangle())
          }
          ForEach([true,false],id:\.self) { ready in
            let group = items.filter { session.components.missing($0.components).isEmpty == ready }
            if !group.isEmpty {
              Text(ready ? "En este Mac" : "Revisar en Modelos")
                .font(.caption.bold()).foregroundStyle(.secondary).padding(.vertical,4)
              ForEach(group,id:\.file) { item in
                Button {
                  shown = false
                  if ready { session.chooseRefiner(item) }
                  else { session.reviewRefiner(item.file) }
                } label: {
                  HStack {
                    VStack(alignment:.leading,spacing:2) {
                      Text(item.name).lineLimit(2)
                      Text(item.family).font(.caption).foregroundStyle(.secondary)
                    }.multilineTextAlignment(.leading)
                    Spacer()
                    if !ready { Image(systemName:"arrow.up.right.square") }
                    else if session.flow.extras?.refinerModel == item.file { Image(systemName:"checkmark") }
                  }.padding(.vertical,5).well().contentShape(Rectangle())
                }.help(item.file)
              }
            }
          }
          if items.isEmpty { Text("Sin refinadores compatibles").foregroundStyle(.secondary).padding(.vertical) }
        }.buttonStyle(.plain)
      }
    }.padding(12).frame(width:300,height:358).preferredColorScheme(.light)
      .onAppear { focused = true }
  }
}

struct AdapterStagePicker:View {
  @ObservedObject var session:Session
  let file:String
  var body:some View {
    let flow = session.flow
    let issue = session.adapterIssue(file,request:flow)
    if session.refinement(flow) != nil {
      let spec = session.models.first { $0.kind == "lora" && $0.file == file }
      let stages = spec.flatMap { session.stages($0,request:flow) }
      VStack(alignment:.leading,spacing:4) {
        Text("Aplicar LoRA en").font(.caption).foregroundStyle(.secondary)
        let active = flow.adapterModes?[file] ?? "all"
        HStack(spacing:0) {
          ForEach(["all","base","refiner"],id:\.self) { stage in
            let enabled = stages?.accepts(stage) != false
            let title = stage == "all" ? "Auto" : stage == "base" ? "Base" : "Refinador"
            Button {
              guard enabled, !session.running, active != stage, session.preserveChanges() else { return }
              session.flow.setAdapterStage(stage,for:file)
              session.record(action:"LoRA · " + title)
            } label: {
              Text(title).font(.system(size:11,weight:active == stage ? .semibold : .regular))
                .foregroundStyle(enabled ? Color(red:0.21,green:0.24,blue:0.30) : Color.secondary)
                .frame(maxWidth:.infinity,minHeight:22)
                .background(active == stage ? Color.white : .clear,in:Capsule())
                .contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(!enabled)
              .accessibilityAddTraits(active == stage ? .isSelected : [])
              .help(!enabled ? "Arquitectura incompatible" : stage == "all" ? "Usar en todas las etapas compatibles" : title)
          }
        }.padding(2).background(.black.opacity(0.045),in:Capsule())
        if active == "all" {
          Text(stages?.automaticLabel ?? "Compatibilidad sin confirmar").font(.caption)
            .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }
      }.padding(.horizontal,7).padding(.bottom,5)
    }
    if let issue {
      Text(issue).font(.caption).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)
        .padding(.horizontal,8)
    }
  }
}
