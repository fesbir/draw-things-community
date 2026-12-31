import SwiftUI
import AppKit

struct PaletteDraft:Identifiable {
  let id = UUID()
  let grid:ColorGrid
}

extension ColorGrid {
  func color(_ index:Int) -> Color {
    let i = index*3
    return Color(.sRGB,red:Double(rgb[i])/255,green:Double(rgb[i+1])/255,blue:Double(rgb[i+2])/255)
  }
}

struct PalettePreview:View {
  let grid:ColorGrid
  var lines = false
  var body:some View {
    Canvas { context, size in
      guard grid.valid else { return }
      let w = size.width/CGFloat(grid.columns), h = size.height/CGFloat(grid.rows)
      for i in 0..<(grid.columns*grid.rows) {
        let rect = CGRect(x:CGFloat(i%grid.columns)*w,y:CGFloat(i/grid.columns)*h,width:w,height:h)
        context.fill(Path(rect),with:.color(grid.color(i)),style:FillStyle(antialiased:false))
        if lines { context.stroke(Path(rect),with:.color(.black.opacity(0.12)),lineWidth:0.5) }
      }
    }
  }
}

struct PaletteEditor:View {
  @Environment(\.dismiss) private var dismiss
  @ViewState private var grid:ColorGrid
  @ViewState private var ink = Color.indigo
  @ViewState private var picking = false
  @ViewState private var last:Int?
  @ViewState private var undo:[Data] = []
  @ViewState private var redo:[Data] = []
  @ViewState private var lines = true
  let apply:(ColorGrid)->Bool

  init(grid:ColorGrid,apply:@escaping (ColorGrid)->Bool) {
    _grid = ViewState(initialValue:grid)
    self.apply = apply
  }

  private var components:[UInt8] {
    let color = NSColor(ink).usingColorSpace(.sRGB) ?? .black
    return [color.redComponent,color.greenComponent,color.blueComponent].map {
      UInt8((max(0,min(1,$0))*255).rounded())
    }
  }
  private func remember() {
    undo.append(grid.rgb)
    if undo.count > 80 { undo.removeFirst() }
    redo = []
  }

  var body:some View {
    VStack(spacing:12) {
      HStack {
        Label("Paleta de color",systemImage:"paintpalette").font(.headline)
        Spacer()
        Text("\(grid.columns) × \(grid.rows) celdas").monospacedDigit().foregroundStyle(.secondary)
      }
      HStack(spacing:10) {
        ColorPicker("Color",selection:$ink,supportsOpacity:false)
        Toggle(isOn:$picking) { Image(systemName:"eyedropper") }
          .toggleStyle(.button).help("Tomar color de una celda").accessibilityLabel("Cuentagotas")
        Button("Rellenar") {
          remember()
          grid.rgb = Data(Array(repeating:components,count:grid.columns*grid.rows).joined())
        }
        Toggle("Cuadrícula",isOn:$lines)
        Spacer()
        Button {
          if let value = undo.popLast() { redo.append(grid.rgb); grid.rgb = value }
        } label: { Image(systemName:"arrow.uturn.backward") }
          .disabled(undo.isEmpty).accessibilityLabel("Deshacer").keyboardShortcut("z")
        Button {
          if let value = redo.popLast() { undo.append(grid.rgb); grid.rgb = value }
        } label: { Image(systemName:"arrow.uturn.forward") }
          .disabled(redo.isEmpty).accessibilityLabel("Rehacer").keyboardShortcut("z",modifiers:[.command,.shift])
      }
      GeometryReader { area in
        let side = min(area.size.width/CGFloat(grid.columns),area.size.height/CGFloat(grid.rows))
        let size = CGSize(width:side*CGFloat(grid.columns),height:side*CGFloat(grid.rows))
        PalettePreview(grid:grid,lines:lines)
          .frame(width:size.width,height:size.height)
          .overlay(Rectangle().stroke(.black.opacity(0.18)))
          .contentShape(Rectangle())
          .gesture(DragGesture(minimumDistance:0).onChanged { event in
            guard let i = grid.cell(at:event.location,in:size) else { last = nil; return }
            if picking { ink = grid.color(i); return }
            if last == nil { remember() }
            let color = components
            grid.stroke(from:last ?? i,to:i,color:color)
            last = i
          }.onEnded { _ in last = nil; picking = false })
          .frame(maxWidth:.infinity,maxHeight:.infinity)
      }.frame(height:318).padding(8).background(.black.opacity(0.04),in:RoundedRectangle(cornerRadius:10))
      HStack {
        Text(picking ? "Pulsa una celda para tomar su color." : "Arrastra para pintar. Cada celda cubre 64 × 64 px.")
          .font(.caption).foregroundStyle(.secondary)
        Spacer()
        Button("Cancelar") { dismiss() }.keyboardShortcut(.cancelAction)
        Button {
          var value = grid
          value.enabled = true
          if apply(value) { dismiss() }
        } label: {
          Text("Aplicar").foregroundStyle(.white).padding(.horizontal,10).padding(.vertical,4)
            .background(Color(red:0.76,green:0.21,blue:0.15),in:RoundedRectangle(cornerRadius:6))
        }.buttonStyle(.plain)
          .keyboardShortcut(.defaultAction)
      }
    }.padding(18).frame(width:520)
  }
}

