import SwiftUI
import AppKit
import DrawThingsCLILib

struct AdapterCard: View {
  @ObservedObject var session: Session
  let control: Bool
  private var title: String { control ? "Control" : "LoRA" }
  private var entries: [String:Double] { session.flow.adapterWeights(control:control) }

  var body: some View {
    Card(title,control ?
      "Una red de control guía la generación a partir de una imagen. Elige una red compatible con el modelo y ajusta su peso para regular la influencia de la referencia." :
      "LoRA (adaptación de bajo rango) permite ajustar un modelo a un estilo o tema sin volver a entrenarlo por completo. Combina varios adaptadores y regula el peso de cada uno para controlar su influencia.",
      accessory:AnyView(AdapterButton(session:session,control:control,file:nil,add:true)),spacing:control || !entries.isEmpty ? 11 : 5) {
      if entries.isEmpty {
        AdapterButton(session:session,control:control,file:nil,add:false)
      }
      if control && !entries.isEmpty {
        VStack(alignment:.leading,spacing:5) {
          Text("Imagen de control").font(.caption.bold())
          Text("Referencia compartida por las redes que admiten una entrada personalizada.")
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
          HStack {
            Button {
              let panel = NSOpenPanel()
              panel.allowedContentTypes = [.image]
              guard panel.runModal() == .OK,let url = panel.url,NSImage(contentsOf:url) != nil else { return }
              guard session.preserveChanges() else { return }
              session.flow.setControlImage(url)
              session.record(action:"Imagen de control")
            } label: {
              Label(session.flow.controlImage?.lastPathComponent ?? "Elegir imagen…",systemImage:"photo")
                .lineLimit(1).truncationMode(.middle)
            }.buttonStyle(.plain)
            Spacer()
            if session.flow.controlImage != nil {
              Button {
                guard session.preserveChanges() else { return }
                session.flow.setControlImage(nil)
                session.record(action:"Quitar imagen de control")
              } label: { Image(systemName:"xmark.circle") }
                .buttonStyle(.plain).accessibilityLabel("Quitar imagen de control")
            }
          }.well()
          if session.flow.controlImage != nil && session.flow.activeControlImage == nil {
            Button("Activar imagen de control") {
              guard session.preserveChanges() else { return }
              session.flow.controlImageDisabled = nil
              session.record(action:"Activar imagen de control")
            }
          }
        }.padding(.horizontal,5)
      }
      ForEach(entries.keys.sorted(),id:\.self) { file in
        VStack(spacing:5) {
          AdapterButton(session:session,control:control,file:file,add:false)
          let weight = Binding<Double>(get:{ entries[file] ?? 1 },set:{ value in
            session.flow.updateAdapter(control:control,replacing:file,with:file,weight:value)
          })
          HStack {
            Text("Peso").font(.caption)
            let step = file == Workflow.turboFile ? 0.0125 : 0.05
            CoralSlider(value:Binding(get:{ weight.wrappedValue },set:{ weight.wrappedValue = ($0/step).rounded()*step }),
              range:(control ? 0 : -2)...2)
              .accessibilityLabel("Peso de " + file)
              .accessibilityValue(weight.wrappedValue.formatted())
              .accessibilityAdjustableAction { direction in
                weight.wrappedValue += direction == .increment ? step : -step
              }
            ParameterField(title:"Peso",value:weight,range:(control ? 0 : -2)...2).id(session.flow.id)
              .multilineTextAlignment(.trailing).frame(width:61)
            Button {
              session.flow.updateAdapter(control:control,replacing:file,with:nil)
            } label: { Image(systemName:"minus.circle") }
              .buttonStyle(.plain).help("Quitar " + file)
          }.padding(.horizontal,8).padding(.bottom,5)
          if control {
            ControlEditor(session:session,file:file)
          } else {
            AdapterStagePicker(session:session,file:file)
          }
        }
      }
    }
  }
}

private struct AdapterButton: View {
  @ObservedObject var session: Session
  let control: Bool
  let file: String?
  let add: Bool
  @ViewState private var open = false
  var title: String {
    guard let file else { return "Desactivado" }
    if file == Workflow.turboFile { return "Turbo · 8 pasos" }
    return session.models.first { $0.file == file }?.name ?? file
  }

  var body: some View {
    Button { open = true } label: {
      if add {
        Image(systemName:"plus").font(.system(size:16,weight:.light)).frame(width:31,height:31)
          .background(.white,in:RoundedRectangle(cornerRadius:6))
          .accessibilityLabel(control ? "Añadir Control" : "Añadir LoRA")
      } else {
        HStack {
          Text(title).lineLimit(1).truncationMode(.middle)
          Spacer()
          Image(systemName:"chevron.down").font(.caption)
        }.well()
      }
    }.buttonStyle(.plain)
      .anchorPreference(key:AdapterAnchor.self,value:.bounds) { bounds in
        open ? AdapterPresentation(bounds:bounds,control:control,current:file,add:add,open:$open) : nil
      }
  }
}

