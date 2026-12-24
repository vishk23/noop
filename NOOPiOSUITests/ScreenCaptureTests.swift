import XCTest

/// Opens every page of a capture plan in every language of the plan, scrolls each page to its end and records
/// what it showed: the visible labels with their frames, per viewport, and a screenshot per viewport for the
/// languages that get one. iOS half of the page capture; Android's is Tools/screens/capture_android.py.
///
/// The plan comes from Tools/screens/ios_plan.py (built from docs/fork/pages.json, which holds every page ID
/// and its start route): run Tools/screens/run_ios.sh, which writes it and passes its path as
/// TEST_RUNNER_NOOP_SCREENS_PLAN. Without a plan the test skips, so an ordinary test run never pays for it.
/// Each page starts cold with `--demo-data` (the shared synthetic demo account Android seeds, no personal data), its `--demo-tab`,
/// `--demo-route` or `--demo-screen`, and the run's `-AppleLanguages` / `-AppleLocale`.
///
/// Output per page and language: <out>/<lang>/<page folder>/capture-<appearance>.json and <appearance>-NN.png,
/// written to the host folder the plan names; Tools/screens/ios_export.py turns them into the texts.json the
/// scan and the screen review read. When that folder cannot be written, or the plan asks for it, the same
/// files are attached to the test result instead, named `<prefix>__<lang>__<appearance>__<folder>__<NN|capture>`.
final class ScreenCaptureTests: XCTestCase {

