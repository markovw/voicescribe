import Foundation

/// Headless mode of the app binary: `VoiceScribe transcribe <file> …`.
@MainActor enum CommandLineTool {
    static func handles(_ arguments: [String]) -> Bool {
        guard let first = arguments.first else { return false }
        return ["transcribe", "help", "-h", "--help"].contains(first)
    }

    static func run(_ arguments: [String]) -> Never {
        reopenFromBundle()
        let paths = ApplicationPaths.live
        let job: CommandLineJob
        do {
            switch try CommandLineOptions.parse(arguments, preferences: AppDependencies.makePreferences(paths: paths).load()) {
            case .help: print(CommandLineOptions.usage); exit(0)
            case .transcribe(let parsed): job = parsed
            }
        } catch {
            fail("\(error.localizedDescription)\n\n\(CommandLineOptions.usage)", status: 2)
        }
        guard FileManager.default.isReadableFile(atPath: job.request.source.path) else {
            fail("Cannot read \(job.request.source.path).", status: 1)
        }
        let service = AppDependencies.makeTranscriptionService(paths: paths, credentials: AppDependencies.makeCredentials(paths: paths))
        var lastStage = ""
        if !job.quiet {
            service.onProgress = { progress in
                guard !progress.stage.isEmpty, progress.stage != lastStage else { return }
                lastStage = progress.stage
                fputs("\(progress.stage)\n", stderr)
            }
        }
        // Stage names inside engine logs arrive only when polled, as in the app.
        let ticker = Timer(timeInterval: 0.5, repeats: true) { _ in MainActor.assumeIsolated { service.refreshProgress() } }
        RunLoop.main.add(ticker, forMode: .default)
        // Ctrl-C or a supervisor's SIGTERM stops subprocesses, removes temporary audio and
        // cancels the task, which is what interrupts a Deepgram upload.
        var work: Task<Void, Never>?
        let stops = [SIGINT, SIGTERM].map { number -> DispatchSourceSignal in
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { MainActor.assumeIsolated { service.cancel(); work?.cancel() } }
            source.resume()
            return source
        }
        work = Task { @MainActor in
            defer { withExtendedLifetime(stops) {} }
            do {
                let transcript = try await service.transcribe(job.request, previous: nil)
                try Task.checkCancellation()
                if transcript.segments.isEmpty && !job.quiet { fputs("No speech detected.\n", stderr) }
                let saved = try job.destination.write(transcript, format: job.format)
                print(saved.path)
                exit(0)
            } catch {
                // A cancelled upload throws URLError.cancelled rather than CancellationError.
                if error is CancellationError || Task.isCancelled { fail("Stopped. Nothing was saved.", status: 130) }
                fail(error.localizedDescription, status: 1)
            }
        }
        RunLoop.main.run()
        exit(1)
    }

    /// Through a symlink (`~/.local/bin/voicescribe`) macOS sees no app bundle, so
    /// resources and saved settings are missing. Run the real executable instead.
    private static func reopenFromBundle() {
        guard Bundle.main.bundleIdentifier == nil, let current = Bundle.main.executableURL else { return }
        let real = current.resolvingSymlinksInPath()
        guard real.path != current.path else { return }
        let argv = ([real.path] + CommandLine.arguments.dropFirst()).map { strdup($0) } + [nil]
        execv(real.path, argv)
        fail("Cannot start \(real.path).", status: 1)
    }

    private static func fail(_ message: String, status: Int32) -> Never {
        fputs("voicescribe: \(message)\n", stderr)
        exit(status)
    }
}
