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
    ScrollViewReader { proxy in
      ScrollView(.horizontal,showsIndicators:false) {
        HStack(spacing:8) {
          ForEach(ratios,id:\.self) { ratio in
            let target = ratio.scaled(to:current.side)
            Button {
              choose(target,ratio:ratio)
              withAnimation { proxy.scrollTo(ratio,anchor:.center) }
            } label: {
              VStack(spacing:5) {
                RoundedRectangle(cornerRadius:2).stroke(lineWidth:0.65)
                  .frame(width:38*min(1,ratio.aspect),height:38*min(1,1/ratio.aspect))
                  .frame(width:38,height:38)
                Text(ratio.ratio).font(.system(size:12))
              }.frame(width:62,height:70)
                .background(active == ratio ? Color.white : .clear,in:RoundedRectangle(cornerRadius:6))
                .contentShape(Rectangle())
            }.buttonStyle(.plain).id(ratio).help(target.label)
              .accessibilityAddTraits(active == ratio ? .isSelected : [])
          }
        }.padding(.horizontal,training ? 0 : 105)
      }.frame(height:70).padding(.horizontal,-6)
        .onAppear { if !training { proxy.scrollTo(active,anchor:.center) } }
        .onChange(of:active) { value in withAnimation { proxy.scrollTo(value,anchor:.center) } }
    }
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

  private func dimension(_ name: String, _ value: Binding<Int>) -> some View {
    VStack(spacing:3) {
      HStack {
        Text(name).fontWeight(.medium)
        Spacer()
        Button(String(value.wrappedValue),action:edit).buttonStyle(.plain).monospacedDigit()
          .help("Editar " + name.lowercased())
      }.font(.system(size:10))
      CoralSlider(value:Binding(get:{ Double(value.wrappedValue) },set:{ value.wrappedValue = ImageSize.snap($0) }),
        range:128...(training && value.wrappedValue <= 2048 ? 2048 : 4096))
        .accessibilityLabel(name).accessibilityValue(String(value.wrappedValue))
        .accessibilityAdjustableAction { direction in
          value.wrappedValue = ImageSize.snap(Double(value.wrappedValue) + (direction == .increment ? 64 : -64))
        }
    }.padding(.horizontal,9).padding(.top,6)
  }

  var body: some View {
    Card("Tamaño de Imagen","El tamaño de la imagen generada. Para obtener mejores resultados, utilice 1:1/Normal.") {
      VStack(spacing:6) {
        sizes
        proportions
        tiers
        dimension("Ancho",training ? $session.training.width : $session.flow.width)
        dimension("Alto",training ? $session.training.height : $session.flow.height)
      }.padding(.bottom,6)
    }.sheet(isPresented:$custom) {
      FreeSizeEditor(size:current) { choose($0) }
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
  var body: some View {
    Slider(value:$value,in:range).controlSize(.small).opacity(0.02)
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
              let width = max(1,area.size.width-14)
              let position = min(1,max(0,(event.location.x-7)/width))
              value = range.lowerBound + position*(range.upperBound-range.lowerBound)
            })
        }.accessibilityHidden(true)
      }
  }
}
