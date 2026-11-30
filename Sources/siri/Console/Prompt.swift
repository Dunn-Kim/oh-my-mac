import Foundation

extension Console {
  /// Reads one line in raw mode so Shift+Tab can switch the permission mode. nil means end of input.
  static func readPrompt() -> String? {
    guard tty else { return readLine() }
    var old = termios()
    tcgetattr(STDIN_FILENO, &old)
    var raw = old
    raw.c_lflag &= ~tcflag_t(ICANON | ECHO)  // ISIG stays on: Ctrl-C still quits
    raw.c_cc.16 = 1  // VMIN
    raw.c_cc.17 = 0  // VTIME
    tcsetattr(STDIN_FILENO, TCSANOW, &raw)
    defer { tcsetattr(STDIN_FILENO, TCSANOW, &old) }
    var line = ""
    var pending: [UInt8] = []  // bytes of a UTF-8 character still arriving
    // ponytail: redraws one terminal row; input longer than the window width draws badly. No history or cursor keys.
    func redraw() {
      print("\r\u{1B}[2K\(dim("[\(Permissions.mode.rawValue)]")) \(style("1;32", "❯")) \(style("1", line))", terminator: "")
      fflush(stdout)
    }
    func byte() -> UInt8? { var b: UInt8 = 0; return read(STDIN_FILENO, &b, 1) == 1 ? b : nil }
    print(dim(String(repeating: "─", count: 60)))  // rule between turns
    redraw()
    while let b = byte() {
      switch b {
      case 4 where line.isEmpty: print(); return nil  // Ctrl-D
      case 10, 13: print(); return line
      case 8, 127: if !line.isEmpty { line.removeLast(); redraw() }
      case 27:  // escape sequence; Shift+Tab is ESC [ Z
        guard byte() == UInt8(ascii: "[") else { continue }
        var final: UInt8 = 0
        while let c = byte() { if c >= 0x40 && c <= 0x7E { final = c; break } }
        if final == UInt8(ascii: "Z") {
          Permissions.cycleMode()
          redraw()
        }
      case 0..<32: continue
      default:
        pending.append(b)
        if let ch = String(validatingUTF8: pending.map { CChar(bitPattern: $0) } + [0]) { line += ch; pending = []; redraw() }
        else if pending.count > 4 { pending = [] }
      }
    }
    return nil
  }
}
