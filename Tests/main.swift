// 移調ロジックのテスト。swiftc Sources/Engine.swift Tests/main.swift で動く。

var failures = 0

func check(_ actual: [[UInt8]], _ expected: [[UInt8]], _ name: String) {
    if actual == expected { return }
    failures += 1
    print("NG \(name): \(actual) != \(expected)")
}

func check(_ actual: Int, _ expected: Int, _ name: String) {
    if actual == expected { return }
    failures += 1
    print("NG \(name): \(actual) != \(expected)")
}

func on(_ n: UInt8, _ v: UInt8 = 100) -> [UInt8] { [0x90, n, v] }
func off(_ n: UInt8) -> [UInt8] { [0x80, n, 0] }
func mod(_ v: UInt8) -> [UInt8] { [0xB0, 1, v] }
func bend(_ v: Int) -> [UInt8] { [0xE0, UInt8(v & 127), UInt8(v >> 7)] }

do {
    var e = TransposeEngine()
    check(e.process(on(60)), [on(60)], "移調なし")
    check(e.process(off(60)), [off(60)], "移調なし 離す")
    check(e.process(bend(12000)), [bend(12000)], "演奏中のベンドは通す")
    check(e.process(bend(8192)), [bend(8192)], "ベンド戻り")
    check(e.process([0xB0, 64, 127]), [[0xB0, 64, 127]], "サステインは通す")
    check(e.process([0xD0, 50]), [[0xD0, 50]], "アフタータッチは通す")
}

do { // ベンドで移調
    var e = TransposeEngine()
    check(e.process(mod(100)), [], "modは送らない")
    for v in [9000, 12000, 16383, 13000, 9000, 8192] { check(e.process(bend(v)), [], "設定中のベンドは送らない") }
    check(e.transpose, 1, "上に1回で+1")
    for v in [16383, 11000, 13000, 16383, 8192] { _ = e.process(bend(v)) }
    check(e.transpose, 2, "倒したまま揺れても1回だけ")
    for _ in 0..<3 { _ = e.process(bend(0)); _ = e.process(bend(8192)) }
    check(e.transpose, -1, "下に3回")
    for _ in 0..<30 { _ = e.process(bend(0)); _ = e.process(bend(8192)) }
    check(e.transpose, -12, "下限")
    _ = e.process(mod(0))
    check(e.process(on(60)), [on(48)], "設定後の音")
}

do { // 軽い操作でも反応する
    var e = TransposeEngine()
    _ = e.process(mod(127))
    for _ in 0..<3 { _ = e.process(bend(8192 + 1700)); _ = e.process(bend(8192 + 700)) }
    check(e.transpose, 3, "2割倒して少し戻すだけで1回")
    for v in [8300, 8000, 8500, 7700, 8192] { _ = e.process(bend(v)) }
    check(e.transpose, 3, "真ん中付近の揺れは数えない")
}

do { // 設定中も鍵盤は鳴り、移調は変わらない
    var e = TransposeEngine()
    _ = e.process(mod(127))
    _ = e.process(bend(16383))
    _ = e.process(bend(8192))
    check(e.process(on(62)), [on(63)], "設定中も移調した音が鳴る")
    check(e.process(off(62)), [off(63)], "設定中に離すと止まる")
    check(e.transpose, 1, "鍵盤では移調が変わらない")
}

do { // 音が鳴りっぱなしにならないか
    var e = TransposeEngine()
    _ = e.process(on(60))
    e.setTranspose(5)
    check(e.process(off(60)), [off(60)], "押したまま移調しても元の音が止まる")
    _ = e.process(on(60))
    _ = e.process(mod(50))
    check(e.process(off(60)), [off(65)], "設定モード中に離しても止まる")
    _ = e.process(mod(0))

    e.setTranspose(0)
    _ = e.process(on(62))
    e.setTranspose(2)
    check(e.process(on(60)), [on(62)], "別の鍵盤から同じ音")
    check(e.process(off(62)), [], "片方が残っている間は止めない")
    check(e.process([0x90, 60, 0]), [off(62)], "ベロシティ0でも止まる")
}

do { // ベンドの切り替わり目
    var e = TransposeEngine()
    _ = e.process(bend(14000))
    check(e.process(mod(50)), [bend(8192)], "曲げたまま設定に入るとDAW側は戻す")
    _ = e.process(bend(16000))
    check(e.transpose, 0, "倒したまま入った分は数えない")
    _ = e.process(bend(8192))
    _ = e.process(bend(16000))
    check(e.transpose, 1, "戻してからは数える")
    _ = e.process(mod(0))
    check(e.process(bend(15000)), [], "倒したまま抜けたら戻るまで送らない")
    check(e.process(bend(8192)), [bend(8192)], "戻ったら再開")
    check(e.process(bend(15000)), [bend(15000)], "再開後は通る")
}

do { // 範囲外とホイールの揺れ
    var e = TransposeEngine()
    e.setTranspose(12)
    check(e.process(on(120)), [], "範囲外は鳴らさない")
    check(e.process(off(120)), [], "範囲外を離す")
    for v: UInt8 in [1, 0, 2, 1, 0] { _ = e.process(mod(v)) }
    check(e.isSetting ? 1 : 0, 0, "0付近の揺れでは切り替わらない")
}

check(splitMessages([0x90, 60, 1, 0xF8, 0xC0, 5, 0xF0, 1, 2, 0xF7, 0x80, 60, 0]),
      [[0x90, 60, 1], [0xC0, 5], [0x80, 60, 0]], "分割")

if failures > 0 { fatalError("\(failures)件失敗") }
print("テストはすべて成功")
