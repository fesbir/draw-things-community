import SwiftUI
import DrawThingsCLILib

struct ImageSizeCard: View {
  @ObservedObject var session: Session
  var training = false
  @ViewState private var custom = false
  @ViewState private var preferred: ImageSize?
  @ViewState private var lastSelection: ImageSize?
  private static let sizes = DrawThingsCLI.workspaceSizes.map { ImageSize($0.0,$0.1) }
  private var current: ImageSize {
    training ? ImageSize(session.training.width,session.training.height) : session.flow.imageSize
  }
  private var ratios:[ImageSize] {
    training ? [ImageSize(1,2)] + ImageSize.ratios : ImageSize.ratios
  }
  private var base: Int {
    if training { return 512 }
    let side = session.models.first { $0.file == session.flow.model }?.defaultSide ?? 512
    return (256...2048).contains(side) ? side : 512
  }
  private var active: ImageSize {
    if current == lastSelection, let preferred { return preferred }
    if training && current.ratio == "1:2" { return ImageSize(1,2) }
    return current.nearestRatio
  }
  private func choose(_ size: ImageSize, ratio: ImageSize? = nil) {
    guard size.valid else { return }
    preferred = ratio
    lastSelection = size
    if training {
      var plan = session.training
      plan.width = size.width
      plan.height = size.height
      plan.scales = plan.scales?.filter { $0 * $0 < size.width * size.height }
      session.training = plan
    } else { session.flow.imageSize = size }
  }
  private func edit() {
    custom = true
  }

  private var sizes: some View {
    Menu {
      Button("Forma libre…",action:edit)
      Divider()
      ForEach(Self.sizes,id:\.self) { value in
        Button { choose(value) } label: {
          let label = "\(value.label) (\(value.ratio))"
          if value == current { Label(label,systemImage:"checkmark") } else { Text(label) }
        }
      }
      Divider()
      Button("Intercambiar ancho y alto") { choose(current.flipped) }
    } label: { Text(current.label) }
      .menuStyle(.borderlessButton).menuIndicator(.hidden)
      .frame(maxWidth:.infinity,alignment:.leading)
      .overlay(alignment:.trailing) {
        Image(systemName:"chevron.down").font(.caption).allowsHitTesting(false)
      }.well()
      .accessibilityLabel(current.label)
  }

  private var proportions: some View {
    RatioStrip(items:ratios,active:active,side:current.side,choose:{ size,ratio in
      choose(size,ratio:ratio)
    }).frame(height:70).padding(.horizontal,-6)
  }

  private var tiers: some View {
    HStack(spacing:0) {
      ForEach(ImageSize.Tier.allCases,id:\.self) { tier in
        let selected = current.closestTier(base) == tier
        let target = active.scaled(to:tier.side(base))
        Button { choose(target,ratio:active) } label: {
          Text(tier.rawValue).font(.system(size:12,weight:.medium))
            .frame(maxWidth:.infinity,minHeight:21)
            .background(selected ? Color.white : .clear,in:Capsule())
            .contentShape(Rectangle())
        }.buttonStyle(.plain).help(target.label).accessibilityAddTraits(selected ? .isSelected : [])
      }
    }.padding(2).background(.black.opacity(0.04),in:Capsule())
  }

  private func dimension(_ name:String, width:Bool) -> some View {
    let pixels = width ? current.width : current.height
    let value = Binding<Double>(get:{ Double(width ? current.width : current.height) },
      set:{ choose(current.changing(width:width,to:$0)) })
    return VStack(spacing:3) {
      HStack {
        Text(name).fontWeight(.medium)
        Spacer()
        Button(String(pixels)) {
          if pixels < 4096 { value.wrappedValue += 64 }
          else { edit() }
        }.buttonStyle(.plain).monospacedDigit()
          .help(pixels >= 4096 ? "Editar tamaño" : "Aumentar 64 píxeles. Clic secundario para reducir o editar.")
          .accessibilityLabel(name + " en píxeles").accessibilityValue(String(pixels))
          .contextMenu {
            Button("Aumentar 64 píxeles") { value.wrappedValue += 64 }.disabled(pixels >= 4096)
            Button("Reducir 64 píxeles") { value.wrappedValue -= 64 }.disabled(pixels <= 128)
            Button("Forma libre…",action:edit)
          }
      }.font(.system(size:10))
      DimensionSlider(value:value,name:name,limits:current.dimensionRange)
    }.padding(.horizontal,9).padding(.top,6)
  }
  var body: some View {
    Card("Tamaño de Imagen","El tamaño de la imagen generada. Para obtener mejores resultados, utilice 1:1/Normal.") {
      VStack(spacing:6) {
        sizes
        proportions
        tiers
        dimension("Ancho",width:true)
        dimension("Alto",width:false)
      }.padding(.bottom,6)
    }.sheet(isPresented:$custom) {
      FreeSizeEditor(size:current) { choose($0) }
    }
  }
}

