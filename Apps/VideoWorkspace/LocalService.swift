import AppKit
import SwiftUI

struct WorkspaceService {
  let worker: Process
  let input: FileHandle
  let directory: URL
  let port: Int
  let key: String
  var ready = false
  var stopping = false
}

extension Session {
  func startService() {
    guard service == nil, !running, !analyzing,
      let port = Int(servicePort), (1024...65535).contains(port) else { return }
    serviceError = ""
    guard let executable = Bundle.main.executableURL?.deletingLastPathComponent()
      .appendingPathComponent("gRPCServerCLI"),
      FileManager.default.isExecutableFile(atPath:executable.path) else {
      serviceError = "Falta gRPCServerCLI junto al ejecutable de Video Workspace."
      return
    }
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath:flow.models.path,isDirectory:&isDirectory),
      isDirectory.boolValue else {
      serviceError = "Elige una carpeta disponible en Modelos."
      return
    }
    let child = Process(), input = Pipe(), output = Pipe()
    let key = UUID().uuidString
    child.executableURL = executable
    child.arguments = [flow.models.path,"--workspace-local","--port",String(port)]
    child.standardInput = input
    child.standardOutput = output
    child.standardError = FileHandle.nullDevice
    child.terminationHandler = { [weak self] worker in
      Task { @MainActor in
        guard let self, let current = self.service, current.worker === worker else { return }
        if !current.stopping {
          self.serviceError = current.ready ? "Se interrumpió el servidor." :
            "No se pudo iniciar gRPC. Comprueba el puerto y la carpeta de modelos."
        }
        try? current.input.close()
        self.service = nil
      }
    }
    do {
      // Write only to the private pipe. Neither arguments nor preferences contain the key.
      try input.fileHandleForWriting.write(contentsOf:Data((key + "\n").utf8))
      try child.run()
      service = WorkspaceService(worker:child,input:input.fileHandleForWriting,
        directory:flow.models,port:port,key:key)
    } catch {
      serviceError = error.localizedDescription
      return
    }
    Task.detached(priority:.utility) { [weak self] in
      let reader = output.fileHandleForReading
      defer { try? reader.close() }
      do {
        for try await line in reader.bytes.lines {
          if line == "WORKSPACE_READY \(port)" {
            await self?.serviceReady(child)
          }
        }
      } catch { await self?.serviceLost(child) }
    }
    Task { [weak self] in
      try? await Task.sleep(nanoseconds:45_000_000_000)
      guard let self, let current = self.service, current.worker === child,
        !current.ready, !current.stopping else { return }
      self.serviceError = "El servidor no respondió a tiempo."
      self.stopService()
    }
  }

  private func serviceReady(_ worker:Process) {
    guard service?.worker === worker, service?.stopping == false else { return }
    service?.ready = true
  }

  private func serviceLost(_ worker:Process) {
    guard service?.worker === worker, service?.stopping == false else { return }
    serviceError = "Se perdió la comunicación con el servidor."
    stopService()
  }

  func stopService() {
    guard let current = service, !current.stopping else { return }
    service?.stopping = true
    try? current.input.close()
    Task {
      try? await Task.sleep(nanoseconds:5_000_000_000)
      if current.worker.isRunning { current.worker.terminate() }
    }
  }
}

struct ServiceCard: View {
  @ObservedObject var session: Session
  private var validPort: Bool { (1024...65535).contains(Int(session.servicePort) ?? 0) }

  var body: some View {
    Card("Servidor de API","Acepta solicitudes gRPC con TLS desde este Mac. El cliente necesita la clave de sesión. Mientras esté activo, el motor se reserva para las solicitudes locales.") {
      Toggle(isOn:Binding(get:{ session.service != nil },set:{ enabled in
        if enabled { session.startService() } else { session.stopService() }
      })) {
        Text("Habilitar").frame(maxWidth:.infinity,alignment:.leading)
      }.toggleStyle(.switch).well().accessibilityLabel("Habilitar servidor local")
        .disabled(session.service?.stopping == true || (session.service == nil && (!validPort || session.analyzing)))
      HStack {
        Text("Protocolo")
        Spacer()
        Text("gRPC").fontWeight(.medium)
      }.padding(.horizontal,9)
      HStack {
        Text("Puerto")
        Spacer()
        TextField("Puerto",text:$session.servicePort).multilineTextAlignment(.trailing)
          .textFieldStyle(.plain).monospacedDigit().frame(width:72).disabled(session.service != nil)
      }.well()
      if !validPort { Text("Usa un puerto del 1024 al 65535.").font(.caption).foregroundStyle(.orange) }
      if let server = session.service {
        if server.stopping || !server.ready {
          HStack {
            ProgressView().controlSize(.small)
            Text(server.stopping ? "Deteniendo…" : "Comprobando conexión…")
          }.well()
        } else {
          Label("127.0.0.1:\(String(server.port))",systemImage:"network")
            .font(.body.monospacedDigit()).textSelection(.enabled).well()
          Button {
            let board = NSPasteboard.general
            board.clearContents()
            board.setString(server.key,forType:.string)
          } label: {
            Label("Copiar clave de sesión",systemImage:"doc.on.doc").frame(maxWidth:.infinity)
          }.buttonStyle(.plain).well().help("La clave cambia cada vez que inicias el servidor.")
        }
      }
      if !session.serviceError.isEmpty {
        Text(session.serviceError).font(.caption).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)
      }
    }
  }
}
