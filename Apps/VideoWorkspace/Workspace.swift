import SwiftUI
import AppKit
import Metal
import Charts
import UniformTypeIdentifiers
import AVKit

struct CanvasCommands:FocusedValueKey {
  typealias Value = CanvasCommands
  let navigate: ((WorkspaceDestination) -> Void)?
  let voice: () -> Void
  let busy: Bool
  let scale:(Double)->Void
  let fit:(Int)->Void
  let copy:()->Void
  let paste:()->Void
  let generate:(()->Void)?
}

extension FocusedValues {
  var canvasCommands:CanvasCommands? {
    get { self[CanvasCommands.self] }
    set { self[CanvasCommands.self] = newValue }
  }
}

private struct CanvasMenu:Commands {
  @FocusedValue(\.canvasCommands) var canvas
  var body:some Commands {
    CommandMenu("Voz") {
      Button("Sintetizar con Qwen3-TTS…") { canvas?.voice() }
        .keyboardShortcut("v",modifiers:[.command,.option,.shift])
        .disabled(canvas?.busy != false)
    }
    CommandMenu("Imagen") {
      Button("Generar") { canvas?.generate?() }.disabled(canvas?.generate == nil)
    }
    CommandGroup(after:.toolbar) {
      Menu("Paneles") {
        ForEach(Array(WorkspaceDestination.allCases.enumerated()),id: \.offset) { index, destination in
          Button(destination.rawValue) { canvas?.navigate?(destination) }
            .keyboardShortcut(KeyEquivalent(Character(String(index + 1))),modifiers:[.command,.option])
            .disabled(canvas?.navigate == nil || (destination.requiresIdle && canvas?.busy == true))
        }
      }
      Divider()
      Group {
        Button("Ampliar") { canvas?.scale(1.25) }.keyboardShortcut("+")
        Button("Reducir") { canvas?.scale(0.8) }.keyboardShortcut("-")
        Button("Ajustar al área") { canvas?.fit(0) }.keyboardShortcut("0")
        Button("Ajustar al ancho") { canvas?.fit(1) }
        Button("Rellenar") { canvas?.fit(2) }
        Divider()
        Button("Copiar ubicación del lienzo") { canvas?.copy() }
        Button("Pegar ubicación del lienzo") { canvas?.paste() }
      }.disabled(canvas == nil)
    }
  }
}

struct VideoWorkspace: App {
  @StateObject private var session = Session()
  var body: some Scene {
    Window("Lienzo", id: "canvas") {
      Workspace(session: session)
        .preferredColorScheme(.light)
        .frame(minWidth: 760, minHeight: 580)
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.willTerminateNotification)) { _ in
          session.preserveChanges()
        }
        .onDisappear { session.preserveChanges(); session.stopAnalysis(); session.stopService(); if session.trainingWorker != nil { session.stop() } }
        .onAppear {
          NSApp.setActivationPolicy(.regular)
          NSApp.activate(ignoringOtherApps: true)
        }
    }.windowStyle(.hiddenTitleBar).defaultSize(width: 1024, height: 768)
      .commands { CanvasMenu() }
  }
}

