import Foundation
import AlloyPlayCore

@main
struct AlloyPlayCLI {
    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        do {
            try run(arguments: args)
        } catch {
            fputs("Error: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }

    static func run(arguments: [String]) throws {
        guard let command = arguments.first else {
            printUsage()
            return
        }

        let paths = AlloyPlayPaths()
        let runner = WineProcessRunner(paths: paths)
        let prefixManager = PrefixManager(paths: paths, runner: runner)

        switch command {
        case "doctor":
            let report = EnvironmentDoctor(paths: paths).run()
            print("AlloyPlay Environment Doctor")
            print("----------------------------")
            for check in report.checks {
                let icon = check.passed ? "[OK]" : "[!!]"
                print("\(icon) \(check.name): \(check.detail)")
            }
            if !report.isHealthy {
                exit(1)
            }

        case "status":
            let manifest = try runner.loadManifest()
            print("Runtime Home: \(paths.baseDirectory.path)")
            print("Wine:         \(manifest.wineVersion) (\(manifest.wineBinaryPath))")
            print("DXMT:         \(manifest.dxmtVersion)")
            print("DXVK:         \(manifest.dxvkVersion ?? "not installed")")
            print("MoltenVK:     \(manifest.moltenVKVersion ?? "not installed")")
            let prefixes = prefixManager.listPrefixes()
            print("Prefixes:     \(prefixes.isEmpty ? "(none)" : prefixes.joined(separator: ", "))")

        case "prefix":
            try handlePrefix(Array(arguments.dropFirst()), manager: prefixManager)

        case "run":
            try handleRun(Array(arguments.dropFirst()), runner: runner)

        case "kill":
            let prefixName = parseOption("--prefix", in: Array(arguments.dropFirst())) ?? "default"
            let result = try runner.killPrefix(prefixName: prefixName)
            print("Sent wineserver -k to prefix '\(prefixName)' (exit \(result.exitCode)).")

        case "-h", "--help", "help":
            printUsage()

        default:
            fputs("Unknown command: \(command)\n", stderr)
            printUsage()
            exit(2)
        }
    }

    static func handlePrefix(_ args: [String], manager: PrefixManager) throws {
        guard let sub = args.first else {
            print("Usage: alloyplay prefix <init|list> [name] [--backend dxmt|dxvk|d3dmetal|wined3d]")
            return
        }
        switch sub {
        case "list":
            let prefixes = manager.listPrefixes()
            if prefixes.isEmpty {
                print("No prefixes initialized yet.")
            } else {
                for name in prefixes {
                    print("- \(name)")
                }
            }
        case "init":
            let rest = Array(args.dropFirst())
            let backendRaw = parseOption("--backend", in: rest) ?? "dxmt"
            guard let backend = GraphicsBackend(rawValue: backendRaw) else {
                fputs("Invalid backend '\(backendRaw)'. Choose: dxmt, dxvk, d3dmetal, wined3d\n", stderr)
                exit(2)
            }
            let name = positionalArgs(from: rest, optionsWithValues: ["--backend"]).first ?? "default"
            print("Initializing prefix '\(name)' with backend '\(backend.rawValue)'...")
            let metadata = try manager.initializePrefix(name: name, backend: backend)
            print("Prefix '\(metadata.name)' ready (Wine \(metadata.wineVersion), backend \(metadata.defaultBackend.rawValue)).")
        default:
            fputs("Unknown prefix subcommand: \(sub)\n", stderr)
            exit(2)
        }
    }

    static func handleRun(_ args: [String], runner: WineProcessRunner) throws {
        let prefixName = parseOption("--prefix", in: args) ?? "default"
        let backendRaw = parseOption("--backend", in: args) ?? "dxmt"
        guard let backend = GraphicsBackend(rawValue: backendRaw) else {
            fputs("Invalid backend '\(backendRaw)'. Choose: dxmt, dxvk, d3dmetal, wined3d\n", stderr)
            exit(2)
        }
        let enableHUD = args.contains("--hud")
        let wineArgs = extractRunTarget(from: args)
        guard !wineArgs.isEmpty else {
            fputs("Usage: alloyplay run [--prefix name] [--backend dxmt|dxvk|d3dmetal|wined3d] [--hud] [--] <exe> [args...]\n", stderr)
            exit(2)
        }

        let options = LaunchOptions(backend: backend, enableMetalHUD: enableHUD)
        let result = try runner.runWine(
            prefixName: prefixName,
            arguments: wineArgs,
            options: options,
            captureOutput: false
        )
        if result.exitCode != 0 {
            exit(result.exitCode)
        }
    }

    private static func parseOption(_ flag: String, in args: [String]) -> String? {
        guard let index = args.firstIndex(of: flag), index + 1 < args.count else {
            return nil
        }
        return args[index + 1]
    }

    private static func positionalArgs(from args: [String], optionsWithValues: Set<String>) -> [String] {
        var result: [String] = []
        var i = 0
        while i < args.count {
            let token = args[i]
            if optionsWithValues.contains(token) {
                i += 2
                continue
            }
            if token.hasPrefix("-") {
                i += 1
                continue
            }
            result.append(token)
            i += 1
        }
        return result
    }

    private static func extractRunTarget(from args: [String]) -> [String] {
        if let separator = args.firstIndex(of: "--") {
            return Array(args.suffix(from: separator + 1))
        }
        let optionsWithValues: Set<String> = ["--prefix", "--backend"]
        let flags: Set<String> = ["--hud"]
        var i = 0
        while i < args.count {
            let token = args[i]
            if optionsWithValues.contains(token) {
                i += 2
                continue
            }
            if flags.contains(token) {
                i += 1
                continue
            }
            return Array(args.suffix(from: i))
        }
        return []
    }

    static func printUsage() {
        print("""
        AlloyPlay CLI (Milestone 1 — Core Runner)

        Commands:
          doctor                                    Check Rosetta 2, Wine, DXMT, and prefix health
          status                                    Show installed runtime versions and prefixes
          prefix list                               List initialized Wine prefixes
          prefix init [name] [--backend <backend>]  Create prefix and install graphics backend (default: dxmt)
          run [--prefix name] [--backend <backend>] [--hud] [--] <exe> [args...]
                                                    Execute a Windows binary through Wine + Metal
          kill [--prefix name]                      Stop all Wine processes in a prefix
        """)
    }
}
