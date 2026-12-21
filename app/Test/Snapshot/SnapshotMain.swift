import SwiftUI
import AppKit

@main
struct SnapshotMain {
    @MainActor
    static func main() {
        let args = CommandLine.arguments
        let root = FileManager.default.currentDirectoryPath
        let outDir = args.count > 1 ? args[1] : (root + "/build/shots")
        try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)

        let store = MailStore()
        let parent = (root as NSString).deletingLastPathComponent
        // 数据目录默认 ../.data（真实快照），可用 HKU_SNAPSHOT_DATA 指向 Test/DemoData 之类
        let dataDir = ProcessInfo.processInfo.environment["HKU_SNAPSHOT_DATA"] ?? (parent + "/.data")
        let cachePath = dataDir + "/llm-demo-cache.json"
        var demoNow = Date()
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Hong_Kong")!
        if let d = cal.date(from: DateComponents(year: 2026, month: 12, day: 11, hour: 18, minute: 30)) {
            demoNow = d
        }
        store.importDemo(inboxPath: dataDir + "/inbox.json",
                         bodiesDir: dataDir + "/bodies",
                         llmCachePath: FileManager.default.fileExists(atPath: cachePath) ? cachePath : nil,
                         now: demoNow)

        func render<V: View>(_ name: String, _ view: V, size: CGSize) {
            let v = ZStack(alignment: .topLeading) {
                Color(nsColor: .windowBackgroundColor)
                view.environmentObject(store)
                    .frame(width: size.width, alignment: .topLeading)
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipped()
            let r = ImageRenderer(content: v)
            r.scale = 2
            guard let img = r.nsImage,
                  let tiff = img.tiffRepresentation,
                  let rep = NSBitmapImageRep(data: tiff),
                  let png = rep.representation(using: .png, properties: [:]) else {
                print("render failed:", name); return
            }
            let path = (outDir as NSString).appendingPathComponent(name + ".png")
            try? png.write(to: URL(fileURLWithPath: path))
            print("wrote", path)
        }

        render("home", HomeView(tab: .constant(.home)), size: CGSize(width: 1180, height: 1560))
        render("urgent", UrgentView(), size: CGSize(width: 1180, height: 1240))
        render("category-course", CategoryView(category: .course), size: CGSize(width: 1180, height: 1000))
        render("category-career", CategoryView(category: .career), size: CGSize(width: 1180, height: 1000))
        render("allmail", AllMailView(), size: CGSize(width: 1180, height: 900))
        render("settings", SettingsView(), size: CGSize(width: 1180, height: 1200))
    }
}
