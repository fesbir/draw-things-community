import AVFoundation
import Foundation

struct ReferenceMedia: Equatable, Sendable {
  let motion: URL?
  let voice: URL?
  let mix: Bool
  let drives: Bool

  init(_ flow: Workflow) {
    drives = flow.mode == .voice || flow.mode == .joint
    mix = flow.mode != .still && flow.soundtrack && flow.audio != nil
    motion = flow.mode == .motion || flow.mode == .joint ? flow.video : nil
    voice = drives || mix ? flow.audio : nil
  }

  struct Report: Sendable {
    var video: Double?
    var audio: Double?
    var geometry: String?
    var issue: String?

    func notes(for flow: Workflow) -> [String] {
      var notes = [String]()
      let fps = flow.checkpoint.fps ?? 0
      let duration = fps.isFinite && fps > 0 ? Double(flow.frames) / fps : 0
      func seconds(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(2))) + " s"
      }
      if let video {
        notes.append("Movimiento · " + (geometry ?? "") + seconds(video))
        if duration > video + 0.01 {
          notes.append("Se mantendrá el último cuadro hasta el final.")
        } else if duration > 0 && video > duration + 0.01 {
          notes.append("Se usará el inicio del video.")
        }
      }
      if let audio {
        notes.append("Audio · " + seconds(audio))
        if flow.soundtrack && duration > 0 {
          if audio + 0.01 < duration { notes.append("El MP4 terminará en silencio.") }
          if audio > duration + 0.01 { notes.append("La pista se recortará al montar el MP4.") }
        }
      }
      return notes
    }
  }

  func inspect() async -> Report {
    var report = Report()
    var label = "video de movimiento"
    do {
      if let motion {
        let asset = try localAsset(motion)
        report.video = try await duration(asset, .video)
        let generator = AVAssetImageGenerator(asset:asset)
        generator.appliesPreferredTrackTransform = true
        let (frame, _) = try await generator.image(at:.zero)
        report.geometry = "\(frame.width) × \(frame.height) · "
      }
      label = "audio"
      if let voice {
        let asset = try localAsset(voice)
        if drives {
          let reader = try AVAudioFile(forReading:voice)
          let format = reader.processingFormat
          guard reader.length > 0, format.sampleRate > 0,
            let buffer = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:1024)
          else { throw CocoaError(.fileReadCorruptFile) }
          try reader.read(into:buffer,frameCount:1024)
          guard buffer.frameLength > 0 else { throw CocoaError(.fileReadCorruptFile) }
          report.audio = Double(reader.length) / format.sampleRate
        }
        if mix { report.audio = try await duration(asset, .audio) }
      }
    } catch {
      report.issue = "No se pudo leer el \(label). Comprueba el archivo y su formato."
    }
    return report
  }

  private func localAsset(_ url: URL) throws -> AVURLAsset {
    guard url.isFileURL, FileManager.default.isReadableFile(atPath:url.path) else {
      throw CocoaError(.fileReadNoSuchFile)
    }
    return AVURLAsset(url:url)
  }

  private func duration(_ asset: AVURLAsset, _ type: AVMediaType) async throws -> Double {
    guard let track = try await asset.loadTracks(withMediaType:type).first else {
      throw CocoaError(.fileReadCorruptFile)
    }
    let seconds = try await track.load(.timeRange).duration.seconds
    guard seconds.isFinite, seconds > 0 else { throw CocoaError(.fileReadCorruptFile) }
    return seconds
  }
}