extension Workspace {
  func editPalette(_ value:ColorGrid? = nil) {
    let grid = (value ?? flow.palette)?.resized(to:flow.imageSize) ?? ColorGrid(canvas:flow.imageSize)
    paletteDraft = PaletteDraft(grid:grid)
  }

  func importPalette(_ source:NSImage) {
    do {
      guard let image = source.cgImage(forProposedRect:nil,context:nil,hints:nil) else { throw CocoaError(.fileReadCorruptFile) }
      editPalette(try ColorGrid.sample([(image,CGRect(x:0,y:0,width:1,height:1))],canvas:flow.imageSize))
    } catch { session.status = "No se pudo leer la imagen de la paleta." }
  }

  func paletteFromCanvas() {
    do {
      let data = try composite(flow)
      guard let image = NSBitmapImageRep(data:data)?.cgImage else { throw CocoaError(.fileReadCorruptFile) }
      editPalette(try ColorGrid.sample([(image,CGRect(x:0,y:0,width:1,height:1))],canvas:flow.imageSize))
    } catch { session.status = "No se pudo leer el lienzo para crear la paleta." }
  }

  func paletteRow(_ palette:ColorGrid) -> some View {
    let toggle = palette.enabled ? "Desactivar paleta" : "Activar paleta"
    let grid = palette.resized(to:flow.imageSize)
    let adapters = session.models.filter { $0.controlType == "t2iadapter" && $0.modifier == "color" }
    let adapter = adapters.first { $0.version == session.baseVersion } ?? adapters.first
    let active = session.usesGuide("color",request:flow) && session.referenceReport(flow).issue == nil
    return VStack(alignment:.leading,spacing:5) {
      HStack(spacing:4) {
        Button { editPalette() } label: {
          HStack(spacing:5) {
            PalettePreview(grid:grid).aspectRatio(flow.imageSize.aspect,contentMode:.fit)
              .frame(width:32,height:32).overlay(Rectangle().stroke(.secondary.opacity(0.25)))
            VStack(alignment:.leading,spacing:2) {
              Text("Paleta").font(.system(size:12))
              Text("\(grid.columns) × \(grid.rows)").font(.caption).foregroundStyle(.secondary)
            }
            Image(systemName:"pencil").font(.caption)
          }.opacity(palette.enabled ? 1 : 0.5).contentShape(Rectangle())
        }.buttonStyle(.plain).help("Editar paleta").accessibilityLabel("Editar paleta")
        Spacer(minLength:0)
        icon(palette.enabled ? "eye" : "eye.slash",toggle) {
          guard session.preserveChanges() else { return }
          session.flow.palette?.enabled.toggle()
          session.record(action:toggle)
        }
        icon("trash","Quitar paleta") {
          guard session.preserveChanges() else { return }
          session.flow.palette = nil
          session.record(action:"Quitar paleta")
        }
      }
      Text(!palette.enabled ? "Entrada desactivada" : active
        ? "Guía de color activa. Se excluye del PNG." : "Selecciona un adaptador T2I de color para usar la paleta.")
        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
      if palette.enabled && !active, let adapter {
        Button("Ver adaptador…") {
          session.search = adapter.file
          session.libraryFilter = 5
          session.inputFilter = .all
          session.browsing = true
        }.controlSize(.small).help(adapter.name)
        if adapter.version != session.baseVersion {
          Text("Requiere " + adapter.family).font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal:false,vertical:true)
        }
      }
    }.padding(.vertical,4).well()
  }
}