    @MainActor
    func testCapturePages() throws {
        guard let path = ProcessInfo.processInfo.environment["NOOP_SCREENS_PLAN"], !path.isEmpty else {
            throw XCTSkip("No capture plan: run Tools/screens/run_ios.sh, which sets TEST_RUNNER_NOOP_SCREENS_PLAN.")
        }
        continueAfterFailure = true
        let plan = try JSONDecoder().decode(CapturePlan.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
        for run in plan.runs {
            for page in plan.pages {
                let started = Date()
                let (record, shots) = capture(page: page, run: run, plan: plan)
                save(record, shots: shots, page: page, run: run, plan: plan)
                print("ScreenCapture [\(run.lang) \(plan.appearance)] \(page.id): \(record.status), "
                      + "\(record.viewports.count) viewports, end \(record.end ?? "-"), "
                      + "\(Int(Date().timeIntervalSince(started)))s")
            }
        }
    }

    // MARK: - One page

    @MainActor
    private func capture(page: CapturePage, run: CaptureRun, plan: CapturePlan) -> (PageCapture, [Int: Data]) {
        let app = XCUIApplication()
        app.launchArguments = run.args + page.args
        app.launch()
        Thread.sleep(forTimeInterval: plan.startWait)
        var record = PageCapture(appearance: plan.appearance, status: "ok", error: nil, end: nil, viewports: [])
        var shots: [Int: Data] = [:]
        var previous: [String]?
        let limit = page.scrolls ? max(1, plan.maxViewports) : 1
        for index in 1...limit {
            guard app.state == .runningForeground else {
                record.status = "crash"
                record.error = "viewport \(index): the app is no longer in the foreground"
                break
            }
            let seen: (texts: [SeenText], screen: CGRect)
            do {
                seen = try visibleTexts(of: app)
            } catch {
                record.status = "error"
                record.error = "viewport \(index): \(error)"
                break
            }
            let current = signature(seen.texts, screen: seen.screen)
            if let previous, previous == current {
                // This viewport repeats the last one: the end was already recorded.
                record.end = "stable"
                break
            }
            var viewport = Viewport(index: index, png: nil, texts: seen.texts)
            if run.shots {
                viewport.png = pngName(index, appearance: plan.appearance)
                shots[index] = app.screenshot().pngRepresentation
            }
            record.viewports.append(viewport)
            if !page.scrolls {
                record.end = "no-scroll"
                break
            }
            if index == limit {
                record.end = "cap"
                break
            }
            previous = current
            swipeUp(app)
        }
        app.terminate()
        return (record, shots)
    }

    /// Every label and string value on screen, from one snapshot of the hierarchy (one round trip, where
    /// querying elements one by one costs one each).
    @MainActor
    private func visibleTexts(of app: XCUIApplication) throws -> (texts: [SeenText], screen: CGRect) {
        let root = try app.snapshot()
        let screen = root.frame
        var texts: [SeenText] = []
        var seen = Set<String>()
        func walk(_ node: XCUIElementSnapshot) {
            let frame = node.frame
            if node.elementType != .application, frame.width > 0, frame.height > 0, frame.intersects(screen) {
                let bounds = [Int(frame.minX.rounded()), Int(frame.minY.rounded()),
                              Int(frame.maxX.rounded()), Int(frame.maxY.rounded())]
                var candidates = [("label", node.label)]
                if let value = node.value as? String, value != node.label {
                    candidates.append(("value", value))
                }
                for (source, raw) in candidates {
                    let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                    if text.isEmpty || !seen.insert("\(text)|\(bounds)").inserted {
                        continue
                    }
                    texts.append(SeenText(text: text, source: source, bounds: bounds,
                                          cls: typeName(node.elementType)))
                }
            }
            for child in node.children {
                walk(child)
            }
        }
        walk(root)
        return (texts, screen)
    }

    /// What a viewport shows between the navigation bar and the tab bar: equal signatures mean the last
    /// swipe moved nothing.
    private func signature(_ texts: [SeenText], screen: CGRect) -> [String] {
        let top = screen.minY + screen.height * 0.12
        let bottom = screen.maxY - screen.height * 0.12
        return texts.filter { text in
            let middle = CGFloat(text.bounds[1] + text.bounds[3]) / 2
            return middle > top && middle < bottom
        }.map { "\($0.text)@\($0.bounds)" }.sorted()
    }

    /// A slow drag from low to high in the middle of the window, so the content moves by about half a screen
    /// and the next viewport overlaps this one.
    @MainActor
    private func swipeUp(_ app: XCUIApplication) {
        let window = app.windows.firstMatch
        let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.78))
        let end = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.30))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
        Thread.sleep(forTimeInterval: 0.8)
    }

    private func typeName(_ type: XCUIElement.ElementType) -> String {
        switch type {
        case .staticText: return "StaticText"
        case .button: return "Button"
        case .image: return "Image"
        case .textField: return "TextField"
        case .textView: return "TextView"
        case .cell: return "Cell"
        case .link: return "Link"
        case .tabBar, .tab: return "Tab"
        case .navigationBar: return "NavigationBar"
        case .other: return "Other"
        default: return "Type\(type.rawValue)"
        }
    }

    private func pngName(_ index: Int, appearance: String) -> String {
        "\(appearance)-" + String(format: "%02d", index) + ".png"
    }

    // MARK: - Output

    @MainActor
    private func save(_ record: PageCapture, shots: [Int: Data], page: CapturePage, run: CaptureRun,
                      plan: CapturePlan) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let json = try? encoder.encode(record) else {
            XCTFail("could not encode the capture of \(page.id)")
            return
        }
        let folder = URL(fileURLWithPath: plan.out)
            .appendingPathComponent(run.lang, isDirectory: true)
            .appendingPathComponent(page.folder, isDirectory: true)
        var written = false
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try json.write(to: folder.appendingPathComponent("capture-\(plan.appearance).json"))
            for (index, data) in shots {
                try data.write(to: folder.appendingPathComponent(pngName(index, appearance: plan.appearance)))
            }
            written = true
        } catch {
            print("ScreenCapture: cannot write \(folder.path) (\(error)); attaching the files instead")
        }
        guard plan.attach || !written else { return }
        let base = "\(plan.attachmentPrefix)__\(run.lang)__\(plan.appearance)__\(page.folder)__"
        attach(json, name: base + "capture", type: "public.json")
        for (index, data) in shots.sorted(by: { $0.key < $1.key }) {
            attach(data, name: base + String(format: "%02d", index), type: "public.png")
        }
    }

    private func attach(_ data: Data, name: String, type: String) {
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: type)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

// MARK: - Plan and record (the JSON of Tools/screens/ios_plan.py and Tools/screens/layout.py)

struct CapturePlan: Decodable {
    let out: String
    let appearance: String
    let attach: Bool
    let attachmentPrefix: String
    let maxViewports: Int
    let startWait: Double
    let runs: [CaptureRun]
    let pages: [CapturePage]

    enum CodingKeys: String, CodingKey {
        case out, appearance, attach, runs, pages
        case attachmentPrefix = "attachment_prefix"
        case maxViewports = "max_viewports"
        case startWait = "start_wait"
    }
}

struct CaptureRun: Decodable {
    let lang: String
    let args: [String]
    let shots: Bool
}

struct CapturePage: Decodable {
    let id: String
    let folder: String
    let title: String
    let scrolls: Bool
    let args: [String]
}

struct SeenText: Codable, Equatable {
    let text: String
    let source: String
    let bounds: [Int]
    let cls: String
}

struct Viewport: Codable {
    let index: Int
    var png: String?
    let texts: [SeenText]
}

struct PageCapture: Codable {
    let appearance: String
    var status: String
    var error: String?
    var end: String?
    var viewports: [Viewport]
}