struct Workspace: View {
  @ObservedObject var session: Session
  @ViewState var showingVoice = false
  @ViewState var savingAs = false
  @ViewState var renameItem: Workflow?
  @ViewState var pendingRemoval: Workflow?
  @ViewState var proposedName = ""
  @ViewState var localHelp = true
  @ViewState var quickPicker = false
  @ViewState var recommendAfterPick = false
  @ViewState var section = 1
  @ViewState var scriptDraft: ScriptDraft?
  @ViewState var tab = 0
  @ViewState var right = 0
  @ViewState var panels = PanelLayout()
  @ViewState var negative = false
  @ViewState var editorHeight: CGFloat = 106
  @ViewState var maximumEditorHeight: CGFloat = 280
  @GestureState var resizing: CGFloat = 0
  @ViewState var styles = false
  @ViewState var promptEmbeddings = false
  @ViewState var batchConfirmation = false
  @ViewState var brushOptions = false
  @ViewState var selectingColor = false
  @ViewState var tolerance = 24.0
  @ViewState var colorSelection: ColorSelection?
  @ViewState var selectionPNG: Data?
  @ViewState var brushRegion: BrushRegion?
  @ViewState var strokeClips: [URL:CGImage] = [:]
  @ViewState var showRegion = true
  @ViewState var colorPreview: CGImage?
  @ViewState var colorJob: Task<Void,Never>?
  @ViewState var colorPoint: CGPoint?
  @ViewState var selectionOperation = ColorSelection.Operation.replace
  @ViewState var lastSelectionOperation = ColorSelection.Operation.replace
  @ViewState var contiguous = true
  @ViewState var selectionInverted = false
  @ViewState var selectionBase:Data?
  @ViewState var selectionSource:Data?
  @ViewState var selectedFlow: Workflow?
  @ViewState var selectionMessage = ""
  @ViewState var tools = true
  @ViewState var draft: Workflow.Stroke?
  @ViewState var brush = BrushMode.move
  @ViewState var ink = Color.indigo
  @ViewState var diameter: CGFloat = 26
  @ViewState var compact = false
  @ViewState var viewport = CGSize.zero
  @ViewState var maskPreview: CGImage?
  @ViewState var poseDraft:PoseDraft?
  @ViewState var paletteDraft:PaletteDraft?
  @ViewState var sketchPreview: CGImage?
  @ViewState var photoDestination = ImageDestination.base
  @ViewState var pickingPhoto = false
  @ViewState var fit = 0
  @ViewState var canvasPan = CGSize.zero
  @ViewState var movingLayer:UUID?
  @GestureState var layerDrag = CGSize.zero
  @GestureState var drag = CGSize.zero
  @GestureState var pinch = CanvasPinch()
  @ViewState var historyFilter = RevisionFilter.edits
  @ViewState var historyGallery = false
  @ViewState var configurationOpen = false
  @ViewState var recommend = false
  let coral = Color(red: 0.99, green: 0.37, blue: 0.30)
  let paper = Color(red: 0.955, green: 0.96, blue: 0.97)
  func choose(_ title: String, _ types: [UTType], directory: Bool = false) -> URL? {
    let panel = NSOpenPanel()
    panel.title = title
    panel.canChooseDirectories = directory
    panel.canChooseFiles = !directory
    if !directory { panel.allowedContentTypes = types }
    return panel.runModal() == .OK ? panel.url : nil
  }
  func input(_ title: String, _ icon: String, _ types: [UTType], _ file: Binding<URL?>) -> some View {
    HStack {
      Button { if let url = choose(title, types) { file.wrappedValue = url } } label: {
        Label(file.wrappedValue?.lastPathComponent ?? title, systemImage: icon)
          .lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
      }.help(title)
      if file.wrappedValue != nil {
        Button { file.wrappedValue = nil } label: { Image(systemName: "xmark.circle") }
          .buttonStyle(.plain).help("Quitar referencia")
      }
    }
  }
  func modelsFolder() {
    if let folder = choose("Carpeta de modelos", [], directory: true) {
      UserDefaults.standard.set(folder.path, forKey: "WorkspaceModels")
      session.reload(folder)
    }
  }

  var monitor: some View { PerformancePanel(session:session) }

  var flow: Workflow { session.flow }

