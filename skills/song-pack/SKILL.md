---
name: song-pack
description: "为 hello-godot 制作并接入新曲包。用户要求增加曲目、制作 ZIP 曲包、把 MIDI/简谱/EOP 变成音频和光点节奏、更新 songs/index.json、验证桌面或 Web 按需下载时使用。触发词：增加曲目、制作曲包、曲包格式、接新歌、MIDI 转曲包。"
---

# 曲包制作流程

用于给 hello-godot 增加一首新歌。目标产物是：

- `<id>.ogg`：程序合成的钢琴演奏音频，不使用原唱或原录音。
- `<id>.gd`：Godot 谱面事件表。
- `songs/<id>.zip`：包含 `manifest.json`、`audio.ogg`、`chart.json` 的曲包。
- `songs/index.json`：按播放顺序列出所有曲包。

`<id>` 使用小写英文或下划线，例如 `hotel`、`ruyuan`。

## 先确认版权

1. 不使用原唱、原伴奏或商业录音切片。
2. 优先使用公版谱、用户提供的谱、明确允许使用的 MIDI/简谱，或重新编配。
3. 即使音频是程序合成的，曲目的作曲、作词和编曲版权仍可能受保护。
4. 在 `CREDITS.md` 写明原作曲/作词/演唱者、谱面或 MIDI 来源、是否包含原录音，以及授权限制。
5. 在 `README.md` 的版权段落中把新歌加入受版权保护作品列表。

## 一、获得机器可读音符

优先顺序：

1. 用户提供的 MIDI、MusicXML、EOP/EOPN 或工程文件。
2. 可合法下载的 MIDI。
3. EOP/EOPN，必要时用临时目录中的转换器先转 MIDI。
4. 简谱或五线谱图片；只有找不到机器可读来源时才手工录入或识别。

来源经验（2024-12 验证）：

- **EveryonePiano 的 EOP 文件可直接下载**，即使页面显示 VIP 专属。在 `Music-<id>.html`
  页面源码中找 `/Music/down/<id>/00<id>/<标题>` 形式的隐藏链接（`display:none` 但有效），
  例如 `https://www.everyonepiano.cn/Music/down/14074/0014074/人世间-完整版`。
  返回 `application/force-download` 二进制即为 EOP。曲谱预览图也有规律：
  `pianomusic/015/00<id>/00<id>-j-b-<页>.png`（简谱）、`-w-b-`（五线谱）。
- EOP 转 MIDI 可用开源转换器（如 `mildannerofc/EOP2MID-Converter` 的 `eop_to_midi.py`，
  纯 Python 无依赖，curl 失败时改用 `gh api -H 'Accept: application/vnd.github.raw'`）。
  转换器末尾有 `input()` 暂停，EOFError 不影响已生成的文件。
  注意 EOP 2.01/3.01 丢失左右手信息，输出是单轨，需要按音高/声部规则重新分手。
- `hsdllcw/everyonepiano-music-database` 仓库收集了大量 EOP，可先搜是否已有目标曲目。
- **MidiShow 不可行**：下载要积分、播放器 AJAX 要登录，存储服务器数据用
  登录态 POST 派生的自定义 base64 字母表加密，不登录无法解码；不要再花时间尝试。
- 爱给网（aigei）有 IP 验证码拦截；MuseScore 有 Cloudflare 且下载要账号。

不要把临时转换器、下载器或谱面网页缓存提交进仓库。临时文件放在 `/tmp` 工作目录。

用 Python/mido 检查 MIDI，至少确认：

- 轨道数量、轨道名称、乐器和通道。
- PPQ/ticks_per_beat。
- tempo 是否恒定；如果有 tempo change，必须按 tempo map 换算秒。
- 每个轨道的音高范围、音符数量、开始和结束时间。
- 哪条轨道是右手旋律，哪条轨道是左手/伴奏。
- 是否有鼓、吉他、歌词轨等不适合直接钢琴化的内容。

如果源文件是完整乐队 MIDI，不要直接全部渲染。提取主旋律、低音和必要和声，整理成钢琴双声部。

## 二、整理成内部事件

内部渲染事件使用五元组：

```text
(time, hand, pitch, duration, gain)
```

含义：

- `time`：从曲子开头起算的秒数，不包含开场静音。
- `hand`：`0` 右手/主旋律，`1` 左手/伴奏。
- `pitch`：MIDI 音高 0–127。
- `duration`：音符实际持续秒数。
- `gain`：渲染音量权重。

整理规则：

