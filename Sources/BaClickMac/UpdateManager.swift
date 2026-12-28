import Foundation
import Combine
import AppKit

/// Result states surfaced in the management panel's update row.
enum UpdateState: Equatable {
    case idle
    case checking
    case upToDate
    case updateAvailable
    case downloading
    case installing
    case failed(String)
}

/// Checks GitHub for a newer BA Click release and — when possible — performs a
/// self-update: downloads the matching DMG, mounts it, replaces the running
/// app bundle via a detached helper script, and relaunches. When auto-update
/// isn't possible (raw binary, unwritable bundle location, or any failure) it
/// falls back to opening the GitHub Releases page so the user can grab the
/// DMG manually.
final class UpdateManager: ObservableObject {
    @Published private(set) var state: UpdateState = .idle
    @Published private(set) var latestVersion: String?
    /// Download progress 0...1 while `.downloading`.
    @Published private(set) var downloadProgress: Double = 0

    private let session: URLSession
    private var downloadTask: URLSessionDownloadTask?
    private var progressObservation: NSKeyValueObservation?
    /// The latest-release JSON from the GitHub API (kept for the asset lookup).
    private var latestRelease: [String: Any]?
    /// When the last check ran (also for automatic checks); used for throttling.
    private var lastCheckDate: Date?

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 60
        session = URLSession(configuration: config)
    }

    // MARK: - Public actions

    /// Query the GitHub API for the latest published release and compare it
    /// with the running version. Tries the direct API URL first, then each
    /// GitHub proxy in order when the direct connection fails (blocked
    /// network / timeout). Never throws — failures surface as `.failed`
    /// (or back to `.idle` when `silent`).
    func checkForUpdates(silent: Bool = false) {
        guard state != .checking, state != .downloading, state != .installing else { return }
        state = .checking
        lastCheckDate = Date()
        latestVersion = nil
        latestRelease = nil

        var urls = [AppInfo.latestReleaseAPI]
        urls += GitHubProxy.api.compactMap {
            URL(string: $0 + AppInfo.latestReleaseAPI.absoluteString)
        }

        fetchReleaseJSON(urls: urls, index: 0) { [weak self] object in
            DispatchQueue.main.async {
                guard let self else { return }
                guard let object, let tag = object["tag_name"] as? String else {
                    // Automatic checks stay quiet on failure (offline etc.) —
                    // the user didn't ask for this one.
                    self.state = silent ? .idle : .failed(L10n.t("updateCheckFailed"))
                    return
                }
                self.latestRelease = object
                self.latestVersion = UpdateManager.versionString(tag)
                self.state = UpdateManager.compare(AppInfo.version, tag) < 0 ? .updateAvailable : .upToDate
            }
        }
    }

    // MARK: - Automatic checks

    /// Minimum interval between automatic checks (launch / panel-open); quick
    /// panel toggling must not hammer the unauthenticated API (60 req/hr).
    static let autoCheckThrottle: TimeInterval = 60

    /// Pure throttle decision (unit-testable).
    static func isAutoCheckDue(lastCheck: Date?, now: Date, throttle: TimeInterval = autoCheckThrottle) -> Bool {
        guard let lastCheck else { return true }
        return now.timeIntervalSince(lastCheck) >= throttle
    }

    /// Automatic check triggered by app launch or the panel opening: silent
    /// (no error surface when offline) and throttled; never disturbs a check
    /// or an update already in progress. The manual button bypasses this.
    func autoCheckIfDue() {
        switch state {
        case .idle, .upToDate, .updateAvailable, .failed:
            break
        case .checking, .downloading, .installing:
            return
        }
        guard Self.isAutoCheckDue(lastCheck: lastCheckDate, now: Date()) else { return }
        checkForUpdates(silent: true)
    }

    /// Fetch the latest-release JSON, walking `urls` (direct then proxies) and
    /// stopping at the first success. Each attempt is capped at 8s so a dead
    /// direct connection degrades to the first working proxy quickly.
    private func fetchReleaseJSON(
        urls: [URL],
        index: Int,
        completion: @escaping ([String: Any]?) -> Void
    ) {
        guard index < urls.count else {
            completion(nil)
            return
        }
        var request = URLRequest(url: urls[index])
        request.timeoutInterval = 8
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("BA-Click-mac/\(AppInfo.version)", forHTTPHeaderField: "User-Agent")
        let task = session.dataTask(with: request) { [weak self] data, response, error in
            if let data, error == nil, (response as? HTTPURLResponse)?.statusCode == 200,
               let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               object["tag_name"] as? String != nil {
                completion(object)
                return
            }
            self?.fetchReleaseJSON(urls: urls, index: index + 1, completion: completion)
        }
        task.resume()
    }

    /// Open the repository home page in the browser.
    func openRepository() {
        NSWorkspace.shared.open(AppInfo.repoURL)
    }

    /// Open the Releases page in the browser.
    func openReleases() {
        NSWorkspace.shared.open(AppInfo.releasesURL)
    }

    /// Download + install the update for the running architecture. Falls back
    /// to opening the Releases page whenever auto-update can't be done.
    func installUpdate() {
        guard case .updateAvailable = state else { return }
        if Self.isHomebrewInstall() {
            state = .failed(L10n.t("homebrewUpdate"))
            return
        }
        guard let release = latestRelease,
              let assets = release["assets"] as? [[String: Any]],
              let target = assets.first(where: {
                  ($0["name"] as? String)?.contains("\(AppInfo.archSuffix).dmg") ?? false
              }),
              let urlString = target["browser_download_url"] as? String,
              let url = URL(string: urlString) else {
            fallbackToReleases()
            return
        }

        // Auto-update requires a real .app bundle in a writable location.
        let bundlePath = Bundle.main.bundlePath
        guard bundlePath.hasSuffix(".app"),
              canReplaceBundle(at: bundlePath) else {
            fallbackToReleases()
            return
        }

        state = .downloading
        downloadProgress = 0
        // Try the direct GitHub download URL first, then each proxy (the
        // proxies forward github.com/.../releases/download/... URLs).
        var urls = [url]
        urls += GitHubProxy.download.compactMap { URL(string: $0 + urlString) }
        downloadDMG(urls: urls, index: 0, currentApp: bundlePath)
    }

    /// Download the update DMG, walking `urls` (direct then proxies) and
    /// stopping at the first success. On total failure, falls back to opening
    /// the Releases page.
    private func downloadDMG(urls: [URL], index: Int, currentApp: String) {
        guard index < urls.count else {
            progressObservation = nil
            state = .failed(L10n.t("updateDownloadFailed"))
            openReleases()
            return
        }
        var request = URLRequest(url: urls[index])
        request.timeoutInterval = 30
        request.setValue("BA-Click-mac/\(AppInfo.version)", forHTTPHeaderField: "User-Agent")
        downloadProgress = 0
        let task = session.downloadTask(with: request) { [weak self] tempURL, response, error in
            // URLSession removes its file as soon as this callback returns.
            let dmg = error == nil ? Self.stageDownload(tempURL, response: response) : nil
            DispatchQueue.main.async {
                guard let self else {
                    if let dmg { try? FileManager.default.removeItem(at: dmg) }
                    return
                }
                self.progressObservation = nil
                self.downloadTask = nil
                if let dmg {
                    self.installFromDMG(at: dmg, currentApp: currentApp)
                } else {
                    self.downloadDMG(urls: urls, index: index + 1, currentApp: currentApp)
                }
            }
        }
        progressObservation = task.progress.observe(\.fractionCompleted) { [weak self] progress, _ in
            DispatchQueue.main.async {
                self?.downloadProgress = min(max(progress.fractionCompleted, 0), 1)
            }
        }
        downloadTask = task
        task.resume()
    }

    /// Release DMGs are compressed UDIF images. Check the trailer so a
    /// proxy's HTTP 200 error page cannot terminate the fallback chain.
    static func stageDownload(_ file: URL?, response: URLResponse?) -> URL? {
        guard let file, let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.mimeType != "text/html" else { return nil }
        let fm = FileManager.default
        let target = fm.temporaryDirectory.appendingPathComponent("BA-Click-\(UUID().uuidString).dmg")
        do {
            let handle = try FileHandle(forReadingFrom: file)
            defer { try? handle.close() }
            let size = try handle.seekToEnd()
            guard size > 512 else { return nil }
            try handle.seek(toOffset: size - 512)
            guard try handle.read(upToCount: 4) == Data("koly".utf8) else { return nil }
            try fm.moveItem(at: file, to: target)
            return target
        } catch {
            dlog("[update] unable to stage download: \(error)")
            return nil
        }
    }

    // MARK: - Auto-update internals

    /// True when the bundle's parent directory is writable, so the helper can
    /// `rm -rf` + `ditto` the bundle back into place without admin rights.
    private func canReplaceBundle(at path: String) -> Bool {
        let parent = (path as NSString).deletingLastPathComponent
        return FileManager.default.isWritableFile(atPath: parent)
    }

    /// True when the running bundle lives inside a Homebrew Caskroom. Those
    /// installs are managed by `brew upgrade`: /Applications holds a symlink
    /// into the versioned Caskroom directory, so an in-place self-update would
    /// desync Homebrew's bookkeeping — updates must go through brew.
    static func isHomebrewInstall(bundlePath: String = Bundle.main.bundlePath) -> Bool {
        bundlePath.contains("/Caskroom/")
    }

    private func fallbackToReleases() {
        state = .failed(L10n.t("updateNotPossible"))
        openReleases()
    }

    /// Mount the (already downloaded) DMG, locate the app inside, and hand the
    /// replacement + relaunch off to a detached helper script.
    private func installFromDMG(at dmgURL: URL, currentApp: String) {
        let fm = FileManager.default
        var handedOff = false
        defer { if !handedOff { try? fm.removeItem(at: dmgURL) } }
        guard let mount = mountDMG(at: dmgURL) else {
            state = .failed(L10n.t("updateMountFailed"))
            openReleases()
            return
        }
        let newApp = mount.appendingPathComponent("BA Click.app")
        guard fm.fileExists(atPath: newApp.path) else {
            detachDMG(mount)
            state = .failed(L10n.t("updateMountFailed"))
            openReleases()
            return
        }

        let helperURL = fm.temporaryDirectory
            .appendingPathComponent("ba-click-update-\(ProcessInfo.processInfo.processIdentifier).sh")
        let logURL = logFileURL()
        guard writeHelperScript(to: helperURL) else {
            detachDMG(mount)
            state = .failed(L10n.t("updateMountFailed"))
            openReleases()
            return
        }

        guard spawnDetached(
            helperURL,
            args: [
                String(ProcessInfo.processInfo.processIdentifier),
                currentApp,
                newApp.path,
                dmgURL.path,
                mount.path,
                logURL.path,
                helperURL.path
            ]
        ) else {
            detachDMG(mount)
            try? fm.removeItem(at: helperURL)
            fallbackToReleases()
            return
        }
        handedOff = true
        state = .installing
        // Give the panel a moment to paint "正在更新…" before we quit.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            NSApp.terminate(nil)
        }
    }

    /// Mount the DMG read-only and return its mount point, or nil.
    private func mountDMG(at url: URL) -> URL? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        process.arguments = ["attach", "-nobrowse", "-readonly", "-plist", url.path]
        let outPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let data = outPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0,
                  let plist = try? PropertyListSerialization.propertyList(
                      from: data, options: [], format: nil
                  ),
                  let dict = plist as? [String: Any],
                  let entities = dict["system-entities"] as? [[String: Any]] else {
                return nil
            }
            for entity in entities {
                if let mountPoint = entity["mount-point"] as? String {
                    return URL(fileURLWithPath: mountPoint)
                }
            }
            return nil
        } catch {
            return nil
        }
    }

    private func detachDMG(_ mount: URL) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        process.arguments = ["detach", mount.path]
        try? process.run()
    }

    /// A persistent (but small) update log in ~/Library/Logs/BA Click/.
    private func logFileURL() -> URL {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/BA Click")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("update.log")
    }

    /// The update helper script text. Internal (not private) so the unit
    /// tests can assert on its safety invariants.
    static func helperScriptText() -> String {
        // Positional args ($1...$7) are supplied by spawnDetached; every path
        // is double-quoted so spaces in e.g. "BA Click.app" are safe.
        """
        #!/bin/bash
        set -u
        APP_PID="$1"; CURRENT_APP="$2"; NEW_APP="$3"; DMG="$4"; MOUNT="$5"; LOG="$6"; SELF="$7"
        log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >> "$LOG"; }
        log "waiting for pid $APP_PID to exit"
        while kill -0 "$APP_PID" 2>/dev/null; do
          sleep 0.5
        done
        sleep 1
        if [ ! -d "$NEW_APP" ]; then
          log "ERROR: new app missing at $NEW_APP"
          open "https://github.com/HarryHello/ba-click-mac/releases"
          hdiutil detach "$MOUNT" >/dev/null 2>&1 || true
          rm -f "$DMG" "$SELF" || true
          exit 1
        fi
        # Only ever replace the running app with a build signed by the *same*
        # certificate: the new app must satisfy the running app's designated
        # requirement (identifier + pinned certificate hash). A tampered DMG
        # (e.g. served by a proxy) fails this and is refused.
        REQ="$(/usr/bin/codesign -d -r- "$CURRENT_APP" 2>&1 | sed -n 's/^designated => //p')"
        if [ -z "$REQ" ] || ! /usr/bin/codesign --verify --strict -R="$REQ" "$NEW_APP" >>"$LOG" 2>&1; then
          log "ERROR: signature check failed for $NEW_APP — refusing to replace"
          open "https://github.com/HarryHello/ba-click-mac/releases"
          hdiutil detach "$MOUNT" >/dev/null 2>&1 || true
          rm -f "$DMG" "$SELF" || true
          exit 1
        fi
        # Swap atomically: copy the new app to a staging dir beside the old
        # one, then rename-swap — so a failed copy can't leave no app at all.
        APP_DIR="$(dirname "$CURRENT_APP")"
        STAGE="$APP_DIR/.ba-click-update-stage"
        OLD="$APP_DIR/.ba-click-update-old"
        rm -rf "$STAGE" "$OLD"
        if ditto "$NEW_APP" "$STAGE" && mv "$CURRENT_APP" "$OLD" && mv "$STAGE" "$CURRENT_APP"; then
          log "replaced $CURRENT_APP"
          rm -rf "$OLD"
        else
          if [ ! -d "$CURRENT_APP" ] && [ -d "$OLD" ]; then
            mv "$OLD" "$CURRENT_APP"
          fi
          rm -rf "$STAGE"
          log "ERROR: failed to replace $CURRENT_APP"
          open "https://github.com/HarryHello/ba-click-mac/releases"
        fi
        hdiutil detach "$MOUNT" >/dev/null 2>&1 || true
        rm -f "$DMG" "$SELF" || true
        if [ -d "$CURRENT_APP" ]; then
          open "$CURRENT_APP"
        fi
        log "done"
        exit 0
        """
    }

    private func writeHelperScript(to url: URL) -> Bool {
        do {
            try Self.helperScriptText().write(to: url, atomically: true, encoding: .utf8)
            return true
        } catch {
            dlog("[update] could not write helper script: \(error)")
            return false
        }
    }

    /// Launch the helper detached from this process so it survives the app
    /// quitting. The script is invoked via `/bin/sh -c` with `nohup … &`, so
    /// it is fully decoupled from our process/lifetime and stdout/stderr pipes.
    private func spawnDetached(_ script: URL, args: [String]) -> Bool {
        let quoted = ([script.path] + args).map { arg -> String in
            let escaped = arg.replacingOccurrences(of: "'", with: "'\\''")
            return "'\(escaped)'"
        }
        let command = "nohup /bin/bash \(quoted.joined(separator: " ")) >/dev/null 2>&1 &"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", command]
        do {
            try process.run()
            return true
        } catch {
            dlog("[update] could not spawn helper: \(error)")
            return false
        }
    }

    // MARK: - Version parsing

    /// "v1.2.3" -> "1.2.3" (strip a leading v/V for display).
    static func versionString(_ string: String) -> String {
        var trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("v") {
            trimmed.removeFirst()
        }
        return trimmed
    }

    /// "v1.2.3-beta1" -> (core: [1,2,3], prerelease: "beta1").
    /// The pre-release suffix (after "-") is kept separate instead of being
    /// swallowed by the numeric parse — dropping it made "0.2.2-beta1"
    /// compare equal to "0.2" and misreport updates.
    static func parseVersion(_ string: String) -> (core: [Int], prerelease: String?) {
        var trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.hasPrefix("v") {
            trimmed.removeFirst()
        }
        if let hyphen = trimmed.firstIndex(of: "-") {
            let core = String(trimmed[..<hyphen]).split(separator: ".").compactMap { Int($0) }
            let pre = String(trimmed[trimmed.index(after: hyphen)...])
            return (core, pre.isEmpty ? nil : pre)
        }
        return (trimmed.split(separator: ".").compactMap { Int($0) }, nil)
    }

    /// "v1.2.3" / "1.2.3" -> [1, 2, 3] (numeric core, pre-release dropped).
    static func normalizeVersion(_ string: String) -> [Int] {
        parseVersion(string).core
    }

    /// -1 when a < b, 0 when equal, 1 when a > b (missing components = 0).
    static func compare(_ a: [Int], _ b: [Int]) -> Int {
        let count = max(a.count, b.count)
        for index in 0..<count {
            let av = index < a.count ? a[index] : 0
            let bv = index < b.count ? b[index] : 0
            if av != bv { return av < bv ? -1 : 1 }
        }
        return 0
    }

    /// String compare with semver pre-release semantics:
    /// `0.2.2-beta1 > 0.2.1` (newer core), but `0.2.2-beta1 < 0.2.2`
    /// (a pre-release sorts just below its own release).
    static func compare(_ a: String, _ b: String) -> Int {
        let pa = parseVersion(a)
        let pb = parseVersion(b)
        let core = compare(pa.core, pb.core)
        if core != 0 { return core }
        switch (pa.prerelease, pb.prerelease) {
        case (nil, nil): return 0
        case (.some, nil): return -1
        case (nil, .some): return 1
        case (let ap?, let bp?):
            if ap == bp { return 0 }
            return ap < bp ? -1 : 1
        }
    }
}
