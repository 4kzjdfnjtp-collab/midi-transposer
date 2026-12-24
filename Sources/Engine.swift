// 移調のロジックだけを持つ部分。CoreMIDIやUIには依存しない(テストしやすくするため)。

struct TransposeEngine {
    static let limit = 12
    static let bendCenter = 8192

    /// modはこの値以上で設定モードに入り、modOff以下で抜ける。
    /// ホイールが0付近で細かく揺れても、勝手に切り替わらないように差をつけている。
    static let modOn = 5
    static let modOff = 2

    /// ベンドがこの幅を超えたら「弾いた」とみなし、bendRest以内に戻るまで次は数えない。
    static let bendFlick = 4096
    static let bendRest = 1500

    private struct Key: Hashable {
        let channel: UInt8
        let note: UInt8
    }

    private(set) var transpose = 0
    private(set) var isSetting = false

    /// 押されている鍵盤 → 実際に鳴らした音。途中で移調が変わっても、離したとき正しい音を止める。
    private var held: [Key: UInt8] = [:]
    /// 同じ音が複数の鍵盤から鳴っている数。
    private var sounding: [Key: Int] = [:]
    /// 設定モード中にキー指定として使った鍵盤。離した信号もDAWに送らない。
    private var controlKeys: Set<Key> = []
    /// 直前にDAWへ送ったベンド値(チャンネルごと)。
    private var sentBend: [UInt8: Int] = [:]
    private var bendArmed = true
    /// 設定モードを抜けた時点でベンドが倒れていたら、真ん中に戻るまで送らない。
    private var bendBlocked = false
    private var lastBend = TransposeEngine.bendCenter

    mutating func setTranspose(_ value: Int) {
        transpose = max(-Self.limit, min(Self.limit, value))
    }

    /// C=0, C#=+1 … F#=+6, G=-5 … B=-1
    static func offset(forNote note: UInt8) -> Int {
        let pitchClass = Int(note) % 12
        return pitchClass <= 6 ? pitchClass : pitchClass - 12
    }

    /// MIDIメッセージ1つを受け取り、DAWへ送るメッセージを返す。
    mutating func process(_ message: [UInt8]) -> [[UInt8]] {
        guard let status = message.first, status >= 0x80 else { return [] }
        let channel = status & 0x0F

        switch status & 0xF0 {
        case 0x90 where message.count >= 3 && message[2] > 0:
            return noteOn(channel, message[1], message[2])
        case 0x80 where message.count >= 3, 0x90 where message.count >= 3:
            return noteOff(channel, message[1], message[2])
        case 0xA0 where message.count >= 3:
            guard let out = held[Key(channel: channel, note: message[1])] else { return [] }
            return [[status, out, message[2]]]
        case 0xB0 where message.count >= 3 && message[1] == 1:
            return modWheel(Int(message[2]))
        case 0xE0 where message.count >= 3:
            return pitchBend(channel, message)
        default:
            return [message]
        }
    }

    /// 鳴っている音をすべて止める。
    mutating func releaseAll() -> [[UInt8]] {
        var out = sounding.keys.map { [0x80 | $0.channel, $0.note, 0] }
        for channel in UInt8(0)..<16 {
            out.append([0xB0 | channel, 64, 0])
            out.append([0xB0 | channel, 123, 0])
            out.append([0xE0 | channel, 0, 64])
        }
        held.removeAll()
        sounding.removeAll()
        controlKeys.removeAll()
        sentBend.removeAll()
        return out
    }

    /// 入力機器が変わったとき、ホイールの状態を初期値に戻す。
    mutating func resetWheels() {
        isSetting = false
        bendArmed = true
        bendBlocked = false
        lastBend = Self.bendCenter
    }

    // MARK: - 内部処理

    private mutating func noteOn(_ channel: UInt8, _ note: UInt8, _ velocity: UInt8) -> [[UInt8]] {
        let key = Key(channel: channel, note: note)
        if isSetting {
            controlKeys.insert(key)
            setTranspose(Self.offset(forNote: note))
            return []
        }
        controlKeys.remove(key)
        var out = held[key] != nil ? noteOff(channel, note, 0) : []
        let shifted = Int(note) + transpose
        guard (0...127).contains(shifted) else { return out }
        let outNote = UInt8(shifted)
        held[key] = outNote
        sounding[Key(channel: channel, note: outNote), default: 0] += 1
        out.append([0x90 | channel, outNote, velocity])
        return out
    }

    private mutating func noteOff(_ channel: UInt8, _ note: UInt8, _ velocity: UInt8) -> [[UInt8]] {
        let key = Key(channel: channel, note: note)
        // 設定モードに入る前から鳴っていた音は、ここで必ず止める。
        if let outNote = held.removeValue(forKey: key) {
            controlKeys.remove(key)
            let outKey = Key(channel: channel, note: outNote)
            let remaining = (sounding[outKey] ?? 1) - 1
            if remaining > 0 {
                sounding[outKey] = remaining
                return []
            }
            sounding[outKey] = nil
            return [[0x80 | channel, outNote, velocity]]
        }
        controlKeys.remove(key)
        return []
    }

    private mutating func modWheel(_ value: Int) -> [[UInt8]] {
        if !isSetting && value >= Self.modOn {
            isSetting = true
            // 倒したまま設定モードに入った場合は、一度戻すまで数えない。
            bendArmed = abs(lastBend - Self.bendCenter) <= Self.bendRest
            // DAW側のベンドが曲がったまま残らないように真ん中へ戻す。
            let bent = sentBend.filter { $0.value != Self.bendCenter }.map { $0.key }.sorted()
            for channel in bent { sentBend[channel] = Self.bendCenter }
            return bent.map { [0xE0 | $0, 0, 64] }
        }
        if isSetting && value <= Self.modOff {
            isSetting = false
            bendBlocked = abs(lastBend - Self.bendCenter) > Self.bendRest
        }
        return []
    }

    private mutating func pitchBend(_ channel: UInt8, _ message: [UInt8]) -> [[UInt8]] {
        let value = Int(message[1]) | Int(message[2]) << 7
        lastBend = value
        let distance = value - Self.bendCenter

        if isSetting {
            if bendArmed && abs(distance) >= Self.bendFlick {
                setTranspose(transpose + (distance > 0 ? 1 : -1))
                bendArmed = false
            } else if abs(distance) <= Self.bendRest {
                bendArmed = true
            }
            return []
        }
        if bendBlocked {
            guard abs(distance) <= Self.bendRest else { return [] }
            bendBlocked = false
        }
        sentBend[channel] = value
        return [message]
    }
}

/// CoreMIDIの1パケットに入ったバイト列を、メッセージごとに分ける。
/// SysExなどのシステムメッセージは移調に関係ないので捨てる。
func splitMessages(_ bytes: [UInt8]) -> [[UInt8]] {
    var result: [[UInt8]] = []
    var index = 0
    while index < bytes.count {
        let status = bytes[index]
        guard status >= 0x80 && status < 0xF0 else {
            index += 1
            continue
        }
        let kind = status & 0xF0
        let length = (kind == 0xC0 || kind == 0xD0) ? 2 : 3
        guard index + length <= bytes.count else { break }
        result.append(Array(bytes[index..<(index + length)]))
        index += length
    }
    return result
}