- 右手主旋律是挑战判定目标，必须放在 `hand = 0`。
- 单轨钢琴 MIDI（如 EOP 转换结果）没有手的标记时，按声部分手：同一 onset 簇中
  达到音区阈值（如 ≥57）的最高音是旋律，其余全部进伴奏；簇最高音低于阈值时
  整簇都是伴奏（前奏/间奏 thus 没有误判的挑战音符）。参照 `build_renshijian.py`。
- 如果右手同时有和弦，主音高选最高音，其余音放入 ornament/chord 数组。
- 如果左手同时有和弦，主音高选最低音，其余音放入 ornament/chord 数组。
- 右手 gain 通常约 `0.9–1.0`，左手约 `0.5–0.65`，避免低音盖过旋律。
- 删除重叠造成的重复 note_on；同音连续触发要按先进先出配对 note_off。
- 不要过度量化真实演奏时间；只有谱面显示时值需要量化。

## 三、渲染钢琴音频

使用 Salamander Grand Piano 采样，许可证 CC BY 3.0，作者 Alexander Holm。常用镜像格式：

```text
https://tonejs.github.io/audio/salamander/C4.mp3
```

项目历史流程使用 `A1-A6`、`C2-C6`、`Ds2-Ds6`、`Fs2-Fs6` 这些稀疏采样，再按半音插值/变调到目标音高。渲染要点：

1. 单声道/立体声采样统一到 32 kHz 立体声即可。
2. 修剪采样头部空白。
3. 目标音高与最近采样的频率比为 `2 ** ((pitch - sample_pitch) / 12)`。
4. 用快速 attack、按住时间和指数释放生成包络。
5. 混音后加入轻量立体声回声/混响。
6. 用 `tanh` 或等效软限制避免削波。
7. ffmpeg 输出 Ogg Vorbis，质量 `q:a 6` 左右。

响度参考：已有曲目 mean volume 约 `-17 dB`。如果 max volume 接近 `0 dB`，降低总增益重新渲染。

## 四、生成 `<id>.gd` 谱面

谱面行格式：

```gdscript
[seconds, hand, midi_pitch, beats, ornaments]
```

示例：

```gdscript
[1.4, 0, 76, 0.25, []]
[1.4, 1, 45, 1.0, [52, 57]]
```

关键约定：

- 渲染器给开头加 `1.4` 秒静音；谱面 `seconds` 也必须加同样的 `1.4`。
- `hand = 0` 是主旋律和挑战目标；`hand = 1` 是伴奏。
- 同一 onset、同一只手的所有同时音合并成一行，不要分成多行。
- 右手主音高取最高音，左手主音高取最低音，其他音按升序放入 `ornaments`。
- 同一手部的 `seconds` 必须严格递增，否则 ZIP 校验会失败。
- `beats` 是四分音符拍数，只影响符头、符干和符梁显示，不影响音频节奏。
- 常用量化值：`.125, .25, .375, .5, .75, 1, 1.5, 2, 3, 4`。
- 如果 tempo 是 75 BPM，一拍的秒数是 `60 / 75 = 0.8`，`beats = duration / 0.8`。
- 文件结构参照 `hotel.gd` 或 `ruyuan.gd`：

```gdscript
extends RefCounted

# Seconds, hand, MIDI pitch, quarter-note beats, simultaneous pitches.
const NOTES = [
    ...
]
```

## 五、更新打包配置和曲包

编辑 `tools/pack_songs.py` 的 `DEMOS`：

```python
("<id>", "曲名", "艺术家", "#rrggbb", "<id>.gd"),
```

然后在仓库根目录运行：

```bash
python3 tools/pack_songs.py
```

这个命令会重建所有演示 ZIP 和 `songs/index.json`。检查：

```bash
python3 - <<'PY'
import json, zipfile
from pathlib import Path
root = Path('songs')
for path in sorted(root.glob('*.zip')):
    with zipfile.ZipFile(path) as z:
        assert z.testzip() is None
        assert sorted(z.namelist()) == ['audio.ogg', 'chart.json', 'manifest.json']
        rows = json.loads(z.read('chart.json'))
        print(path.name, len(rows), rows[0], rows[-1])
print((root / 'index.json').read_text())
PY
```

曲包验收条件：

- ZIP 根目录只有 `manifest.json`、`audio.ogg`、`chart.json`。
- `manifest.json` 的 `id` 与文件名一致，`version` 为 `1`。
- `size` 字段等于 ZIP 实际字节数。
- 每个声部内部时间严格递增。
- 首个事件通常是 `1.4` 秒。
- 最大事件时间不能超过音频时长。
- 单个 ZIP 必须小于 Web 播放器的 32 MiB 限制，实际应尽量更小。

