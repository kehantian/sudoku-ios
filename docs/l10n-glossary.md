# Localization glossary

Terms and rules for every translated text of the app: the five languages being added (ja, ko, es, fr, de) and all
later keys. zh-Hans is the source; the texts live in `App/Localization/*.xcstrings` and are maintained with
`scripts/l10n.py`. Change a term here first, then in the catalog.

## Decisions (KT)

- **Japanese app name: ナンプレ**, not 数独. Use it for the icon name, the Home title, the quick actions and in sentences.
- **Privacy and support links** of ja, ko, es, fr and de open the English pages for now.
- **Approval of a new language:** every text is imported as `needs_review`; then `l10n.py check`, an independent
  back-translation review and a look at the screenshots; then KT approves the whole language at once with
  `l10n.py approve --lang <code>`.
- One Spanish for Spain and Latin America: use words that work in both. No regional variants of any language.

## Terms

| zh-Hans | zh-Hant | en | ja | ko | es | fr | de |
|---|---|---|---|---|---|---|---|
| 数独 (app name) | 數獨 | Sudoku | ナンプレ | 스도쿠 | Sudoku | Sudoku | Sudoku |
| 经典 | 經典 | Classic | クラシック | 클래식 | Clásico | Classique | Klassisch |
| 杀手 | 殺手 | Killer | キラー | 킬러 | Killer | Killer | Killer |
| 雷区 | 雷區 ¹ | Minefield ¹ | 地雷 | 지뢰 | Minas | Mines | Minen |
| 简单 | 簡單 | Easy | 初級 | 쉬움 | Fácil | Facile | Einfach |
| 中等 | 中等 | Medium | 中級 | 보통 | Medio | Moyen | Mittel |
| 困难 | 困難 | Hard | 上級 | 어려움 | Difícil | Difficile | Schwer |
| 专家 | 專家 | Expert | 達人 | 전문가 | Experto | Expert | Experte |
| 自定义 | 自訂 | Custom | カスタム | 사용자 설정 | Personalizado | Personnalisé | Individuell |
| 笼子 | 籠子 | cage | ケージ | 케이지 | jaula | cage | Käfig |
| 行 | **列** | row | 行 | 행 | fila | ligne | Zeile |
| 列 | **行** | column | 列 | 열 | columna | colonne | Spalte |
| 宫 | 宮 | box | ブロック | 블록 | caja | région | Block |
| 格 | 格 | cell | ² | 칸 | celda | case | Zelle |

¹ Still `needs_review` in the catalog (M10).
² Not decided; choose it in the Japanese slice (S7) and record it here.

zh-Hant swaps 行 and 列 (Taiwan usage). Japanese does not: translate from zh-Hans, never from zh-Hant.

## Plurals and placeholders

| Languages | Forms | Notes |
|---|---|---|
| en, de, es | `one`, `other` | |
| fr | `one`, `other` | `one` also covers 0, so it must show the number (`%arg`, `%lld`), never a fixed "1" |
| ja, ko, zh-Hans, zh-Hant | none | plain text; ja and ko must not use plural entries at all |

- Avoid a plural where a label does the job: `Restantes: %lld`.
- Placeholders are only `%lld` (number) and `%@` (text), numbered when there are several (`%1$@`, `%2$lld`). They can
  change order, but every one must stay. A literal percent sign is `%%`.
- Example, the `cells` part of `explain.pair`:

| | one | other |
|---|---|---|
| de | `%arg weiteren Zelle` | `%arg weiteren Zellen` |
| es | `%arg celda más` | `%arg celdas más` |
| fr | `%arg autre case` | `%arg autres cases` |

In a table for `l10n.py import` a plural takes one line per form. With one number, the cell is only those lines. With
several arguments, the sentence comes first and names the part that changes; keep the part names of the English text:

```
[one] %lld Schritt
[other] %lld Schritte
```

```
… %#@cells@ …
[cells one] %arg weiteren Zelle
[cells other] %arg weiteren Zellen
```

