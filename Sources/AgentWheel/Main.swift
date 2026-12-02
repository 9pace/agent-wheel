import AppKit

@main
enum Main {
    static func main() {
        if CommandLine.arguments.contains("--version") {
            print(AppVersion.sentence())
            return
        }
        // The trigger, the setup panel and the wiring to the wheel come next.
    }
}
