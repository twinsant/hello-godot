# Nocturne / 光轨音游

一个用 **Godot 4** 制作的钢琴音乐小游戏：金色与紫色光点沿透视五线谱跳动，音乐落下时点亮音符、拖出弧线，并把光投在谱面上。

灵感来自短视频平台常见的发光乐谱动画。程序使用 GDScript 实时绘制谱线、符干、符梁、和弦、光影和粒子，不使用外部 UI 资源。

![Gameplay screenshot](screenshot.jpg)

## 曲目

| 快捷键 | 乐曲 | 作曲 | 时长 |
|---|---|---|---:|
| `1` | 献给爱丽丝 | 贝多芬 | 02:41 |
| `2` | 平凡之路 | 朴树 | 05:00 |
| `3` | 天空之城（伴随着你） | 久石让 | 03:25 |
| `4` | 如愿 | 钱雷（王菲演唱） | 04:32 |
| `5` | 加州旅馆 | 老鹰乐队 | 06:43 |
| `6` | 人世间 | 钱雷（雷佳演唱） | 04:04 |

## 操作

- `1` / `2` / `3` / `4` / `5` / `6`：直接选曲
- `←` / `→` 或点击顶部曲名：切换乐曲
- 空格 / 鼠标点击：加入节奏挑战
- `P`：暂停或继续
- `R`：重新开始
- `Esc`：返回自动欣赏
- `F`：全屏或窗口

## 运行

需要 Godot 4.7 或兼容版本。

```bash
godot --path /path/to/hello-godot
```

也可以使用 Godot 编辑器导入本目录后运行主场景 `main.tscn`。

## 曲库与部署

桌面使用音频混音时钟；Web 在音频完全缓冲后使用系统时间，并扣除输出延迟和启动缓冲，
避免部分浏览器返回严重滞后的播放位置。光点、谱面和节奏判定共用这一时间轴。
两端共用 `songs/index.json` 和 ZIP 格式。桌面启动时按索引加载本地曲包，
跳过缺失或损坏的包；没有可用曲目时，修复后按 `R` 重试。

- 编辑器或 `godot --path`：读取项目根目录的 `songs/`，无需网络。
- 桌面导出：把 `songs/` 放在可执行文件旁；macOS 放在 `.app` 旁。
- Web：内置《献给爱丽丝》，无需等待曲库响应即可播放。如果浏览器限制自动播放，
  点击画面或按空格即可开始。其他曲目只在选中或自动轮播到该曲时下载。
  曲名下显示下载进度；下载期间当前曲目继续播放。改选其他曲目会取消当前下载，
  下载失败可再次点击曲名重试。成功加载的曲目在当前页面内复用。按 `F` 进入全屏。

使用匹配的 Godot 4.7.2 Web 导出模板，在项目根目录执行：

```bash
mkdir -p build/web/songs
godot --headless --import
godot --headless --export-release Web build/web/index.html
cp songs/index.json songs/road.zip songs/sky.zip songs/ruyuan.zip songs/hotel.zip songs/renshijian.zip build/web/songs/
python3 -m http.server 8080 --bind 127.0.0.1 --directory build/web
```

访问 `http://127.0.0.1:8080/`。只需静态文件服务，不能直接双击 HTML。
Web 的 PCK 只内置 `elise.ogg` 和 `score.gd` 作为首曲，不请求 `elise.zip`。
更新首曲需要重新导出；其他曲目只需更新页面同目录 `songs/` 下的 ZIP 和索引，
然后刷新页面。即使索引不可用，仍可播放内置曲目。
部署时请同时保留适用的音乐与字体许可说明。

### ZIP 曲包 v1

`songs/index.json` 按播放顺序列出曲目。Web 固定将内置 `elise` 放在首位。
`size` 是 ZIP 字节数，用于选曲栏和服务器未返回 Content-Length 时的进度计算。
下载完成后以包内元信息为准。仍接受旧版 ID 数组，但下载前只显示 ID。

```json
[
  {"id":"elise","title":"献给爱丽丝","artist":"贝多芬","accent":"#ffa05f","size":2459028},
  {"id":"road","title":"平凡之路","artist":"朴树","accent":"#cf85ff","size":4310299},
  {"id":"sky","title":"天空之城","artist":"久石让","accent":"#78ceff","size":2898173},
  {"id":"ruyuan","title":"如愿","artist":"王菲","accent":"#ff8fa5","size":4041875},
  {"id":"hotel","title":"加州旅馆","artist":"老鹰乐队","accent":"#9fe870","size":5818841},
  {"id":"renshijian","title":"人世间","artist":"雷佳","accent":"#ff6e63","size":3390259}
]
```

ID 唯一，以英文字母或下划线开头，后续可含数字。新增一首歌时，把 `ID.zip`
放在索引旁，追加曲目信息即可。数字键 `1` 至 `9` 对应选曲顺序，方向键可遍历全部。

每个 ZIP 根目录直接包含三个文件，无外层目录，不加密。Web 单包上限 32 MiB。
只部署可信曲包。播放器不执行包内代码。

| 文件 | 内容 |
|---|---|
| `manifest.json` | UTF-8 元信息，`id` 和文件名对应，`version` 固定为 1 |
| `audio.ogg` | Ogg Vorbis 音频，含起始静音，时长以解码结果为准 |
| `chart.json` | UTF-8 跳跃、判定及谱面事件，共用音频时间轴 |

`manifest.json` 示例：

```json
{
  "version": 1,
  "id": "elise",
  "title": "献给爱丽丝",
  "artist": "贝多芬",
  "accent": "#ffa05f",
  "audio": "audio.ogg",
  "chart": "chart.json"
}
```

`chart.json` 每行表示一次落点：`[音频秒数, 声部, MIDI 音高, 四分音符拍数, 同时发声音高数组]`。

```json
[
  [1.4, 0, 76, 0.25, []],
  [1.4, 1, 45, 1, [52, 57]],
  [1.61954, 0, 75, 0.25, []]
]
```

声部 `0` 是主旋律和挑战目标，至少一个事件；`1` 是伴奏，主音高 ≤48 走低音轨，
其余走另一条伴奏轨。音高是 0–127 的整数，拍数为正，同一声部的秒数严格递增，
不能超出音频。和弦的附加音不重复计分。光点按相邻落点的时间差计算跳跃，
拍数只决定符形，不需要额外设置 BPM。

`python3 tools/pack_songs.py` 可从仓库根目录的旧谱面和音频重新生成演示曲包，
会重写演示 ZIP 和索引；自定义曲库无需运行此命令。

## 许可证与版权

代码以 [MIT License](LICENSE) 授权。

音乐内容和代码不是同一种权利状态：

- 《献给爱丽丝》是公共领域曲目，谱面来自 Mutopia Project 公版版本。
- 《平凡之路》《天空之城》《如愿》《加州旅馆》和《人世间》仍是受版权保护作品；仓库中的音频是本程序生成的钢琴改编演示，不含原唱或原声采样，**不含曲目的版权许可**。个人学习、体验和演示请自行遵守当地法律；要公开发布、商业分发或制作衍生作品，需要先取得相应曲目的授权。
- 钢琴音色使用 [Salamander Grand Piano](https://tonejs.github.io/audio/salamander/C4.mp3)，CC BY 3.0，作者 Alexander Holm。

更多来源说明见 [CREDITS.md](CREDITS.md)。