// Position the actual AppKit clip view after layout. A scroll request made before
// the nested inspector has a viewport can otherwise leave the selection off screen.
private struct RatioStrip: NSViewRepresentable {
  let items:[ImageSize]
  let active:ImageSize
  let side:Double
  let choose:(ImageSize,ImageSize)->Void
  @Environment(\.isEnabled) var enabled

  final class Strip:NSScrollView {
    var selection:Int?
    var lastWidth:CGFloat = 0
    var buttons:[NSButton] = []
    var action:((Int)->Void)?
    @objc func selectRatio(_ sender:NSButton) {
      action?(sender.tag)
      center(sender.tag)
    }
    func center(_ index:Int) {
      guard buttons.indices.contains(index), contentSize.width > 0 else { return }
      let point = NSPoint(x:buttons[index].frame.midX-contentSize.width/2,y:0)
      contentView.scroll(to:point)
      reflectScrolledClipView(contentView)
    }
    override func layout() {
      super.layout()
      let width = contentSize.width
      guard width > 0, width != lastWidth else { return }
      lastWidth = width
      let gap:CGFloat = 70
      documentView?.frame = NSRect(x:0,y:0,width:width+gap*CGFloat(max(0,buttons.count-1)),height:70)
      for button in buttons {
        button.frame = NSRect(x:(width-62)/2+CGFloat(button.tag)*gap,y:0,width:62,height:70)
      }
      if let selection { center(selection) }
    }
    override func scrollWheel(with event:NSEvent) {
      if abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX) {
        nextResponder?.scrollWheel(with:event)
      } else { super.scrollWheel(with:event) }
    }
  }

  func makeNSView(context:Context) -> Strip {
    let strip = Strip()
    strip.drawsBackground = false
    strip.horizontalScrollElasticity = .allowed
    strip.verticalScrollElasticity = .none
    let document = NSView()
    strip.documentView = document
    for (i,ratio) in items.enumerated() {
      let image = NSImage(size:NSSize(width:38,height:45),flipped:false) { _ in
        let w = 37*min(1,ratio.aspect), h = 37*min(1,1/ratio.aspect)
        let path = NSBezierPath(roundedRect:NSRect(x:(38-w)/2,y:(38-h)/2,width:w,height:h),xRadius:2,yRadius:2)
        path.lineWidth = 0.95
        NSColor.black.setStroke()
        path.stroke()
        return true
      }
      image.isTemplate = true
      let button = NSButton(title:ratio.ratio,image:image,target:strip,action:#selector(Strip.selectRatio(_:)))
      button.tag = i
      button.isBordered = false
      button.imagePosition = .imageAbove
      button.contentTintColor = NSColor(red:0.33,green:0.36,blue:0.41,alpha:1)
      button.font = .systemFont(ofSize:12)
      button.setAccessibilityLabel(ratio.ratio)
      button.wantsLayer = true
      button.layer?.cornerRadius = 6
      strip.buttons.append(button)
      document.addSubview(button)
    }
    strip.lastWidth = -1
    strip.needsLayout = true
    return strip
  }

  func updateNSView(_ strip:Strip,context:Context) {
    strip.action = { index in
      guard items.indices.contains(index) else { return }
      let ratio = items[index]
      choose(ratio.scaled(to:side),ratio)
    }
    let selected = items.firstIndex(of:active)
    for button in strip.buttons {
      let current = button.tag == selected
      button.layer?.backgroundColor = (current ? NSColor.white : .clear).cgColor
      button.isEnabled = enabled
      button.toolTip = items[button.tag].scaled(to:side).label
      button.setAccessibilitySelected(current)
      button.setAccessibilityValue(current ? 1 : 0)
    }
    if selected != strip.selection {
      strip.selection = selected
      if let selected { strip.center(selected) }
    }
  }
}

