# 波庭のレビューガイド

波庭は、手元の Mac が接続している Wi-Fi の変化を観察し、光の粒で楽しむ実験的なアプリです。Mac の公開 API で観測できる範囲を大切にしています。追加機器や周辺ネットワークのスキャンなしで、気づきやすい表現と測定の信頼性をどこまで両立できるかが主な関心です。

## コードの読み順

| 処理 | 主なファイル | 確認するところ |
| --- | --- | --- |
| 読み取り | [Monitor.swift](../Sources/NamiNiwa/Monitor.swift)・[Traffic.swift](../Sources/NamiNiwa/Traffic.swift) | 接続中の Wi-Fi の値、送受信カウンター、欠測、デモとの切り替え |
| 時系列と比較 | [Observation.swift](../Sources/GardenCore/Observation.swift)・[Analysis.swift](../Sources/GardenCore/Analysis.swift) | 直近 2 分の履歴、印の前後比較、時間窓、24 秒の実験 |
| 数値の表示 | [Dashboard.swift](../Sources/NamiNiwa/Dashboard.swift)・[Lab.swift](../Sources/NamiNiwa/Lab.swift) | 単位、表示時刻、実験結果の解釈 |
| 描画 | [NamiNiwaApp.swift](../Sources/NamiNiwa/NamiNiwaApp.swift)・[GardenView.swift](../Sources/NamiNiwa/Light/GardenView.swift)・[Shader.swift](../Sources/NamiNiwa/Light/Shader.swift) | 測定値から波の位置、強さ、広がり、明るさへの変換 |
| 検証 | [GardenCoreTests](../Tests/GardenCoreTests) | 合成データによる計算の検証。実際の人の動きと電波の因果関係は未検証 |

## 意見を聞きたい点

1. 約 4 Hz の読み出しで同じ整数値が続くとき、直近 2 秒とその前 20 秒の標準偏差や平均差は、どんな条件で誤解を招くか。欠測や不規則な間隔も含めて検討してください。
2. 静止 10 秒、準備 4 秒、歩行 10 秒の試行で、時間経過や通信量による変動を切り分けるにはどのような対照実験が必要か。具体的な検証方法を提案してください。
3. 粒子の位置や広がりは変化の種類や大きさに対応する演出です。実際の方向、距離、人物の検出と誤解されにくくする改善点はあるか。
4. 長時間の Metal 描画と読み取りの負荷、スリープ復帰、接続変更、画面の一時停止で気になる点はあるか。

指摘には関連するファイルと関数、起こり得る影響、再現方法を添えてください。観測できたことと仮説を分け、改善案は効果が大きい順にお願いします。

## 検証方法

Swift 6 と macOS がある場合、ルートで `swift test` と `Scripts/build.sh app` を実行できます。テストは合成データを使用します。実測データの提供は不要です。macOS がない環境では静的レビューのみであることを明記してください。ビルドとテストはローカルで行い、GitHub Actions は使用しません。
