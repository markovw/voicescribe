import Foundation

/// The composition root is the only place that selects concrete adapters.
@MainActor enum AppDependencies {
    static func makeStudio(paths: ApplicationPaths = .live) -> Studio {
        let credentials = makeCredentials(paths: paths)
        return Studio(repository: JSONTranscriptRepository(directory: paths.library),
               preferences: makePreferences(paths: paths), credentials: credentials) {
            makeTranscriptionService(paths: paths, credentials: credentials)
        }
    }

    static func makePreferences(paths: ApplicationPaths = .live) -> UserDefaultsPreferences {
        UserDefaultsPreferences(defaults: paths.preferencesSuite.flatMap(UserDefaults.init(suiteName:)))
    }

    static func makeCredentials(paths: ApplicationPaths = .live) -> KeychainCredentialStore {
        var credentials = KeychainCredentialStore()
        if paths.preferencesSuite != nil { credentials.service = "local.voicescribe.validation.deepgram" }
        return credentials
    }

    static func makeTranscriptionService(paths: ApplicationPaths = .live,
                                         credentials: KeychainCredentialStore) -> any TranscriptionServicing {
        TranscriptionRouter(local: {
            TranscriptionPipeline(runner: EngineRunner(), audioPreparer: AudioSourcePreparer(exporter: PCMTrackExporter()),
                localRuntime: LocalModelRuntime(store: paths.library), resources: Bundle.main.resourceURL)
        }, cloud: {
            CloudTranscriptionService(audioPreparer: AudioSourcePreparer(exporter: AudioTrackExporter()),
                recognizer: DeepgramClient(), credentials: credentials,
                inspector: EngineSourceInspector(runner: EngineRunner(),
                    engine: Bundle.main.resourceURL?.appendingPathComponent("scribe"), encoder: AudioTrackExporter()))
        })
    }
}
