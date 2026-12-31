import Foundation

// Media, prompts and model paths live in the immutable project revision.
struct QueuedGeneration: Codable, Identifiable, Equatable {
  let id: UUID
  let source: UUID
  let seeds: [Int]
  private(set) var results: [UUID] = []
  private(set) var pendingResult: UUID?
  var inFlight:Bool { pendingResult != nil }
  var remaining: Int { seeds.count - results.count }
  var parent: UUID { results.last ?? source }

  init?(_ entry:Revision) {
    guard entry.flow.ready, !entry.flow.modelDisabled, !entry.flow.plannedSeeds.isEmpty else { return nil }
    id = UUID()
    source = entry.id
    seeds = entry.flow.plannedSeeds
  }

  func next(from entry:Revision) -> Workflow? {
    guard entry.id == source, entry.flow.plannedSeeds == seeds, remaining > 0 else { return nil }
    var next = entry.flow
    next.seed = seeds[results.count]
    next.repetitions = nil
    return next
  }

  mutating func begin() { pendingResult = UUID() }
  mutating func finish(_ result:UUID?) {
    guard inFlight else { return }
    if let result { results.append(result) }
    pendingResult = nil
  }
}

struct GenerationQueue: Codable, Equatable {
  private var format = 1
  var jobs = [QueuedGeneration]()
  var remaining: Int { jobs.reduce(0) { $0 + $1.remaining } }
  static var local:URL { RevisionStore.local.folder.appendingPathComponent("Queue.json") }

  mutating func move(_ id:UUID,by offset:Int) {
    guard let i = jobs.firstIndex(where:{ $0.id == id }), jobs.indices.contains(i+offset) else { return }
    jobs.swapAt(i,i+offset)
  }

  // A crash can occur after the result was committed but before Queue.json was replaced.
  mutating func recover(from versions:[Revision]) {
    for i in jobs.indices {
      guard let expected = jobs[i].pendingResult,
        let source = versions.first(where:{ $0.id == jobs[i].source }),
        let result = versions.first(where:{ $0.id == expected }),
        result.isGeneration, result.parent == jobs[i].parent,
        result.flow == jobs[i].next(from:source) else { continue }
      jobs[i].finish(result.id)
    }
    jobs.removeAll { $0.remaining == 0 }
  }

  private func validate() throws {
    guard format == 1, Set(jobs.map(\.id)).count == jobs.count,
      jobs.allSatisfy({ (1...32).contains($0.seeds.count) && $0.remaining > 0 &&
        $0.seeds.allSatisfy(Workflow.seedRange.contains) && Set($0.results).count == $0.results.count })
    else { throw CocoaError(.fileReadCorruptFile) }
  }

  func save(to url:URL) throws {
    try validate()
    try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
    try JSONEncoder().encode(self).write(to:url,options:.atomic)
  }
  static func read(from url:URL) throws -> Self {
    do {
      let queue = try JSONDecoder().decode(Self.self,from:Data(contentsOf:url))
      try queue.validate()
      return queue
    } catch CocoaError.fileReadNoSuchFile { return Self() }
  }
}
