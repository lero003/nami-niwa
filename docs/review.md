# 波庭のレビューガイド

「クラゲを眺める代わりに、Wi-Fiの電波を眺めよう。」が波庭のコンセプトです。まずは「つながり」を全画面で眺めてみてください。ゆったりとした光の流れの中で、Wi-Fi の小さな変化が自然に目に留まるか、感想を聞かせてください。

## コードの読み順

| 処理 | 主なファイル | 確認するところ |
| --- | --- | --- |
| つながり | [Connections.swift](../Sources/GardenCore/Connections.swift)・[ConnectionShader.swift](../Sources/NamiNiwa/Light/ConnectionShader.swift)・[ConnectionLabels.swift](../Sources/NamiNiwa/ConnectionLabels.swift) | 接続先と周辺記録の区別、受信で変わる帯の幅、揺れの余韻、ノイズで立つ波の区別、匿名の記録が端末と誤解されないか、視点を動かしたときの位置とラベル |
| 操作と接続変更 | [ViewingMode.swift](../Sources/NamiNiwa/ViewingMode.swift)・[LinkEvents.swift](../Sources/NamiNiwa/LinkEvents.swift)・[アプリのテスト](../Tests/NamiNiwaTests) | 全画面遷移、シート、接続変更の通知が得られない場合の挙動 |
| 読み取り | [Radio.swift](../Sources/NamiNiwa/Radio.swift)・[Monitor.swift](../Sources/NamiNiwa/Monitor.swift)・[Traffic.swift](../Sources/NamiNiwa/Traffic.swift) | 接続中の Wi-Fi の値、64 ビットカウンター、欠測、デモとの切り替え |
| 星環 | [BandField.swift](../Sources/GardenCore/BandField.swift)・[BandLegend.swift](../Sources/NamiNiwa/BandLegend.swift) | 周辺記録と接続中の値の区別、未観測帯域の除外、識別子を読まないこと |
| 時系列と比較 | [Observation.swift](../Sources/GardenCore/Observation.swift)・[Analysis.swift](../Sources/GardenCore/Analysis.swift) | 直近 2 分の履歴、印の前後比較、時間窓、24 秒の実験 |
| 通信と実験 | [Network.swift](../Sources/GardenCore/Network.swift)・[Experiment.swift](../Sources/GardenCore/Experiment.swift) | カウンターの差分、欠測推定、試行順序、通信の演出 |
| 長期履歴 | [Timeline.swift](../Sources/GardenCore/Timeline.swift)・[TimelinePanel.swift](../Sources/NamiNiwa/TimelinePanel.swift) | 1 秒集計と印、欠測の扱い、30 分の上限 |
| 2 地点 | [SiteTrace.swift](../Sources/GardenCore/SiteTrace.swift)・[SiteComparison.swift](../Sources/GardenCore/SiteComparison.swift)・[比較画面](../Sources/NamiNiwa/Sites) | 生 CSV の検証、印の時刻差、1 秒区間の欠測、共通の基準区間、比較 CSV |
| 数値の表示 | [Dashboard.swift](../Sources/NamiNiwa/Dashboard.swift)・[Lab.swift](../Sources/NamiNiwa/Lab.swift) | 単位、表示時刻、実験結果の解釈 |
| 描画 | [NamiNiwaApp.swift](../Sources/NamiNiwa/NamiNiwaApp.swift)・[GardenView.swift](../Sources/NamiNiwa/Light/GardenView.swift)・[Shader.swift](../Sources/NamiNiwa/Light/Shader.swift) | 測定値から波の位置、強さ、広がり、明るさへの変換 |
| 検証 | [GardenCoreTests](../Tests/GardenCoreTests) | 合成データによる計算の検証。実際の人の動きと電波の因果関係は未検証 |

## 意見を聞きたい点

1. 1・4・10・20 Hz の読み出しで同じ整数値が続くとき、直近 2 秒とその前 20 秒の標準偏差や平均差は、どんな条件で誤解を招くか。欠測や不規則な間隔も含めて検討してください。
2. 静止のみ、静止から歩行、歩行から静止の試行で、時間経過や通信量による変動を切り分けるにはどのような対照実験が必要か。具体的な検証方法を提案してください。
3. 粒子の位置や広がりは変化の種類や大きさに対応する演出です。実際の方向、距離、人物の検出と誤解されにくくする改善点はあるか。
4. 長時間の Metal 描画と読み取りの負荷、スリープ復帰、接続変更、画面の一時停止で気になる点はあるか。
5. 2 地点の記録で読み出し間隔や時計のずれが異なるとき、共通の印と最初の連続 10 秒を基準にした比較にはどんな誤差があるか。

指摘には関連するファイルと関数、起こり得る影響、再現方法を添えてください。観測できたことと仮説を分け、改善案は効果が大きい順にお願いします。

## 検証方法

Swift 6 と macOS がある場合、ルートで `swift test` と `Scripts/build.sh app` を実行できます。テストは合成データを使用します。実測データの提供は不要です。macOS がない環境では静的レビューのみであることを明記してください。ビルドとテストはローカルで行い、GitHub Actions は使用しません。
