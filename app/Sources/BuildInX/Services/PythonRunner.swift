import Foundation

actor PythonRunner {
    static let shared = PythonRunner()

    private init() {}

    /// Path to the project root when running the dev (un-bundled) binary.
    /// Override at runtime with the BUILD_IN_X_DEV_ROOT env var.
    /// Defaults to the parent of the current working directory's `app/` if applicable.
    private static var devProjectRoot: String {
        if let env = ProcessInfo.processInfo.environment["BUILD_IN_X_DEV_ROOT"] {
            return env
        }
        let cwd = FileManager.default.currentDirectoryPath
        if cwd.hasSuffix("/app") {
            return (cwd as NSString).deletingLastPathComponent
        }
        return cwd
    }

    private var bundledResourcesURL: URL? {
        let resources = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Resources", isDirectory: true)
        let fm = FileManager.default
        // Bundle mode requires bundled python AT EXPECTED PATH
        let pythonAtBundle = resources.appendingPathComponent("python/bin/python3").path
        return fm.fileExists(atPath: pythonAtBundle) ? resources : nil
    }

    private var pythonPath: String {
        if let envPath = ProcessInfo.processInfo.environment["BUILD_IN_X_PYTHON"] {
            return envPath
        }
        if let res = bundledResourcesURL {
            return res.appendingPathComponent("python/bin/python3").path
        }
        return "\(Self.devProjectRoot)/venv/bin/python"
    }

    private var scriptsDir: String {
        if let envDir = ProcessInfo.processInfo.environment["BUILD_IN_X_SCRIPTS"] {
            return envDir
        }
        if let res = bundledResourcesURL {
            return res.appendingPathComponent("scripts").path
        }
        return Self.devProjectRoot
    }

    private var extraEnv: [String: String] {
        var env: [String: String] = [:]
        guard let res = bundledResourcesURL else { return env }
        env["PYTHONPATH"] = res.appendingPathComponent("site-packages").path
        env["PLAYWRIGHT_BROWSERS_PATH"] = res.appendingPathComponent("playwright-browsers").path
        env["HF_HOME"] = res.appendingPathComponent("huggingface_cache").path

        // Prepend bundled ffmpeg dir to PATH so mlx-whisper finds a full ffmpeg without brew.
        // We bundle a real arm64 ffmpeg in Resources/bin/ — Playwright's ffmpeg is stripped
        // (webm/VP8 only) and cannot decode iPhone H.264/AAC .mov clips.
        let ffmpegDir = res.appendingPathComponent("bin").path
        let currentPath = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        env["PATH"] = "\(ffmpegDir):\(currentPath)"
        return env
    }

    func transcribe(video: URL) async throws -> TranscribeResult {
        let json = try await runScript(
            name: "transcribe.py",
            args: ["--video", video.path]
        )
        return try decode(json: json, as: TranscribeResult.self, requireSuccess: true)
    }

    func generateCaptions(
        video: URL,
        type: PresetType,
        topic: String,
        transcript: String,
        links: [String],
        remarks: String,
        model: ModelChoice
    ) async throws -> CaptionsResult {
        var args: [String] = [
            "--type", type.rawValue,
            "--topic", topic,
            "--count", "3",
            "--model", model.rawValue,
        ]
        if !transcript.isEmpty {
            args.append(contentsOf: ["--transcript", transcript])
        }
        if !remarks.isEmpty {
            args.append(contentsOf: ["--remarks", remarks])
        }
        if !links.isEmpty {
            args.append("--links")
            args.append(contentsOf: links)
        }
        let json = try await runScript(name: "gen_captions.py", args: args)
        let result = try decode(json: json, as: CaptionsResult.self, requireSuccess: true)
        return result
    }

    func postVideo(video: URL, caption: String, dryRun: Bool) async throws -> PostResult {
        var args = ["--video", video.path, "--caption", caption]
        if dryRun { args.append("--dry-run") }
        let json = try await runScript(name: "post_video.py", args: args)
        return try decode(json: json, as: PostResult.self, requireSuccess: true)
    }

    private func runScript(name: String, args: [String]) async throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: pythonPath)
        process.arguments = ["\(scriptsDir)/\(name)"] + args

        var env = ProcessInfo.processInfo.environment
        for (k, v) in extraEnv { env[k] = v }
        process.environment = env

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr

        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Data, Error>) in
            do {
                try process.run()
            } catch {
                cont.resume(throwing: error)
                return
            }
            DispatchQueue.global(qos: .userInitiated).async {
                process.waitUntilExit()
                let out = stdout.fileHandleForReading.readDataToEndOfFile()
                let err = stderr.fileHandleForReading.readDataToEndOfFile()
                if process.terminationStatus != 0 && out.isEmpty {
                    let msg = String(data: err, encoding: .utf8) ?? "unknown error"
                    cont.resume(throwing: PythonRunnerError(message: "\(name) exited with code \(process.terminationStatus): \(msg.prefix(500))"))
                    return
                }
                cont.resume(returning: out)
            }
        }
    }

    private func decode<T: Decodable>(json: Data, as type: T.Type, requireSuccess: Bool) throws -> T {
        let lines = (String(data: json, encoding: .utf8) ?? "")
            .split(whereSeparator: { $0.isNewline })
            .map { String($0) }
        guard let lastLine = lines.last(where: { $0.hasPrefix("{") }) ?? lines.last,
              let lineData = lastLine.data(using: .utf8) else {
            throw PythonRunnerError(message: "No JSON in script output")
        }
        let decoded = try JSONDecoder().decode(T.self, from: lineData)
        if requireSuccess {
            let mirror = Mirror(reflecting: decoded)
            let success = mirror.children.first(where: { $0.label == "success" })?.value as? Bool ?? false
            if !success {
                let error = mirror.children.first(where: { $0.label == "error" })?.value as? String
                let message = mirror.children.first(where: { $0.label == "message" })?.value as? String
                throw PythonRunnerError(message: [error, message].compactMap { $0 }.joined(separator: ": ").nilIfEmpty ?? "Script failed")
            }
        }
        return decoded
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
