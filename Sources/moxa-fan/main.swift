import Foundation
import MoxaSMC

// Usage:
//   moxa-fan list          show fans (no admin rights needed)
//   moxa-fan level <0-1>   0 = each fan's minimum, 1 = its maximum (admin)
//   moxa-fan auto          give control back to macOS (admin)

func fail(_ message: String, _ code: Int32 = 1) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

let args = Array(CommandLine.arguments.dropFirst())
guard let smc = SMC() else { fail("Couldn’t talk to this Mac’s fan controller.") }

switch args.first {
case "list":
    let fans = smc.fans()
    if fans.isEmpty { print("No fans found.") }
    for f in fans { print("Fan \(f.index + 1): \(Int(f.actual)) rpm (range \(Int(f.min))–\(Int(f.max)))") }
case "level":
    guard getuid() == 0 else { fail("Changing fan speed needs admin rights.") }
    guard args.count == 2, let level = Double(args[1]) else { fail("Usage: moxa-fan level <0-1>") }
    if !smc.setLevel(level) { fail("This Mac didn’t accept the new fan speed.", 2) }
case "auto":
    guard getuid() == 0 else { fail("Changing fan speed needs admin rights.") }
    if !smc.setAuto() { fail("This Mac didn’t accept the change back to automatic.", 2) }
default:
    fail("Usage: moxa-fan list | level <0-1> | auto")
}