private struct DimensionSlider: View {
  @Binding var value:Double
  let name:String
  let limits:ClosedRange<Double>
  @ViewState private var draggingRange:ClosedRange<Double>?

  var body:some View {
    let range = draggingRange ?? limits
    return CoralSlider(value:$value,range:range,editing:{ active in
      draggingRange = active ? range : nil
    }).accessibilityLabel(name).accessibilityValue(String(Int(value)))
      .accessibilityAdjustableAction { direction in
        value += direction == .increment ? 64 : -64
      }
  }
}

private struct FreeSizeEditor: View {
  @Environment(\.dismiss) private var dismiss
  @ViewState private var draftWidth: String
  @ViewState private var draftHeight: String
  let choose: (ImageSize) -> Void
  init(size: ImageSize, choose: @escaping (ImageSize) -> Void) {
    _draftWidth = ViewState(initialValue:String(size.width))
    _draftHeight = ViewState(initialValue:String(size.height))
    self.choose = choose
  }
  private var draft: ImageSize { ImageSize(Int(draftWidth) ?? 0,Int(draftHeight) ?? 0) }

  var body: some View {
    VStack(alignment:.leading,spacing:14) {
      Text("Forma libre").font(.headline)
      HStack {
        VStack(alignment:.leading) { Text("Ancho"); TextField("Ancho",text:$draftWidth) }
        Button { (draftWidth,draftHeight) = (draftHeight,draftWidth) } label: {
          Image(systemName:"arrow.left.arrow.right")
        }.help("Intercambiar ancho y alto").padding(.top,19)
        VStack(alignment:.leading) { Text("Alto"); TextField("Alto",text:$draftHeight) }
      }
      Text("De 128 a 4096 píxeles, en múltiplos de 64.").font(.caption)
        .foregroundColor(draft.valid ? .secondary : .red)
      HStack {
        if draft.valid { Text(draft.ratio).monospacedDigit() }
        Spacer()
        Button("Cancelar") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("Aplicar") { choose(draft); dismiss() }
          .keyboardShortcut(.defaultAction).disabled(!draft.valid)
      }
    }.padding(20).frame(width:320)
  }
}

// Keep native keyboard and accessibility handling while matching the inspector's track.
struct CoralSlider: View {
  @Binding var value: Double
  var range: ClosedRange<Double>
  var editing:(Bool)->Void = { _ in }
  var body: some View {
    Slider(value:$value,in:range,onEditingChanged:editing).controlSize(.small).opacity(0.02)
      .overlay {
        GeometryReader { area in
          let fraction = min(1,max(0,(value-range.lowerBound)/(range.upperBound-range.lowerBound)))
          let offset = max(0,area.size.width-14)*fraction
          ZStack(alignment:.leading) {
            Capsule().fill(Color.black.opacity(0.09)).frame(height:4.5)
            Capsule().fill(Color(red:0.99,green:0.37,blue:0.30)).frame(width:offset+7,height:4.5)
            Circle().fill(.white).frame(width:14,height:14)
              .overlay(Circle().stroke(.black.opacity(0.09),lineWidth:0.5))
              .shadow(color:.black.opacity(0.12),radius:1,y:1).offset(x:offset)
          }.frame(height:area.size.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:0,coordinateSpace:.local).onChanged { event in
              editing(true)
              let width = max(1,area.size.width-14)
              let position = min(1,max(0,(event.location.x-7)/width))
              value = range.lowerBound + position*(range.upperBound-range.lowerBound)
            }.onEnded { _ in editing(false) })
        }.accessibilityHidden(true)
      }
  }
}
