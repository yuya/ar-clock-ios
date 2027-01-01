# AR Clock for iOS

Web アプリ [yuya/ar-clock](https://github.com/yuya/ar-clock) を「元のコード」として扱い、取り込み → iOS アプリのビルドまでを一続きで行うためのリポジトリです。

## しくみ

```
ar-clock（Web・元のコード）
   │  scripts/sync-web.sh が指定した版を Web/ に取り込む
   ▼
ar-clock-ios
   ├─ Web/        取り込んだ Web 一式（コミットしない）
   ├─ App/        ネイティブの殻（Swift）
   ├─ Fonts/      アプリに同梱する書体とライセンス文（使う字・使う文字の組だけに絞って約0.8MB。取り込み時に Web/fonts へ写し、Google Fonts の読み込みと差し替える。Web に新しい日本語の字が増えたら取り込みが止まるので `python3 scripts/update-fonts.py --reuse` で絞り直す）
   ├─ project.yml Xcode プロジェクトの定義（XcodeGen で毎回生成）
   └─ .github/workflows/build.yml  取り込み → 生成 → ビルド
```

- **App/WebScreen.swift** … WKWebView を全画面で出す。カメラの許可は iOS の確認1回に任せる
- **App/AppSchemeHandler.swift** … 同梱した Web を `arclock://app/…` として配る（動画の途中読みに対応）
- **App/LocationBridge.swift** … Web 側の現在地取得を、アプリの位置情報に差し替える
- **App/ARClockApp.swift** … 消音スイッチでも鳴るようにし、画面を消さない
- **App/PiPClock.swift** … 小窓（PiP）の時計。Web の「パネル」と同じ時計（時間帯の色、毎秒パネルが Web と同じく左右上下から差し込む）をアプリ側で描いて流す
- **App/ClipSaver.swift** … ショートクリップの保存。Web から受け取ったクリップを一時ファイルにして共有シートを出す（「ビデオを保存」で写真へ）
- **App/TiltBridge.swift** … 端末の傾きを Web の雫に伝える（ガラスの雫が傾けた方へ流れる）
- **App/DefogAlarm.swift** … 曇りが晴れていく目覚まし（夜は曇り、起きる30分前から晴れ、時刻に鈴の音と通知）
- **App/AppSettingsBridge.swift** … アプリだけの設定（小窓・傾き・目覚まし・ウィジェット）を、Web の設定パネルの「アプリ」タブに渡す
- **Shared/PanelStyle.swift** … Web のパネルと同じ時間帯の色と字（Archivo 800。Shared/Fonts に同梱）
- **Widget/** … ホーム画面とスタンバイの、パネルの時計（WidgetKit。1分ごとに色地⇄白地が入れ替わる）
- **scripts/patch-web.py** … 取り込んだ Web に、アプリだけで使う差し込み口（雫の向きを変える1行）を足す。Web のリポジトリは変えない

## ビルド

GitHub Actions（`Build`）が次のときに走り、シミュレータ用のアプリ（`ARClock-simulator.zip`）を成果物として残します。

- このリポジトリの `main` に push したとき
- 手動実行（取り込む ar-clock の版を指定できる）
- 1日1回（最新の Web で作り直す）
- ar-clock 側からの合図（`repository_dispatch` の `web-updated`。下記）

手元の Mac でビルドする場合：

```sh
brew install xcodegen
scripts/sync-web.sh        # Web を取り込む
xcodegen generate          # ARClock.xcodeproj を作る
open ARClock.xcodeproj
```

2回目からは、これ1つで「pull → Web の取り込み → プロジェクト生成」までやります（`--open` で Xcode も開く）：

```sh
scripts/update.sh --open
```

### ar-clock の更新と同時にビルドしたいとき（任意）

ar-clock 側に、push のたびにこのリポジトリへ合図を送るワークフローを置きます。別リポジトリを動かすには個人アクセストークンが必要なので、未設定です。設定しなくても1日1回は最新で作り直されます。

## 段階

1. **殻＋許可まわり＋自動ビルド**（済）
2. **設定画面**（済） … Web の設定パネル（歯車・タブ・サムネイル）をアプリでもそのまま使う。アプリだけの設定は、その「アプリ」タブに出す（二重に作らない）
3. **描画と音の置き換え**（未着手。シェーダを Metal に機械変換して通るかの確認だけ CI で回している） … WebGL のシェーダ → Metal、Web Audio の音 → AVAudioEngine。Web と同じ見た目・音になるかを比べながら、部品ごとに差し替える

## まだやっていないこと

- 実機・TestFlight 向けのビルド（Apple Developer Program の登録と、署名用の証明書を GitHub のシークレットに登録する必要があります）
- 実機での動作確認
