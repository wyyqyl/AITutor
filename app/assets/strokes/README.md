# Chinese stroke data

The local learning build takes Hong Kong outlines and stroke sequences from the entries marked `EDB` and `Edb.R` in Chinese Worksheet’s provenance table. These include 望 and 亮 and originate in the Hong Kong Education Bureau’s primary learning stroke animations. Credit for the original materials belongs to EDB. The worksheet project’s MIT notice is included here. [Chinese Worksheet and glyph provenance](https://github.com/forumdata-collab/chinese-worksheet/blob/449c9c3b2f8b5a9b0e300836a6ec8b064ba9448b/data/glyph_sources.json) · [EDB learning materials](https://www.edbchinese.hk/lexlist_ch/) · [EDB copyright notice](https://www.edb.gov.hk/en/important-notices/index.html)

Hanzi Writer Data 2.0.1 provides the fallback outlines, with the worksheet’s order table applied where the stroke counts match. Unicode 17.0 Unihan supplies radicals, fallback stroke totals, pinyin and Jyutping. The Arphic and Unicode notices are included here. [Hanzi Writer Data](https://github.com/chanind/hanzi-writer-data/tree/v2.0.1) · [Unihan](https://www.unicode.org/reports/tr38/)

The file starts with a big-endian unsigned 32-bit block count, then one `(block number, byte offset, byte length)` entry per block. Each entry points to gzip-compressed JSON. Flutter reads the asset on the first character lookup and decodes individual blocks on demand.

## Related words

`readings.json.gz` is a local index of the same primary readings and first related word for each character. Tutor uses it to suggest similar sounds before opening a stroke block. Rebuild just the index from the bundled data with `python -c "from scripts.build_dictation_assets import build_readings, OUTPUT; build_readings(OUTPUT)"`.

The `_words` index contains up to six two-to-four-character Traditional examples per character. AI Tutor extracts the word forms from HSK levels 1–6 and uses the dataset’s frequency ranking to place familiar words first. It includes words such as 必須、下雨 and 我們. The bundle includes the vocabulary project’s license and credits its upstream sources. [Complete HSK Vocabulary](https://github.com/drkameleon/complete-hsk-vocabulary/tree/7ac65bf1a6387d35f1ade478906172a19311c7f9) · [CC-CEDICT](https://www.mdbg.net/chinese/dictionary?page=cc-cedict) · [Vocabulary license](Vocabulary-MIT.txt)

## Pronunciation recordings

- `cmn.zip` includes 1,286 Mandarin syllables from Davin Fifield's Unlicense collection. AI Tutor converted the recordings to mono MP3 and indexed them by the displayed pinyin. [Source recordings and license](https://github.com/davinfifield/mp3-chinese-pinyin-sound/tree/aa25ecce7b7fb02757b2c2b8e3c01aa975812edc)
- The same archive includes 10 supplemental clips recorded by Chen Wang 王琛, © 2013 Wang Chen, Hugo Lopez and Nicolas Vion. AI Tutor renamed the files and kept the audio unchanged under CC BY-SA 3.0. [Source recordings](https://github.com/hugolpz/audio-cmn/tree/f759a0f18f27690742957619e1248ed91e9b3f2c) · [License](https://creativecommons.org/licenses/by-sa/3.0/)
- `yue.zip` includes 1,756 Cantonese syllables recorded by 粵音資料集叢, speaker kt. AI Tutor selected the readings used by Unihan, converted them from Opus to MP3 and indexed them by Jyutping. The recordings remain under CC BY-SA 4.0. [Source recordings](https://github.com/jyutnet/jyutnet-cantonese-syllables/tree/4f4204b03a3694cb4451ffeda064bc1e6c71629f) · [License](https://creativecommons.org/licenses/by-sa/4.0/)

Each archive loads on first use. The player looks up the exact displayed reading. It reports unavailable audio for a reading with no matching clip.

## Build and update

Run both commands from the repository root. Regeneration requires Python 3.10 or later and FFmpeg with libmp3lame. Pass `--ffmpeg /path/to/ffmpeg` if FFmpeg is outside your PATH.

```text
python scripts/build_dictation_assets.py --check-updates
python scripts/build_dictation_assets.py
```

1. Review any newer GitHub revision and its license using the comparison link printed by `--check-updates`. Check the Hanzi Writer and Unicode release pages separately for newer versioned downloads. [Hanzi Writer releases](https://github.com/chanind/hanzi-writer-data/releases) · [Unicode releases](https://www.unicode.org/versions/)
2. In [dictation_sources.json](../../../scripts/dictation_sources.json), update the approved full commit or release URL and the SHA-256 of each changed input. The `files` entries pin individual bytes from `raw.githubusercontent.com/<repo>/<revision>/<path>`. A Git source’s top-level `sha256` pins its ZIP from `codeload.github.com/<repo>/zip/<revision>`. Use `Get-FileHash -Algorithm SHA256` on Windows or `sha256sum` on Linux. Review the new files before accepting their hashes.
3. Regenerate the assets, check the printed stroke and recording coverage, and run the targeted Flutter dictation tests. Use `--output <directory>` to build a candidate in a separate directory. Commit the manifest, regenerated files and any updated attribution together.