## 六、更新工程配置和文档

需要同步修改：

1. `export_presets.cfg`
   - 把 `<id>.ogg` 和 `<id>.gd` 加入 `exclude_filter`。
   - Web PCK 只内置 `elise.ogg` 和 `score.gd`。
2. `README.md`
   - 曲目表加快捷键、曲名、作曲/艺术家、时长。
   - 操作说明中的数字键范围。
   - Web 部署复制命令加入 `songs/<id>.zip`。
   - ZIP 示例索引加入新歌，并使用真实 `size`。
   - 版权说明加入新歌。
3. `CREDITS.md`
   - 写明曲目来源和授权风险。

## 七、补齐 UI 字体

如果新曲名或艺术家包含新汉字，必须重做 `NotoSansSC-UI.ttf` 子集，否则 Web 和桌面会显示方块。

字符列表至少要包含现有全部 UI 字符、ASCII、空格、标点、箭头、新曲名和艺术家。常见遗漏：

- 空格：`0x20`。缺少时空格会变成方块，详情行像乱码。
- `← → ↓ ♪ · × — ％`。
- 新曲名和艺术家中的每个字。

生成后用 fontTools 验证：

```bash
python3 - <<'PY'
from fontTools.ttLib import TTFont
font = TTFont('NotoSansSC-UI.ttf')
cmap = set()
for table in font['cmap'].tables:
    if table.isUnicode():
        cmap.update(table.cmap)
chars = ' ' + '这里放所有 UI 字符和新歌名'
print([(c, hex(ord(c))) for c in chars if ord(c) not in cmap])
PY
```

输出必须为空。保留 `NotoSansSC-OFL.txt` 和字体许可说明。

## 八、曲目变多后的选曲 UI

五首或更多曲目时，线性排列会让远端歌曲因为透明度规则变成 0% 而不可见。保持循环滚轮逻辑：

- 使用环形最短距离计算 relative。
- 所有曲目稳定距离不超过一半曲库长度。
- 最后一首切到第一首时只滚动一步。
- 不要退回“最多显示固定数量”的实现。
- 保持所有文字中心在同一水平线上。

## 九、桌面验证

在项目根目录用 Godot 4.7.2：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . --script <playlist-test.gd>
```

播放列表回归至少确认：

- `game.songs.size()` 等于预期曲目数。
- 每首都按顺序自动循环。
- 最后一首结束后回到第一首。
- 挑战模式结束后 `finished == true` 且不会自动切歌。
- 新歌能出现在 `game.songs` 中。

再启动本地游戏：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --path /Users/twinsant/GitHub/hello-godot
```

## 十、Web 验证

导出并部署测试目录：

```bash
mkdir -p build/web/songs
/Applications/Godot.app/Contents/MacOS/Godot --headless --import
/Applications/Godot.app/Contents/MacOS/Godot --headless --export-release Web build/web/index.html
cp songs/index.json songs/road.zip songs/sky.zip songs/ruyuan.zip songs/hotel.zip build/web/songs/
python3 -m http.server 18762 --bind 127.0.0.1 --directory build/web
```

用 Chromium/Playwright 验证：

1. 首次加载只请求 `songs/index.json`。
2. 未选择新歌时，不请求 `<id>.zip`。
3. 按对应数字键或点击曲名后才请求 `songs/<id>.zip`。
4. 不请求其他未选择曲目的 ZIP。
5. 下载时出现百分比、进度条和 MB 文本。
6. 下载完成后新歌居中，时长正确，光点和拖尾持续运动。
7. 新曲名、艺术家、空格、箭头和底部提示没有方块。
8. 页面强制刷新后仍使用新的 `index.pck`。

最后运行：

```bash
git diff --check
```

## 十一、常见失败

- **歌曲在 ZIP 里但界面没有**：检查 `index.json`、数字键范围、滚轮环形距离和 alpha，不要只查文件是否存在。
- **标题或详情是方块**：字体子集缺字；如果所有空格都变方块，是字符表丢了开头空格。
- **切歌后光点不动**：不要回退 Web 系统时间计时逻辑；检查旧音频位置残留、暂停时间和切歌时钟重置。
- **光点比音乐快**：不要简单加固定偏移；Web 要扣除输出延迟和启动缓冲。
- **ZIP 校验失败**：通常是同一手时间重复、事件超出音频、manifest ID 不一致或 chart 行缺少 ornaments 数组。
- **声音爆裂或失真**：混音增益过高；检查 max volume 并重新渲染。
