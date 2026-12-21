import AppKit
import Carbon.HIToolbox

/// Recognize two complete, unmodified taps. Only a count of intervening
/// key-downs is needed, never the keys or their text.
struct DoubleControl {
    private var down: (time: TimeInterval, count: UInt32)?
    private var first: (time: TimeInterval, count: UInt32)?

    mutating func update(key: UInt16, flags: NSEvent.ModifierFlags, time: TimeInterval, count: UInt32) -> Bool {
        let modifiers = flags.intersection([.control, .option, .command, .shift, .function])
        guard key == kVK_Control || key == kVK_RightControl else {
            self = Self()
            return false
        }
        if modifiers == .control && down == nil {
            down = (time, count)
            return false
        }
        guard modifiers.isEmpty, let press = down, count == press.count,
              time - press.time <= 0.35 else {
            self = Self()
            return false
        }
        down = nil
        if let prior = first, count == prior.count, time - prior.time <= 0.55 {
            first = nil
            return true
        }
        first = press
        return false
    }
}