private struct AdapterPicker: View {
  @ObservedObject var session: Session
  let control: Bool
  let current: String?
  let add: Bool
  @Binding var open: Bool
  @ViewState private var query = ""
  @ViewState private var compatible = false
  @FocusState private var focused: Bool
  private var kind: String { control ? "control" : "lora" }

  private struct Choice: Identifiable {
    let id: String
    let name: String
    let family: String
    let local: Bool
    let official: Bool
    let matches: Bool?
    let ready: Bool
  }

  private var choices: [Choice] {
    let base = session.models.first { $0.file == session.flow.model }?.version
    let active = session.flow.adapterWeights(control:control)
    var seen = Set<String>()
    var result: [Choice] = []
    func append(_ file: String, _ spec: CatalogModel?) {
      guard seen.insert(file).inserted, file == current || active[file] == nil else { return }
      let local = session.components.bytes[file] != nil
      let turbo = file == Workflow.turboFile
      let matches: Bool? = turbo ? session.flow.checkpoint.kind == "ref2va" :
        spec.flatMap { control ? ($0.version == base) : session.stages($0,request:session.flow)?.compatible }
      guard !compatible || matches == true else { return }
      let name = spec?.name ?? file.replacingOccurrences(of:"_lora_f16.ckpt",with:"")
      let family = (spec?.family ?? (turbo ? "MiniMax H3" : "Sin metadatos"))
        .replacingOccurrences(of:"Stable Diffusion XL",with:"SDXL")
        .replacingOccurrences(of:"Stable Diffusion v1",with:"SD v1.x")
      guard query.isEmpty || [file,name,family,spec?.family ?? "",turbo ? "Turbo" : ""].joined(separator:" ")
        .localizedCaseInsensitiveContains(query) else { return }
      result.append(Choice(id:file,name:name,family:family,local:local,official:spec?.builtin == true,
        matches:matches,ready:local && session.components.missing(spec?.components ?? [file]).isEmpty))
    }
    for model in session.models where model.kind == kind { append(model.file,model) }
    for file in session.availableFiles where file.localizedCaseInsensitiveContains(kind) {
      append(file,nil)
    }
    if !control && session.components.bytes[Workflow.turboFile] != nil { append(Workflow.turboFile,nil) }
    return result
  }

  private func manage(_ file: String = "") {
    open = false
    if !control && file.isEmpty {
      session.adapterTab = 0
      session.peftOpen = true
      return
    }
    session.search = file
    session.libraryFilter = control ? 5 : 4
    session.browsing = true
  }

  private func select(_ file: String?) {
    open = false
    session.flow.updateAdapter(control:control,replacing:current,with:file)
    if !control, let file, file != current, session.flow.extras?.refinerModel != nil,
      let spec = session.models.first(where:{ $0.file == file && $0.kind == "lora" }),
      let stages = session.stages(spec,request:session.flow) {
      session.flow.setAdapterStage(stages.preferred,for:file)
    }
  }

  private func row(_ title: String, symbol: String, selected: Bool = false, action: @escaping () -> Void) -> some View {
    Button(action:action) {
      HStack(spacing:9) {
        Image(systemName:symbol).font(.system(size:11)).frame(width:19,height:19)
          .background(.gray.opacity(0.25),in:RoundedRectangle(cornerRadius:5))
          .overlay(RoundedRectangle(cornerRadius:6).stroke(.gray,lineWidth:selected ? 1.5 : 0).padding(-2))
        Text(title)
        Spacer()
      }.frame(height:28).contentShape(Rectangle())
    }.buttonStyle(.plain)
  }