## Grammar

**French**
- `la ligne`, `la colonne`, `la région`: all feminine, and the fragment carries its own article; several:
  `les lignes 1 et 2`, a range `les lignes 1 à 3`.
- Do not put `à` or `de` before a plural fragment (it would have to become `aux` / `des`), nor before
  `mine.explain.clue`, which is masculine (`le 2 en ligne 3, colonne 3`): make it the subject (`… demande encore`).
- A cell has no article: `ligne 3, colonne 5`. It goes after `en`, `Case`, `la case` or a colon, or in parentheses.
- `list.or.*` uses `ni` once: `Aucun n’a 1 ni 3`, `4, 8 ni 9`; it also fits a single digit.
- A no-break space (U+00A0) goes before `:` `;` `!` `?` `%` and inside `« »`, and between a number and `milliards`.
  Digits are grouped with U+202F, as the system does for `%lld`. The apostrophe is `’`.
- 0 and 1 take the singular (`0 carte`, `1 carte`). No `que` or `de` that would need an elision before a number:
  `il y a seulement %lld façon`, not `il n’y a que …`.
- Digits go `dans les 3 cases`, never `des 3 cases`: `éliminez 4 des 3 cases` reads as a number of cells. No number
  after a comma that follows a unit or a number: `Dans la ligne 3, les chiffres 2 et 5`, `8 cases dans la colonne 1,
  une dehors`.
- Cages by their sums: `cages de sommes 14, 9 et 15`, because `cages de 14` reads as a size. A cell never equals a cell
  or a surplus; its value does: `la case dehors a la même valeur que …`.
- The digit a cage must hold is `le 1 de la cage`; `éliminez-y le 1` then means the unit named just before.
- A list of cells after a label takes a plural label, also for one cell: `Mines : …`, `cases sûres : …`.
- A digit is masculine: `le 7`, `placez-le ici`. A sum of digits is `8 en chiffres placés`, not `8 déjà placés`.
- `vous` and the imperative (`Éliminez …`, `Touchez …`); buttons are infinitives (`Partager`, `Rejouer`).
- Words: 提示 (hint) `indice`, 提示数 / 已知数 (givens) `chiffres donnés`, 线索数 (minefield) `cases chiffrées`, 划掉
  `éliminer`, 填 `placer`, 候选 `candidat`, 棋盘 and 题 `grille`, 一局 `partie`, 关卡 `niveau`, 连胜 `série`, 未定
  `indéterminée`, 安全 `sûre`, 跳过 `passer` (button) and `ignorée` (result), 周围 `le voisinage`, 答案 (of a puzzle)
  `solution`, 存储 (image) `enregistrer`, 45 法则 `règle des 45` (`Règle 45 (…)` in the titles of its variants, 20
  characters at most).

**Spanish**
- `la fila`, `la columna`, `la caja`: all feminine.
- `list.or.*` uses `ni`, which avoids the change of `o` to `u` (`7 u 8`).

**German**
- `Zeile 3`, `Spalte 7`, `Block 5`, without an article; several: `Zeilen 3 und 5`, `Spalten 2 und 7`, `Blöcke 1 und 4`.
- A fragment that can hold `Blöcke …`, `diese 4 Zellen` or `die Umgebung von …` only fits the nominative or the
  accusative: never put it after a preposition with the dative (`in`, `von`), rebuild the sentence.
- A digit is feminine: `die 7`, `sie steht schon in …`. A cage of 4 cells is a `4er-Käfig` (`%1$llder-Käfig`).
- No number after a comma that follows a number: `(Summe 26), schon 7`, not `Summe 26, 7 gesetzt` (it reads 26,7).
- `dort` and `der Rest` only when one thing can be meant; else name the cell or the group again.
- `du` and the imperative (`Streiche …`, `Tippe auf …`).
- Words: 提示 (hint) `Tipp`, 提示数 / 已知数 (givens) `Vorgaben`, 线索数 (minefield) `Hinweise`, 划掉 `streichen` /
  `entfallen`, 候选 `Kandidat`, 棋盘 `Gitter`, 未定 `ungeklärt`, 连胜 `Serie`, 关卡 `Level`,
  存储 (image) `sichern`.