  func icon(_ symbol: String, _ help: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: symbol).font(.system(size: 15)).frame(width: 26, height: 27).contentShape(Rectangle())
    }.buttonStyle(.plain).help(help).accessibilityLabel(help)
  }

  func navigate(_ destination: WorkspaceDestination, toggle: Bool = false) {
    guard !session.transferring, !session.browsing, !session.peftOpen,
      !destination.requiresIdle || !session.running else { return }
    configurationOpen = false
    if let index = destination.inspector {
      if toggle && section == index { panels.toggle(.inspector) }
      else { section = index; panels.open(.inspector) }
    } else if let index = destination.tool {
      right = index
      panels.open(.tools)
    } else if destination == .peft {
      session.adapterTab = 2
      session.peftOpen = true
    } else if destination == .models {
      session.search = ""
      session.browsing = true
    }
  }

  private var libraryMenu: some View {
    let selected = section == 2 && panels.showsInspector
    return Menu {
      ForEach(WorkspaceDestination.library,id: \.self) { item in
        Button { navigate(item) } label: {
          Label(item.rawValue,systemImage:item == .flows ? "point.3.connected.trianglepath.dotted" :
            item == .models ? "cube" : "square.stack.3d.up")
        }.disabled(item.requiresIdle && session.running)
      }
    } label: {
      Image(systemName:"archivebox").font(.system(size:15)).frame(width:26,height:27).contentShape(Rectangle())
    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
      .frame(width:30,height:31)
      .foregroundColor(selected ? coral : Color(red:0.33,green:0.36,blue:0.41))
      .background(.black.opacity(0.02),in:RoundedRectangle(cornerRadius:6))
      .overlay(RoundedRectangle(cornerRadius:6).stroke(selected ? coral : .black.opacity(0.22),lineWidth:0.7).allowsHitTesting(false))
      .help("Flujos, modelos y capas").accessibilityLabel("Flujos, modelos y capas")
  }

  var rail: some View {
    VStack(spacing: 0) {
      Spacer().frame(height: 32)
      ForEach(WorkspaceDestination.primary,id: \.self) { item in
        let selected = item.inspector == section && panels.showsInspector
        Button { navigate(item,toggle:true) } label: {
          VStack(spacing: 4) {
            if item == .projects {
              Path { path in
                path.addRect(CGRect(x:1,y:2,width:14,height:10))
                path.move(to:CGPoint(x:0,y:2)); path.addLine(to:CGPoint(x:16,y:2))
                path.move(to:CGPoint(x:8,y:12)); path.addLine(to:CGPoint(x:8,y:14))
                path.addEllipse(in:CGRect(x:7,y:14,width:2,height:2))
                for x in [5,8,11] {
                  path.move(to:CGPoint(x:x,y:10)); path.addLine(to:CGPoint(x:x,y:9-x/3))
                }
              }.stroke(style:StrokeStyle(lineWidth:1,lineCap:.round)).frame(width:16,height:17)
            } else if item == .settings { SettingsGlyph(tab:0) }
            else if item == .scripts {
              ZStack(alignment:.bottomLeading) {
                Image(systemName:"doc").font(.system(size:15))
                Text("JS").font(.system(size:8,weight:.bold)).background(Color(white:0.93)).offset(x:-1)
              }.frame(height:17)
            } else {
              Image(systemName:"shoe").font(.system(size:14)).rotationEffect(.degrees(24)).frame(height:17)
            }
            Text(item.rawValue).font(.system(size:10)).lineLimit(1).minimumScaleFactor(0.85)
              .frame(width:70)
          }.frame(width:78,height:52).contentShape(Rectangle())
            .overlay(alignment: .trailing) {
              if selected { Rectangle().fill(coral).frame(width: 3) }
            }
        }.foregroundColor(selected ? coral : Color(red:0.33,green:0.36,blue:0.41)).padding(.bottom,7)
          .accessibilityLabel(item.rawValue).accessibilityAddTraits(selected ? .isSelected : [])
          .disabled(item.requiresIdle && session.running)
      }
      Spacer()
      VStack(spacing:9) {
        libraryMenu
        railControl("cpu","Rendimiento") { navigate(.performance) }
        railControl("sidebar.right","Mostrar u ocultar herramientas") { panels.toggle(.tools) }
      }
    }.buttonStyle(.plain).padding(.bottom,16).background(Color(white:0.93))
  }

  func railControl(_ symbol:String,_ name:String,_ action:@escaping () -> Void) -> some View {
    icon(symbol,name,action).frame(width:30,height:31)
      .foregroundStyle(Color(red:0.33,green:0.36,blue:0.41))
      .background(.black.opacity(0.02),in:RoundedRectangle(cornerRadius:6))
      .overlay(RoundedRectangle(cornerRadius:6).stroke(.black.opacity(0.22),lineWidth:0.7).allowsHitTesting(false))
  }

  var body: some View {
    GeometryReader { area in
      HStack(spacing: 0) {
        rail
        if panels.showsInspector {
          inspector.frame(width: 292).background(paper).clipShape(RoundedRectangle(cornerRadius: 12))
            .shadow(color: .black.opacity(0.08), radius: 7)
        }
        ZStack {
          HStack(spacing: 0) {
            canvas
            if panels.showsTools { sidePanel.frame(width: 236).padding([.vertical,.trailing],15) }
          }
        }.backgroundPreferenceValue(GenerationBounds.self) { anchor in
          GeometryReader { area in
            if let anchor { BoardGrid(frame:area[anchor],pixelWidth:flow.width) }
          }
        }.clipped()
      }.overlay(alignment:.topLeading) {
        if configurationOpen {
          Color.clear.contentShape(Rectangle()).onTapGesture { configurationOpen = false }
            .overlay(alignment:.topLeading) {
              ConfigurationMenu(session:session,open:$configurationOpen) {
                section = 1
                if tab == 1 { tab = 0 }
                Task { @MainActor in
                  await Task.yield()
                  recommend = true
                }
              }.frame(width:300,height:min(616,area.size.height-24))
                .background(.regularMaterial,in:RoundedRectangle(cornerRadius:20))
                .clipShape(RoundedRectangle(cornerRadius:20))
                .shadow(color:.black.opacity(0.22),radius:14,y:5).offset(x:342,y:12)
            }
        }
      }.adapterOverlay(session:session)
      .onChange(of:area.size.height) { height in maximumEditorHeight = max(96,min(280,height-420)) }
      .onAppear {
        maximumEditorHeight = max(96,min(280,area.size.height-420))
        if !flow.texts.empty { tools = false; negative = !flow.negative.isEmpty }
        panels.width = area.size.width
      }.onChange(of: area.size.width) { panels.width = $0 }
      .onChange(of: panels.showsInspector) { visible in
        if !visible { configurationOpen = false }
      }
    }.tint(Color(red: 0.29, green: 0.32, blue: 0.37)).foregroundStyle(Color(red: 0.21, green: 0.24, blue: 0.3))
      .background(paper).ignoresSafeArea(.container, edges: .top)
      .disabled(session.transferring)
      .overlay {
        if session.transferring {
          ProgressView("Transfiriendo proyecto…").padding(24).background(.regularMaterial,in:RoundedRectangle(cornerRadius:14))
        }
      }
      .alert(savingAs ? "Guardar como" : "Renombrar proyecto",isPresented:Binding(get:{ renameItem != nil },set:{ if !$0 { renameItem = nil } }),presenting:renameItem) { item in
        TextField("Nombre",text:$proposedName)
        Button("Cancelar",role:.cancel) {}
        Button("Guardar") {
          let name = proposedName.trimmingCharacters(in:.whitespacesAndNewlines)
          if savingAs { duplicateProject(item,name:name,asFlow:true) }
          else { session.rename(item,to:name) }
        }
          .disabled(proposedName.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
      }
      .alert("Eliminar proyecto",isPresented:Binding(get:{ pendingRemoval != nil },set:{ if !$0 { pendingRemoval = nil } }),presenting:pendingRemoval) { item in
        Button("Cancelar",role:.cancel) {}
        Button("Mover a la papelera",role:.destructive) { session.removeProject(item) }
      } message: { item in Text("Podrás restaurar «" + item.name + "» y sus versiones en Proyectos. Los medios originales se conservarán.") }
      .sheet(isPresented:$showingVoice) { VoiceStudio(session:session) }
      .sheet(isPresented:$session.peftOpen,onDismiss:{
        if session.showModelsAfterTraining {
          session.showModelsAfterTraining = false
          session.browsing = true
        }
      }) { AdapterWorkspace(session:session,tab:$session.adapterTab) }
      .sheet(isPresented:$historyGallery) {
        RevisionGallery(session:session,filter:$historyFilter) { revisionActions($0) }
      }
      .sheet(isPresented: $session.browsing) { ModelLibrary(session:session, selectFolder:modelsFolder) }
  }
}

struct Card<Content: View>: View {
  let title: String
  let symbol: String?
  let note: String
  let content: Content
  let accessory: AnyView?
  let spacing: CGFloat
  @ViewState private var expanded = true
  init(_ title: String, _ note: String, symbol: String? = nil, accessory: AnyView? = nil, spacing: CGFloat = 11, @ViewBuilder content: () -> Content) {
    self.title = title
    self.symbol = symbol
    self.spacing = spacing
    self.accessory = accessory
    self.note = note
    self.content = content()
  }
  var body: some View {
    VStack(alignment: .leading, spacing: spacing) {
      HStack(spacing:4) {
        if symbol == "balance" { BalanceGlyph() }
        else if let symbol { Image(systemName:symbol).font(.system(size:12)) }
        Text(title).font(.system(size: 12.5, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.90)
        Spacer(minLength:0)
        Button { expanded.toggle() } label: { Image(systemName: expanded ? "info.circle.fill" : "info.circle") }
          .buttonStyle(.plain).font(.system(size:10)).foregroundStyle(Color(red:0.33,green:0.36,blue:0.41)).help(note).accessibilityLabel("Ayuda de " + title)
        accessory.padding(.leading,5)
      }.padding(.top, accessory == nil ? 7 : 0).padding(.leading,9).padding(.trailing,accessory == nil ? 10 : 0)
      if expanded {
        Text(note).font(.system(size: 10)).tracking(0.12).foregroundColor(Color(red: 0.49, green: 0.55, blue: 0.62))
          .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 9)
      }
      content
    }.padding(6).background(Color(red: 0.955, green: 0.96, blue: 0.97), in: RoundedRectangle(cornerRadius: 12))
      .overlay(RoundedRectangle(cornerRadius: 12).stroke(.black.opacity(0.09),lineWidth: 0.7))
      .compositingGroup().shadow(color: .black.opacity(0.047), radius: 4, y: 1)
  }
}

extension View {
  func well() -> some View {
    padding(.horizontal, 9).frame(maxWidth: .infinity, minHeight: 31, alignment: .leading)
      .background(.white, in: RoundedRectangle(cornerRadius: 6))
  }
}

// Explicit property wrapper for SDKs whose @State macro requires Xcode.
typealias ViewState<Value> = SwiftUI.State<Value>

struct InspectorSwitch: ToggleStyle {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.isEnabled) private var enabled

  func makeBody(configuration:Configuration) -> some View {
    Button { configuration.isOn.toggle() } label: {
      HStack(spacing:6) {
        configuration.label.font(.system(size:12.5,weight:.medium))
        Spacer(minLength:0)
        Capsule().fill(configuration.isOn ? Color(red:0.99,green:0.37,blue:0.30) : Color(white:0.75))
          .frame(width:49,height:21)
          .overlay(alignment:configuration.isOn ? .trailing : .leading) {
            Capsule().fill(.white).frame(width:28,height:17).padding(.horizontal,2)
              .shadow(color:.black.opacity(0.1),radius:1,y:1)
          }
          .opacity(enabled ? 1 : 0.5)
          .animation(reduceMotion ? nil : .easeOut(duration:0.15),value:configuration.isOn)
      }.frame(minHeight:31).contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityRepresentation {
      Toggle(isOn:configuration.$isOn) { configuration.label }.toggleStyle(.switch)
    }
  }
}
