# midi-transposer

KORG microKEY Air などのMIDIキーボードを、弾きながら移調するMacアプリです(macOS 12以降)。

## 使い方

1. [Releases](../../releases/latest) から `MIDI-Transposer.zip` を落として開く
2. 初回は警告が出るので、「システム設定」→「プライバシーとセキュリティ」→「このまま開く」
3. DAWのMIDI入力で「MIDI Transposer」だけをオンにし、元のキーボードはオフにする(両方オンだと二重に鳴ります)

| modホイール | 操作 | 動き |
|---|---|---|
| 0 | 全部 | いつも通り弾ける |
| 上げる | ピッチベンドを上/下に弾く | +1 / −1 半音 |
| 上げる | 鍵盤を押す | その音をキーにする(D=+2、A=−3、F#=+6 など。音は鳴らない) |

ショートカット: `Control+Option+↑` / `↓` で±1、`Control+Option+0` で0に戻す。

modホイールの信号はDAWに送りません。範囲は±12半音で、起動時は0です。

## ビルド

mainに入れると、GitHub Actionsが自動でビルドしてReleasesに出します。手元で作るときは `./build.sh`。
