// PR Confetti: a background process (no Dock icon, no windows of its own) that
// throws confetti over every screen when one of your pull requests is approved.
import AppKit

let pollInterval: TimeInterval = 120
let confettiSeconds: TimeInterval = 5  // long enough for every piece to leave the screen

struct Approval: Equatable {
    let id: String
    let submittedAt: Date
    let reviewer: String
    let pr: String
}

/// Approvals submitted after the app was first run that have not been celebrated yet.
func newApprovals(_ all: [Approval], seen: Set<String>, since: Date) -> [Approval] {
    all.filter { $0.submittedAt > since && !seen.contains($0.id) }
}

func log(_ message: String) {
    print("\(ISO8601DateFormatter().string(from: Date())) \(message)")
    fflush(stdout)
}

// MARK: - GitHub (through the `gh` CLI, so there is no token to manage)

// Includes merged PRs, so an approve-and-merge between two polls still counts.
let query = """
{ search(query: "is:pr author:@me sort:updated-desc", type: ISSUE, first: 50) {
    nodes { ... on PullRequest {
      number repository { nameWithOwner }
      reviews(states: APPROVED, last: 20) { nodes { id submittedAt author { login } } }
} } } }
"""

struct Response: Decodable {
    struct Body: Decodable { let search: Search }
    struct Search: Decodable { let nodes: [PR] }
    struct PR: Decodable { let number: Int; let repository: Repo; let reviews: Reviews }
    struct Repo: Decodable { let nameWithOwner: String }
    struct Reviews: Decodable { let nodes: [Review] }
    struct Review: Decodable { let id: String; let submittedAt: Date; let author: Author? }
    struct Author: Decodable { let login: String }
    let data: Body
}

func fetchApprovals() throws -> [Approval] {
    let process = Process()
    let output = Pipe()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = ["gh", "api", "graphql", "-f", "query=\(query)"]
    var environment = ProcessInfo.processInfo.environment
    environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + (environment["PATH"] ?? "/usr/bin:/bin")
    process.environment = environment
    process.standardOutput = output
    try process.run()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
        throw NSError(domain: "gh", code: Int(process.terminationStatus),
                      userInfo: [NSLocalizedDescriptionKey: "gh exited with \(process.terminationStatus)"])
    }
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return try decoder.decode(Response.self, from: data).data.search.nodes.flatMap { pr in
        pr.reviews.nodes.map {
            Approval(id: $0.id, submittedAt: $0.submittedAt, reviewer: $0.author?.login ?? "someone",
                     pr: "\(pr.repository.nameWithOwner)#\(pr.number)")
        }
    }
}

// MARK: - Confetti

var confettiWindows: [NSWindow] = []

func confettiPiece() -> CGImage {
    let context = CGContext(data: nil, width: 14, height: 22, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 14, height: 22))
    return context.makeImage()!
}

func showConfetti() {
    guard confettiWindows.isEmpty else { return }  // already celebrating
    let colors: [NSColor] = [.systemRed, .systemOrange, .systemYellow, .systemGreen,
                             .systemBlue, .systemPurple, .systemPink, .systemTeal]
    let image = confettiPiece()

    for screen in NSScreen.screens {
        let size = screen.frame.size
        let window = NSWindow(contentRect: screen.frame, styleMask: .borderless,
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.level = .screenSaver
        window.ignoresMouseEvents = true  // clicks go through to whatever is underneath
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        let emitter = CAEmitterLayer()
        emitter.emitterPosition = CGPoint(x: size.width / 2, y: size.height * 2 / 3)
        emitter.emitterShape = .point
        emitter.beginTime = CACurrentMediaTime()
        emitter.emitterCells = colors.map { color in
            let cell = CAEmitterCell()
            cell.contents = image
            cell.color = color.cgColor
            cell.birthRate = 300
            cell.lifetime = 10  // outlives the window, so nothing disappears mid-screen
            cell.velocity = size.height * 0.55
            cell.velocityRange = size.height * 0.35
            cell.yAcceleration = -size.height * 0.9  // gravity (y points up)
            cell.emissionRange = 2 * .pi  // every direction
            cell.spin = 2
            cell.spinRange = 6
            cell.scale = 0.9
            cell.scaleRange = 0.4
            return cell
        }

        let view = NSView(frame: NSRect(origin: .zero, size: size))
        view.wantsLayer = true
        view.layer?.addSublayer(emitter)
        window.contentView = view
        window.orderFrontRegardless()
        confettiWindows.append(window)

        // One short burst.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { emitter.birthRate = 0 }
    }

    DispatchQueue.main.asyncAfter(deadline: .now() + confettiSeconds) {
        confettiWindows.forEach { $0.close() }
        confettiWindows = []
    }
}

// MARK: - Modes

if CommandLine.arguments.contains("--self-test") {
    let start = Date(timeIntervalSince1970: 1000)
    func approval(_ id: String, _ at: TimeInterval) -> Approval {
        Approval(id: id, submittedAt: Date(timeIntervalSince1970: at), reviewer: "r", pr: "o/r#1")
    }
    let all = [approval("old", 500), approval("seen", 1500), approval("new", 2000)]
    precondition(newApprovals(all, seen: ["seen"], since: start).map(\.id) == ["new"])
    precondition(newApprovals(all, seen: ["seen", "new"], since: start).isEmpty)
    print("self-test passed")
    exit(0)
}

if CommandLine.arguments.contains("--check") {
    do {
        let approvals = try fetchApprovals()
        print("fetched \(approvals.count) approvals on your recent PRs")
        if let latest = approvals.max(by: { $0.submittedAt < $1.submittedAt }) {
            print("latest: \(latest.pr) by \(latest.reviewer) at \(latest.submittedAt)")
        }
        exit(0)
    } catch {
        print("check failed: \(error)")
        exit(1)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

let defaults = UserDefaults(suiteName: "pr-confetti")!
if defaults.object(forKey: "since") == nil { defaults.set(Date(), forKey: "since") }
let since = defaults.object(forKey: "since") as! Date

func poll() {
    DispatchQueue.global().async {
        do {
            let approvals = try fetchApprovals()
            DispatchQueue.main.async {
                var seen = Set(defaults.stringArray(forKey: "seen") ?? [])
                let fresh = newApprovals(approvals, seen: seen, since: since)
                guard !fresh.isEmpty else { return }
                for approval in fresh {
                    log("\(approval.reviewer) approved \(approval.pr)")
                    seen.insert(approval.id)
                }
                defaults.set(Array(seen), forKey: "seen")
                showConfetti()
            }
        } catch {
            log("poll failed, will retry: \(error.localizedDescription)")
        }
    }
}

// `pkill -USR1 pr-confetti` throws confetti on demand.
signal(SIGUSR1, SIG_IGN)
let testSignal = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: .main)
testSignal.setEventHandler {
    log("test confetti")
    showConfetti()
}
testSignal.resume()

log("watching your pull requests every \(Int(pollInterval))s")
let timer = Timer.scheduledTimer(withTimeInterval: pollInterval, repeats: true) { _ in poll() }
poll()
app.run()
