import Foundation

/// Every key the game answers to, from the Mac's keyboard or one joined to the iPad.
extension CasinoModel {
    static let escape = "\u{1b}", left = "left", right = "right", up = "up", down = "down"

    /// True when the key meant something here.
    func pressed(_ ch: String) -> Bool {
        if ch == Self.escape { if card != nil { card = nil } else { leaveTable() }; return true }      // Esc
        if screen == .lobby {
            if ch == "l" { card = card == .ledger ? nil : .ledger; return true }
            if card != nil { return true }
            if ch == "\r" { NotificationCenter.default.post(name: .lobbyKey, object: "return"); return true }
            if ch == Self.left { NotificationCenter.default.post(name: .lobbyKey, object: "left"); return true }
            if ch == Self.right { NotificationCenter.default.post(name: .lobbyKey, object: "right"); return true }
            if ch == Self.down { NotificationCenter.default.post(name: .lobbyKey, object: "down"); return true }
            if ch == Self.up { NotificationCenter.default.post(name: .lobbyKey, object: "up"); return true }
            return false
        }
        if ch == "?" || ch == "/" { toggleRules(); return true }
        if handleKey(ch) { return true }
        if screen == .craps {
            let cr = craps
            if let d = Int(ch), (1...Chips.values.count).contains(d) { cr.chipIndex = d - 1; return true }
            switch ch {
            case " ": cr.roll(); return true
            case "o": cr.addOdds(); return true
            case "x": cr.clearOffBets(); return true
            default: return false
            }
        }
        if screen == .blackjack {
            let bj = blackjack
            if let d = Int(ch), (1...Chips.values.count).contains(d) { bj.chipIndex = d - 1; return true }
            switch ch {
            case " ": bj.deal(); return true
            case "h": bj.act(.hit); return true
            case "s": bj.act(.stand); return true
            case "d": bj.act(.double); return true
            case "p": bj.act(.split); return true
            case "i": bj.act(.takeInsurance); return true
            case "n": bj.act(.declineInsurance); return true
            case "\u{7f}": bj.removeChip(); return true
            case "x": bj.clearBet(); return true
            case "r": bj.rebet(); return true
            case "t": bj.showAdvice(); return true
            default: return false
            }
        }
        if let d = Int(ch), (1...Chips.values.count).contains(d) { roulette.chipIndex = d - 1; return true }
        switch ch {
        case " ": roulette.spin(); return true
        case "\u{7f}": roulette.undo(); return true
        case "x": roulette.clearBets(); return true
        case "r": roulette.rebet(); return true
        case "c": roulette.toggleCamera(); return true
        default: return false
        }
    }
}