  @ViewBuilder private func group(_ title: String,_ symbol: String,_ entries: [Choice]) -> some View {
    if !entries.isEmpty {
      HStack(spacing:4) {
        Image(systemName:symbol).font(.system(size:10))
        Text(title)
      }.foregroundStyle(.primary).padding(.top,10).padding(.bottom,5)
      ForEach(entries) { item in
        Button {
          if item.ready { select(item.id) } else { manage(item.id) }
        } label: {
          HStack(spacing:0) {
            RoundedRectangle(cornerRadius:5)
              .fill(Color(hue:Double(item.id.utf8.reduce(0) { ($0 * 31 + Int($1)) % 360 }) / 360,
                          saturation:0.7,brightness:0.92))
              .frame(width:19,height:19)
              .overlay(RoundedRectangle(cornerRadius:6).stroke(.gray,lineWidth:current == item.id ? 1.5 : 0).padding(-2))
              .padding(.trailing,9)
            Text(item.name + " (" + item.family + ")").lineLimit(1).truncationMode(.middle)
            if !item.ready {
              Image(systemName:"icloud.and.arrow.down").foregroundStyle(.secondary).font(.caption).padding(.leading,4)
            }
            Spacer(minLength:0)
          }.frame(height:28).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(item.ready && item.matches == false)
          .help(item.id + (item.matches == false ? " · Arquitectura diferente" : item.matches == nil ? " · Compatibilidad sin confirmar" : ""))
      }
    }
  }

  var body: some View {
    VStack(spacing:10) {
      HStack(spacing:8) {
        HStack {
          Image(systemName:"magnifyingglass")
          TextField("Buscar",text:$query).textFieldStyle(.plain).focused($focused)
          Button { query = ""; focused = true } label: { Image(systemName:"xmark.circle.fill") }
            .buttonStyle(.plain).accessibilityLabel("Borrar texto")
        }.padding(.horizontal,10).frame(height:28).background(.black.opacity(0.05),in:Capsule())
        HStack(spacing:0) {
          ForEach([true,false],id:\.self) { value in
            Button { compatible = value } label: {
              Text(value ? "Comp." : "Todos").font(.system(size:12))
                .frame(width:49,height:23)
                .background(compatible == value ? Color.white : .clear,in:Capsule())
                .contentShape(Capsule())
            }.buttonStyle(.plain).accessibilityAddTraits(compatible == value ? .isSelected : [])
              .help(value ? "Filtrar por arquitectura del modelo" : "Ver todas las arquitecturas")
          }
        }.padding(1).background(.black.opacity(0.06),in:Capsule())
      }
      ScrollView {
        let list = choices
        LazyVStack(alignment:.leading,spacing:0) {
          row("Administrar",symbol:"wrench") { manage() }
          if !add { row("Desactivado",symbol:"rectangle.dashed",selected:current == nil) { select(nil) } }
          group("Local","laptopcomputer",list.filter(\.local))
          group(control ? "Controles oficiales" : "LoRAs oficiales","globe",list.filter { !$0.local && $0.official })
          group(control ? "Controles comunitarios" : "LoRAs comunitarios","person.2.fill",list.filter { !$0.local && !$0.official })
          if list.isEmpty { Text("Sin resultados").foregroundStyle(.secondary).padding(.top,12) }
        }.padding(.horizontal,7).font(.system(size:12.5,weight:.medium))
      }.id(query + String(compatible))
    }.padding(.horizontal,12).padding(.top,17).frame(width:290)
      .background(Color(red:0.955,green:0.96,blue:0.97))
      .task {
        await Task.yield()
        if !Task.isCancelled { focused = true }
      }
      .onExitCommand { open = false }
  }
}

private struct AdapterPresentation {
  let bounds: Anchor<CGRect>
  let control: Bool
  let current: String?
  let add: Bool
  let open: Binding<Bool>
}

private struct AdapterAnchor: PreferenceKey {
  static var defaultValue: AdapterPresentation? { nil }
  static func reduce(value: inout AdapterPresentation?, nextValue: () -> AdapterPresentation?) {
    if let next = nextValue() { value = next }
  }
}

extension View {
  func adapterOverlay(session: Session) -> some View {
    overlayPreferenceValue(AdapterAnchor.self) { selection in
      if let selection {
        GeometryReader { proxy in
          let rect = proxy[selection.bounds]
          let height = min(616,max(1,proxy.size.height - 24))
          let center = max(height / 2 + 12,min(rect.midY,proxy.size.height - height / 2 - 12))
          let edge = min(rect.maxX + 12,proxy.size.width - 302)
          Color.clear.contentShape(Rectangle()).onTapGesture { selection.open.wrappedValue = false }
          ZStack {
            RoundedRectangle(cornerRadius:2).fill(Color(red:0.955,green:0.96,blue:0.97))
              .frame(width:15,height:15).rotationEffect(.degrees(45))
              .position(x:0,y:min(height - 22,max(22,rect.midY - center + height / 2)))
            AdapterPicker(session:session,control:selection.control,current:selection.current,
                          add:selection.add,open:selection.open)
              .clipShape(RoundedRectangle(cornerRadius:20))
              .accessibilityAddTraits(.isModal)
          }.frame(width:290,height:height)
            .shadow(color:.black.opacity(0.14),radius:13,y:5)
            .position(x:edge + 145,y:center)
        }
      }
    }
  }
}

private struct ControlEditor: View {
  @ObservedObject var session: Session
  let file: String
  @ViewState private var expanded = true
  private var options: ControlSettings { session.flow.controlSettings?[file] ?? ControlSettings() }

