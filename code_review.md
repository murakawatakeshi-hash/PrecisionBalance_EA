# PrecisionBalance_EA v10.03 code check (user-provided snippet)

このレビューは、ユーザー提供のMQL4 build600以降向けコード断片を読んで確認した結果です。

## 重要度: 高
- **`UpdateBELMissingTracking()` が同名で2回定義されています。**
  - 1つ目は `IsBELActive()` / `HasBELPending()` を参照し、`SaveBEPersistent()` を呼ぶ実装です。
  - 2つ目は「簡略化版」として `SaveBEPersistent()` を呼ばない実装です。
  - MQL4では同名関数の多重定義はコンパイルエラーになります。どちらか1つに統合が必要です。

- **`g_belMissingSince` が宣言されていません。**
  - `SaveBEPersistent()` / `RestoreBEPersistent()` / `ResetBEState()` / `UpdateBELMissingTracking()` などで参照していますが、グローバル宣言がありません。
  - これもコンパイルエラーにつながるため、`datetime g_belMissingSince = 0;` のように宣言が必要です。

## 重要度: 中
- **`PB_BE_HIT_NETPIPS_EPS` が二重定義されています。**
  - 冒頭で `const double PB_BE_HIT_NETPIPS_EPS = 1.0;` と定義済みです。
  - 後半の「未決の既定値」セクションでも同名の `const double PB_BE_HIT_NETPIPS_EPS = 1.0;` が再定義されています。
  - 同名constの再定義はコンパイルエラーになります。片方だけ残してください。

- **`UpdateBELMissingTracking()` の呼び出し回数が多く、処理コストが高くなりうる設計です。**
  - `OnTick()` 内で複数分岐において重複して呼ばれており、条件分岐の整理で呼び出しを1回に集約できます。

## 重要度: 低
- **`LogV()` は静音化目的で導入されていますが、`Log()` 直呼びの箇所が多く一貫性が取りづらいです。**
  - 重要ログは `Log()` に、詳細ログは `LogV()` に統一すると可読性が上がります。

## 推奨修正（要点）
1. `g_belMissingSince` のグローバル宣言を追加する。
2. `UpdateBELMissingTracking()` を1つに統合し、要件に沿った実装だけ残す。
3. `PB_BE_HIT_NETPIPS_EPS` の重複定義を削除する。

## 補足
- レビュー対象の断片をEA本体へ反映する場合、差し替え後に重複定義（関数/const）が残っていないか再確認してください。
