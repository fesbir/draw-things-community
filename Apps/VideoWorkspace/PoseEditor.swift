import SwiftUI

struct PoseDraft:Identifiable {
  let id = UUID()
  let pose:PoseGuide
}

struct PosePreview:View {
  let pose:PoseGuide
  var selected:Int?
  var body:some View {
    Canvas { context, size in
      context.withCGContext { pose.draw($0,size:size,selected:selected) }
    }
  }
}

struct PoseEditor:View {
  @Environment(\.dismiss) private var dismiss
  @ViewState var pose:PoseGuide
  let size:ImageSize
  let apply:(PoseGuide)->Bool
  @ViewState private var selected = 0
  @ViewState private var whole = false
  @ViewState private var history = [PoseGuide]()
  @ViewState private var future = [PoseGuide]()
  @ViewState private var drag:(original:PoseGuide,joint:Int?)?

  init(pose:PoseGuide,size:ImageSize,apply:@escaping (PoseGuide)->Bool) {
    _pose = ViewState(initialValue:pose)
    self.size = size
    self.apply = apply
  }

  private func save(_ previous:PoseGuide) {
    if previous == pose { return }
    history.append(previous)
    if history.count > 100 { history.removeFirst() }
    future = []
  }
  private func move(in area:CGSize) -> some Gesture {
    DragGesture(minimumDistance:0).onChanged { event in
      guard area.width > 0, area.height > 0 else { return }
      if drag == nil {
        var distance = CGFloat.infinity
        var nearest = 0
        var person = selected
        for (id,body) in pose.people.enumerated() {
          for (index,p) in body.enumerated() {
            let d = hypot(event.startLocation.x-p.x*area.width,event.startLocation.y-p.y*area.height)
            if d < distance { distance = d; person = id; nearest = index }
          }
        }
        guard distance < 16 || whole else { return }
        if distance < 16 { selected = person }
        drag = (pose,whole ? nil : nearest)
      }
      guard let drag else { return }
      var value = drag.original
      value.move(selected,joint:drag.joint,by:CGSize(width:event.translation.width/area.width,
        height:event.translation.height/area.height))
      pose = value
    }.onEnded { _ in
      if let drag { save(drag.original) }
      drag = nil
    }
  }
  var body:some View {
    VStack(spacing:12) {
      HStack {
        Label("Pose",systemImage:"figure.stand").font(.headline)
        Spacer()
        Picker("Figura",selection:$selected) {
          ForEach(pose.people.indices,id:\.self) { i in Text(String(i+1)).tag(i) }
        }.frame(width:104)
        Button {
          let old = pose
          selected = pose.people.count
          let centers = [0.5,0.75,0.25,0.625,0.375,0.875,0.125,0.5]
          var figure = PoseGuide.figure(size)
          let scale = selected < 3 ? 1.0 : 0.60
          for i in figure.indices {
            figure[i].x = centers[selected] + (figure[i].x-0.5)*scale
            figure[i].y = (selected == 7 ? 0.34 : 0.5) + (figure[i].y-0.5)*scale
          }
          pose.people.append(figure)
          save(old)
        } label: { Image(systemName:"plus") }.disabled(pose.people.count >= 8).help("Añadir figura")
        Button {
          let old = pose
          pose.people.remove(at:selected)
          selected = max(0,selected-1)
          save(old)
        } label: { Image(systemName:"trash") }.disabled(pose.people.count == 1).help("Eliminar figura")
      }
      HStack {
        Picker("Mover",selection:$whole) {
          Text("Articulación").tag(false)
          Text("Figura").tag(true)
        }.pickerStyle(.segmented).labelsHidden().frame(width:202)
        Spacer()
        Button {
          guard let old = history.popLast() else { return }
          future.append(pose)
          pose = old
          selected = min(selected,pose.people.count-1)
        } label: { Image(systemName:"arrow.uturn.backward") }.disabled(history.isEmpty).help("Deshacer")
        Button {
          guard let next = future.popLast() else { return }
          history.append(pose)
          pose = next
          selected = min(selected,pose.people.count-1)
        } label: { Image(systemName:"arrow.uturn.forward") }.disabled(future.isEmpty).help("Rehacer")
      }
      GeometryReader { geo in
        PosePreview(pose:pose,selected:selected).contentShape(Rectangle()).gesture(move(in:geo.size))
      }.aspectRatio(size.aspect,contentMode:.fit).frame(maxWidth:.infinity,minHeight:350,maxHeight:350)
        .background(Color.secondary.opacity(0.08),in:RoundedRectangle(cornerRadius:8))
      HStack {
        Text(whole ? "Arrastra la figura seleccionada." : "Arrastra los puntos para ajustar la pose.")
          .font(.caption).foregroundStyle(.secondary)
        Spacer()
        Button("Cancelar") { dismiss() }.keyboardShortcut(.cancelAction)
        Button {
          var value = pose
          value.enabled = true
          if apply(value) { dismiss() }
        } label: {
          Text("Aplicar").foregroundStyle(.white).padding(.horizontal,10).padding(.vertical,4)
            .background(Color(red:0.76,green:0.21,blue:0.15),in:RoundedRectangle(cornerRadius:6))
        }.buttonStyle(.plain).keyboardShortcut(.defaultAction)
      }
    }.padding(18).frame(width:500)
  }
}

extension Workspace {
  func editPose() {
    poseDraft = PoseDraft(pose:flow.pose ?? PoseGuide(people:[PoseGuide.figure(flow.imageSize)]))
  }

  func poseRow(_ pose:PoseGuide) -> some View {
    let toggle = pose.enabled ? "Desactivar pose" : "Activar pose"
    let active = session.usesGuide("pose",request:flow) && session.referenceReport(flow).issue == nil
    return VStack(alignment:.leading,spacing:5) {
      HStack(spacing:4) {
        Button { editPose() } label: {
          HStack(spacing:5) {
            PosePreview(pose:pose).aspectRatio(flow.imageSize.aspect,contentMode:.fit)
              .frame(width:32,height:32)
            VStack(alignment:.leading,spacing:2) {
              Text("Pose").font(.system(size:12))
              Text(pose.people.count == 1 ? "1 figura" : "\(pose.people.count) figuras")
                .font(.caption).foregroundStyle(.secondary)
            }
            Image(systemName:"pencil").font(.caption)
          }.opacity(pose.enabled ? 1 : 0.5).contentShape(Rectangle())
        }.buttonStyle(.plain).help("Editar pose")
        Spacer(minLength:0)
        icon(pose.enabled ? "eye" : "eye.slash",toggle) {
          guard session.preserveChanges() else { return }
          session.flow.pose?.enabled.toggle()
          session.record(action:toggle)
        }
        icon("trash","Quitar pose") {
          guard session.preserveChanges() else { return }
          session.flow.pose = nil
          session.record(action:"Quitar pose")
        }
      }
      Text(!pose.enabled ? "Entrada desactivada" : active ? "Pose activa. Se excluye del PNG." :
        "Selecciona una red de pose en Control.").font(.caption).foregroundStyle(.secondary)
        .fixedSize(horizontal:false,vertical:true)
      if pose.enabled && !active {
        Button("Ver redes de pose…") {
          session.search = "pose"
          session.libraryFilter = 5
          session.inputFilter = .all
          session.browsing = true
        }.controlSize(.small)
      }
    }.padding(.vertical,4).well()
  }
}