  private func binding<T>(_ key: WritableKeyPath<ControlSettings,T>) -> Binding<T> {
    Binding(get:{ options[keyPath:key] },set:{ value in
      var item = options
      item[keyPath:key] = value
      if key == \ControlSettings.blocks { item.originalTargets = nil }
      if key == \ControlSettings.start { item.end = max(item.end,item.start) }
      if key == \ControlSettings.end { item.start = min(item.end,item.start) }
      if key == \ControlSettings.input {
        item.pooling = false
        item.downsampling = 1
      }
      var settings = session.flow.controlSettings ?? [:]
      settings[file] = item
      session.flow.controlSettings = settings
    })
  }

  private func boundary(_ title: String,_ key: WritableKeyPath<ControlSettings,Double>) -> some View {
    HStack {
      Text(title).frame(width:36,alignment:.leading)
      let value = binding(key)
      CoralSlider(value:Binding(get:{ value.wrappedValue },set:{ value.wrappedValue = ($0*100).rounded()/100 }),range:0...1)
        .accessibilityLabel(title).accessibilityValue(value.wrappedValue.formatted(.percent))
        .accessibilityAdjustableAction { direction in
          value.wrappedValue = max(0,min(1,value.wrappedValue + (direction == .increment ? 0.01 : -0.01)))
        }
      Text(options[keyPath:key].formatted(.percent.precision(.fractionLength(0...1))))
        .monospacedDigit().frame(width:46,alignment:.trailing)
    }.font(.caption)
  }

  var body: some View {
    let caps = DrawThingsCLI.controlCapabilities(file)
    let mode = caps.modifier ?? options.input
    let forced = mode == "shuffle" && (caps.type == "controlnet" || caps.type == "controlnetlora")
    DisclosureGroup("Ajustes de Control",isExpanded:$expanded) {
      VStack(alignment:.leading,spacing:7) {
        if caps.modifier == nil {
          Picker("Entrada",selection:binding(\.input)) {
            ForEach(DrawThingsCLI.controlInputs,id:\.self) { value in
              Text(value.isEmpty ? "Sin especificar" : value.capitalized).tag(value)
            }
          }
          if mode.isEmpty {
            Text("Selecciona el tipo de entrada para que el motor aplique la red.").foregroundStyle(.orange)
          }
        } else {
          Text("Entrada · " + mode.capitalized).foregroundStyle(.secondary)
        }
        Text("Intervalo de aplicación durante el muestreo").foregroundStyle(.secondary)
        boundary("Inicio",\.start)
        boundary("Fin",\.end)
        if forced { Text("Prioridad fija de la red de control") }
        else {
          Picker("Prioridad",selection:binding(\.priority)) {
            Text("Equilibrada").tag(ControlSettings.Priority.balanced)
            Text("Descripción").tag(ControlSettings.Priority.prompt)
            Text("Control").tag(ControlSettings.Priority.control)
          }
        }
        if mode == "pose" {
          Text(session.flow.hasPose ? "Pose activa en Capas" : "Crea una pose en Capas o añade una imagen de control.")
            .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }
        if mode == "color" {
          Text(session.flow.hasPalette ? "Paleta activa en Capas" : "Añade una paleta en Capas o usa los colores del lienzo.")
            .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }
        if mode == "scribble" {
          Text(session.flow.activeSketch != nil ? "Boceto activo en Capas" : "Dibuja o importa un boceto en Capas.")
            .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }
        if mode == "depth" {
          Text(session.flow.activeDepth?.lastPathComponent ?? "Añade un mapa en Capas o usa un estimador compatible con el lienzo.")
            .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }
        if mode == "shuffle" {
          Toggle("Promedio global",isOn:binding(\.pooling))
        }
        if session.flow.activeControlImage == nil && ["tile","blur","gray","lowquality","low quality"].contains(mode) {
          Stepper("Reducción · \(options.downsampling.formatted())×",value:binding(\.downsampling),in:1...8,step:0.5)
        }
        if caps.type?.hasPrefix("ipadapter") == true || !options.blocks.isEmpty {
          TextField("Bloques de destino",text:binding(\.blocks))
            .help("Nombres parciales de Diffusers separados por comas. Vacío incluye todos los bloques.")
        }
        if let issue = session.referenceReport(session.flow).issue {
          Text(issue).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)
        }
        if caps.type == nil {
          Text("Sin ficha de red. Registra la red en el catálogo para usarla.").foregroundStyle(.orange)
        }
        Button("Restablecer ajustes") { session.flow.controlSettings?[file] = nil }
          .disabled(options == ControlSettings())
      }.font(.caption).padding(.top,3)
    }.padding(9).background(.white,in:RoundedRectangle(cornerRadius:6))
  }
}