**Korean**
- 행, 열, 블록 and 칸 all end in a consonant, so the particle after them is fixed (이, 을, 은, 과). The exception is
  (으)로: 행으로, 블록으로, 칸으로, but 열로.
- Never put a particle directly after a number: its form depends on how the number is read.

**Japanese**
- Sentences end in です / ます.

### Texts built from fragments

Most sentences are one key, so word order is free. These keys are inserted into, or joined with, other texts:

| Keys | Rule |
|---|---|
| `explain.house.*`, `explain.cells.*`, `mine.explain.family.*` | Articles, gender and case as above; read each fragment inside every sentence that uses it |
| `explain.cageClash.kind.*` | The demonstrative belongs to the fragment (German `derselben Zeile`, but `demselben Block`) |
| `explain.region.this.*` | German: a whole phrase, `in dieser Zeile`, that fits all three kinds of sentence |
| `explain.trial.fail.*`, `mine.explain.trial.tooMany`, `mine.explain.trial.tooFew` | German: the verb comes first (`hat %@ …`), after `Dann` or `Nach … Schritten` |
| `explain.cage.lead*`, `explain.enum.lead`, `explain.cage.why.*`, `explain.sums.count` | Joined by their leading or trailing spaces: no double space, no stray space before punctuation in the result |
| Any sentence | Start it with a capital letter of its own, not with a fragment: the app capitalizes only `explain.goal` and the Minefield explanations, and there only a–z |

## Dates and numbers

| | `history.date.monthDay` | `history.date.yearMonthDay` ³ |
|---|---|---|
| ja | `M月d日` | `y年M月d日` |
| ko | `M월 d일` | `y년 M월 d일` |
| es, fr | `d MMM` | `d MMM y` |
| de | `d. MMM` | `d. MMM y` |

³ Follows from the month-day pattern; check the output on a device in each language's slice.

Large numbers are converted, not translated word by word. 1.2 万亿 (`lesson.count.card.3`, 1.2 × 10¹²):

| ja | ko | es | fr | de |
|---|---|---|---|---|
| 1.2兆 | 1.2조 | 1,2 billones | 1 200 milliards | 1,2 Billionen |

An English *billion* (10⁹) is `Milliarde` in German, `milliard` in French and `mil millones` in Spanish. French stays
with `milliards` above that too: 67 万亿亿 (6.7 × 10²¹) is `6 700 milliards de milliards`, because `trilliard` is hardly
known. de, es and fr write a decimal comma; never copy `1,296` from the English text, it would read as 1.296.

## What the check enforces

`scripts/l10n.py check` fails when

- a key lacks a language of `scripts/l10n-languages.txt`, or its placeholders differ from the Swift call;
- the plural forms do not follow the table above;
- en, de, es or fr contains any Chinese, Japanese or Korean character, full-width punctuation included;
- ko contains Han characters;
- ja contains a Han character outside JIS X 0208 (plus the four jōyō kanji 塡 剝 頰 𠮟).

The Japanese check finds about three quarters of the texts left in Chinese. The rest use only characters that Japanese
shares (经典 is caught, 中等 is not), so the review must look for them. Terms, grammar and length are not checked either.

## Adding texts

```sh
scripts/l10n.py add-language de                        # a new language; `check` fails until every text is there
scripts/l10n.py table --csv de.csv --lang en,de        # key, zh-Hans, en, de, note: fill in the de column
scripts/l10n.py import de.csv                          # changed texts become needs_review, equal ones are left alone
scripts/l10n.py check
scripts/l10n.py approve --lang de                      # only after KT's approval
scripts/l10n.py check --release --lang de
```

- Commit a new language together with all its texts.
- A new key needs its text in every listed language in the same commit.
