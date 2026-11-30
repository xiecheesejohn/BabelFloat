use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct HotwordPreset {
    pub id: &'static str,
    pub name_zh: &'static str,
    pub terms: &'static str,
}

/// Built-in domain hotword vocabularies injected into Whisper `initial_prompt`
/// to dramatically improve recognition of technical terms, brand names, and
/// Chinese-English code-switching.
pub const PRESET_HOTWORDS: &[HotwordPreset] = &[
    HotwordPreset {
        id: "livestream_memes",
        name_zh: "直播热梗与弹幕黑话",
        terms: "Chat, Pog, Poggers, KEKW, Clutch, Cooked, Copium, No cap, Skill issue, GOAT, Based, Cringe, Salty, Tilted, Cheese, Inting, Throwing, Smurf, Carry, Diff, One-shot, Parry, Underleveled, Clip it, Raid, Dono, Touch grass, 破防, 红温, 下饭, 寄了, 抽象, 老六, 逃课, 刮痧, 弹反, 整活, 切片, 节目效果",
    },
    HotwordPreset {
        id: "internet",
        name_zh: "互联网与直播",
        terms: "Twitch, Discord, TeamSpeak, YouTube, Bilibili, TikTok, Reddit, Steam, OBS, Podcast, VPN, CDN, 推流, 弹幕, 直播间, 切片, UP主",
    },
    HotwordPreset {
        id: "gaming",
        name_zh: "游戏与电竞",
        terms: "FPS, MOBA, RPG, Soulslike, Boss, DPS, Buff, Debuff, Nerf, GG, AFK, KDA, MVP, Rank, Ban, Pick, Flash, Ult, Gank, Parry, Dodge, Iframe, Aggro, Hitbox, Posture, Speedrun, CS2, Valorant, LOL, Dota, Elden Ring, Switch, Steam",
    },
    HotwordPreset {
        id: "cs2",
        name_zh: "CS2 电竞与职业选手",
        terms: "CS2, s1mple, ZywOo, donk, m0NESY, NiKo, ropz, karrigan, broky, sh1ro, Twistzz, JamYoung, Jee, z4kr, Westmelon, EmiliaQAQ, TYLOO, Lynn Vision, Rare Atom, NaVi, FaZe, Vitality, Team Spirit, MOUZ, G2, Falcons, The MongolZ, Mirage, Inferno, Dust2, Nuke, Ancient, Anubis, Vertigo, Overpass, Train, Banana, Connector, Underpass, Catwalk, Coffins, Donut, Popdog, Squeaky, AWP, Deagle, Eco, Force buy, Retake, HLTV, FACEIT, 森破, 载物, 小孩, 尼公子, 大表哥, 寒王, 驴哥, 小鞠, 汉堡, 三叶, 西瓜, 白菜, 蛋总, 茄子, 天禄, 绿龙, 小蜜蜂, 玩机器, 香蕉道, 大坑, 跳台, 超市, 下水道, 甜甜圈, 锅炉房, 棺材, 警家, 匪家, 大狙, 沙鹰, 瞬爆闪, 干拉, 回防",
    },
    HotwordPreset {
        id: "vtuber_acg",
        name_zh: "二次元与 VTuber 直播",
        terms: "VTuber, Hololive, Nijisanji, SuperChat, SC, Oshi, Gacha, 舰长, 提督, 总督, 单推, DD, 联动, 歌回, 杂谈, 熟肉, 生肉, 烤肉, 抽卡, 保底, 歪了, 欧皇, 非酋",
    },
    HotwordPreset {
        id: "it",
        name_zh: "IT 与软件开发",
        terms: "GitHub, Docker, Kubernetes, K8s, Rust, Python, TypeScript, Flutter, Swift, React, Linux, macOS, Android, API, SDK, FFI, JSON, SQLite, Redis, Nginx, CI/CD, Git, Debug",
    },
    HotwordPreset {
        id: "ai",
        name_zh: "AI 与大模型",
        terms: "Gemini, DeepSeek, Claude, OpenAI, Anthropic, ChatGPT, 幻方量化, NVIDIA, LLM, Agent, Qwen, Grok, Llama, MCP, RAG, MoE, MLA, FP8, TPU, CUDA, Antigravity, Codex, Cursor, Kimi, 智谱, GLM, 豆包, 通义千问, 月之暗面, 宇树, DeepSeek-R1, DeepSeek-V3, High-Flyer, SemiAnalysis, Epoch AI, Orchestrator, Sonnet, Opus, Haiku, H100, H800, PyTorch, ONNX, GGUF, Transformer, Token, Prompt, LoRA, Whisper, SenseVoice, HuggingFace, 英伟达, 开源AI, 大模型, 算力, 智能体, 多模态",
    },
    HotwordPreset {
        id: "finance",
        name_zh: "金融与投资",
        terms: "IPO, ETF, 幻方量化, 量化, 对冲, 私募, 高频交易, 对冲基金, PE, PB, ROE, EBITDA, CPI, GDP, Fed, Nasdaq, S&P 500, 美联储, 期权, 期货, 财报, 现金流, 估值, 流动性, 债券, 外汇",
    },
    HotwordPreset {
        id: "geo_resources",
        name_zh: "地理与自然资源",
        terms: "GIS, ArcGIS, QGIS, GeoJSON, DEM, LiDAR, GNSS, RTK, NDVI, Landsat, Sentinel, Shapefile, CRS, WGS84, CGCS2000, PostGIS, GeoTIFF, 遥感, 地理信息系统, 数字高程模型, 坐标参考系, 土地利用, 生态红线, 矿产资源, 稀土, 页岩气, 沉积岩, 断层, 板块构造, 喀斯特, 流域, 含水层, 冲积平原, 水土流失, 碳汇",
    },
    HotwordPreset {
        id: "world_places",
        name_zh: "世界各国与知名地名",
        terms: "Tokyo, Osaka, Kyoto, Hokkaido, Aomori, Okinawa, Seoul, Busan, Jeju, Singapore, Bangkok, London, Edinburgh, Paris, Munich, Zurich, Geneva, Rome, Florence, Venice, Barcelona, Amsterdam, Stockholm, Reykjavik, Prague, Vienna, Athens, Istanbul, Cairo, Dubai, Sydney, Melbourne, Auckland, San Francisco, Seattle, Toronto, Vancouver, Patagonia, Himalayas, Mediterranean, 东京, 大阪, 京都, 北海道, 青森, 冲绳, 首尔, 釜山, 爱丁堡, 苏黎世, 佛罗伦萨, 伊斯坦布尔, 雷克雅未克, 马六甲海峡, 苏伊士运河",
    },
    HotwordPreset {
        id: "pro",
        name_zh: "商业与专业术语",
        terms: "KPI, OKR, ROI, B2B, B2C, SaaS, SLA, NDA, GDPR, Benchmark, SOTA, 架构, 合规, 知识产权, 临床, 病理, CT, MRI",
    },
];

struct SlangGlossaryEntry {
    /// Which hotword preset enables this entry (`"livestream_memes"`, `"gaming"`, `"vtuber_acg"`).
    preset: &'static str,
    /// Lowercase ASCII phrase (matched with word boundaries) or Chinese phrase (substring match).
    pattern: &'static str,
    /// Idiomatic Chinese translation (when targeting `zh`).
    zh: &'static str,
    /// Idiomatic English translation (when targeting `en`).
    en: &'static str,
    /// True when `pattern` is ASCII and requires word-boundary matching so `"cap"` never matches `"capture"`.
    ascii_word: bool,
}

const SLANG_GLOSSARY: &[SlangGlossaryEntry] = &[
    // --- Twitch / YouTube / General Livestream Memes (EN -> ZH) ---
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "no cap", zh: "不吹牛/说真的", en: "no cap", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "skill issue", zh: "纯属菜/技术问题", en: "skill issue", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "touch grass", zh: "多出门晒晒太阳/少冲点浪", en: "touch grass", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "clip it", zh: "快切片/录屏", en: "clip it", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "clip that", zh: "快切片/录屏", en: "clip that", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "stream snipe", zh: "狙击主播/窥屏", en: "stream snipe", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "gifted sub", zh: "送订阅/送舰长", en: "gifted sub", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "plot armor", zh: "主角光环/锁血", en: "plot armor", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "glass cannon", zh: "脆皮高攻", en: "glass cannon", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "big w", zh: "血赚/大赢", en: "big W", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "big l", zh: "血亏/寄了", en: "big L", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "one-shot", zh: "一刀秒/秒杀", en: "one-shot", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "one shot", zh: "一刀秒/秒杀", en: "one-shot", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "dodge roll", zh: "翻滚躲避", en: "dodge roll", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "chat", zh: "水友们/弹幕", en: "chat", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "cooked", zh: "寄了/完了(或秀麻了)", en: "cooked", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "copium", zh: "强行挽尊/吸氧", en: "copium", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "poggers", zh: "牛逼/起飞", en: "poggers", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "pog", zh: "牛逼/太秀了", en: "pog", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "kekw", zh: "笑死/绷不住了", en: "KEKW", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "clutch", zh: "残局翻盘/绝境逆转", en: "clutch", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "goat", zh: "历史第一/永远的神", en: "GOAT", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "goated", zh: "封神/无敌", en: "goated", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "cracked", zh: "强到离谱/锁头级操作", en: "cracked", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "based", zh: "真实/硬核", en: "based", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "cringe", zh: "尴尬/脚趾抠地", en: "cringe", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "sus", zh: "可疑/不对劲", en: "sus", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "salty", zh: "破防/急了", en: "salty", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "tilted", zh: "红温/心态炸了", en: "tilted", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "cheese", zh: "逃课/邪道打法", en: "cheese strat", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "cheesing", zh: "逃课/邪道过关", en: "cheesing", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "inting", zh: "送人头/故意白给", en: "inting", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "throwing", zh: "摆烂/送好局", en: "throwing", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "smurf", zh: "炸鱼/开小号", en: "smurf", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "smurfing", zh: "炸鱼/虐菜", en: "smurfing", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "carry", zh: "带飞/C了", en: "carry", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "diff", zh: "差距/被爆了", en: "diff", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "scuffed", zh: "草台/稀碎", en: "scuffed", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "backseat", zh: "指导瘾/云玩家指点", en: "backseat", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "backseating", zh: "指导瘾/弹幕瞎指挥", en: "backseating", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "tryhard", zh: "卷王/太认真", en: "tryhard", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "sweaty", zh: "高压局/太卷", en: "sweaty", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "toxic", zh: "嘴臭/阴阳怪气", en: "toxic", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "badass", zh: "帅炸/酷毙了", en: "badass", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "dono", zh: "打赏/醒目留言", en: "donation", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "raid", zh: "查房/带观众串门", en: "raid", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "lurk", zh: "潜水挂机", en: "lurk", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "lurking", zh: "潜水挂机", en: "lurking", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "lowkey", zh: "说实话/有点", en: "lowkey", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "rizz", zh: "魅力/撩人", en: "rizz", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "delulu", zh: "异想天开/做白日梦", en: "delulu", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "camper", zh: "老六/蹲点狗", en: "camper", ascii_word: true },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "camping", zh: "蹲点/当老六", en: "camping", ascii_word: true },
    // --- Action-RPG / Esports Gaming Terms (enabled by `livestream_memes` OR `gaming`) ---
    SlangGlossaryEntry { preset: "gaming", pattern: "underleveled", zh: "等级不够/练度太低", en: "underleveled", ascii_word: true },
    SlangGlossaryEntry { preset: "gaming", pattern: "overleveled", zh: "等级碾压/练度溢出", en: "overleveled", ascii_word: true },
    SlangGlossaryEntry { preset: "gaming", pattern: "parry", zh: "弹反", en: "parry", ascii_word: true },
    SlangGlossaryEntry { preset: "gaming", pattern: "iframe", zh: "无敌帧", en: "i-frame", ascii_word: true },
    SlangGlossaryEntry { preset: "gaming", pattern: "iframes", zh: "无敌帧", en: "i-frames", ascii_word: true },
    SlangGlossaryEntry { preset: "gaming", pattern: "aggro", zh: "拉仇恨/仇恨", en: "aggro", ascii_word: true },
    SlangGlossaryEntry { preset: "gaming", pattern: "nerf", zh: "削弱", en: "nerf", ascii_word: true },
    SlangGlossaryEntry { preset: "gaming", pattern: "nerfed", zh: "被削弱了", en: "nerfed", ascii_word: true },
    SlangGlossaryEntry { preset: "gaming", pattern: "buff", zh: "加强/增益", en: "buff", ascii_word: true },
    SlangGlossaryEntry { preset: "gaming", pattern: "rng", zh: "看脸/随机玄学", en: "RNG", ascii_word: true },
    SlangGlossaryEntry { preset: "gaming", pattern: "afk", zh: "挂机", en: "AFK", ascii_word: true },
    SlangGlossaryEntry { preset: "gaming", pattern: "hitbox", zh: "判定框", en: "hitbox", ascii_word: true },
    SlangGlossaryEntry { preset: "gaming", pattern: "posture", zh: "架势条/韧性", en: "posture", ascii_word: true },
    SlangGlossaryEntry { preset: "gaming", pattern: "gank", zh: "抓人/围殴", en: "gank", ascii_word: true },
    // --- VTuber / ACG Livestream Terms ---
    SlangGlossaryEntry { preset: "vtuber_acg", pattern: "oshi", zh: "主推/本命", en: "oshi", ascii_word: true },
    SlangGlossaryEntry { preset: "vtuber_acg", pattern: "gacha", zh: "抽卡", en: "gacha", ascii_word: true },
    SlangGlossaryEntry { preset: "vtuber_acg", pattern: "superchat", zh: "醒目留言/SC", en: "SuperChat", ascii_word: true },
    // --- Chinese Livestream Memes (ZH -> EN) ---
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "破防", zh: "破防", en: "tilted / triggered", ascii_word: false },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "红温", zh: "红温", en: "malding / raging", ascii_word: false },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "下饭", zh: "下饭", en: "cringe / bronze-tier play", ascii_word: false },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "寄了", zh: "寄了", en: "cooked / doomed (GG)", ascii_word: false },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "老六", zh: "老六", en: "rat / camper", ascii_word: false },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "炸鱼", zh: "炸鱼", en: "smurfing", ascii_word: false },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "带飞", zh: "带飞", en: "hard carrying", ascii_word: false },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "白给", zh: "白给", en: "inting / throwing", ascii_word: false },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "坐牢", zh: "坐牢", en: "stuck grinding / suffering", ascii_word: false },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "刮痧", zh: "刮痧", en: "doing zero damage / tickling", ascii_word: false },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "逃课", zh: "逃课", en: "cheesing the boss", ascii_word: false },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "弹反", zh: "弹反", en: "parry", ascii_word: false },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "整活", zh: "整活", en: "doing a bit / trolling for content", ascii_word: false },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "节目效果", zh: "节目效果", en: "peak content / entertainment value", ascii_word: false },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "水友", zh: "水友", en: "chat / viewers", ascii_word: false },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "弹幕", zh: "弹幕", en: "chat", ascii_word: false },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "切片", zh: "切片", en: "clip", ascii_word: false },
    SlangGlossaryEntry { preset: "livestream_memes", pattern: "查房", zh: "查房", en: "raid", ascii_word: false },
    SlangGlossaryEntry { preset: "vtuber_acg", pattern: "单推", zh: "单推", en: "loyal single-oshi fan", ascii_word: false },
    SlangGlossaryEntry { preset: "vtuber_acg", pattern: "上舰", zh: "上舰", en: "become a channel member / sub", ascii_word: false },
    SlangGlossaryEntry { preset: "vtuber_acg", pattern: "欧皇", zh: "欧皇", en: "RNG god / super lucky", ascii_word: false },
    SlangGlossaryEntry { preset: "vtuber_acg", pattern: "非酋", zh: "非酋", en: "cursed RNG / super unlucky", ascii_word: false },
    // --- Geography, GIS, Remote Sensing, Geology & Natural Resources (EN -> ZH) ---
    SlangGlossaryEntry { preset: "geo_resources", pattern: "remote sensing", zh: "遥感", en: "remote sensing", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "spatial analysis", zh: "空间分析", en: "spatial analysis", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "vector data", zh: "矢量数据", en: "vector data", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "contour line", zh: "等高线", en: "contour line", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "plate tectonics", zh: "板块构造", en: "plate tectonics", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "soil erosion", zh: "水土流失/土壤侵蚀", en: "soil erosion", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "land use", zh: "土地利用", en: "land use", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "land cover", zh: "土地覆被", en: "land cover", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "mineral deposit", zh: "矿床", en: "mineral deposit", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "ore reserve", zh: "矿石储量", en: "ore reserve", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "rare earth", zh: "稀土", en: "rare earth", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "shale gas", zh: "页岩气", en: "shale gas", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "carbon sink", zh: "碳汇", en: "carbon sink", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "fault line", zh: "断层线", en: "fault line", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "gis", zh: "地理信息系统(GIS)", en: "GIS", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "lidar", zh: "激光雷达(LiDAR)", en: "LiDAR", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "dem", zh: "数字高程模型(DEM)", en: "DEM", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "dsm", zh: "数字表面模型(DSM)", en: "DSM", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "ndvi", zh: "归一化植被指数(NDVI)", en: "NDVI", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "gnss", zh: "全球导航卫星系统(GNSS)", en: "GNSS", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "rtk", zh: "实时动态差分定位(RTK)", en: "RTK", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "crs", zh: "坐标参考系(CRS)", en: "CRS", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "datum", zh: "大地基准面", en: "datum", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "orthophoto", zh: "正射影像", en: "orthophoto", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "georeferencing", zh: "地理配准", en: "georeferencing", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "raster", zh: "栅格数据", en: "raster", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "topography", zh: "地形地貌", en: "topography", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "cartography", zh: "地图学/制图", en: "cartography", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "subduction", zh: "俯冲带/俯冲作用", en: "subduction", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "stratigraphy", zh: "地层学", en: "stratigraphy", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "sedimentary", zh: "沉积岩/沉积的", en: "sedimentary", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "igneous", zh: "火成岩/岩浆岩", en: "igneous", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "metamorphic", zh: "变质岩", en: "metamorphic", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "karst", zh: "喀斯特地貌", en: "karst", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "alluvial", zh: "冲积的", en: "alluvial", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "loess", zh: "黄土", en: "loess", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "permafrost", zh: "多年冻土", en: "permafrost", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "watershed", zh: "流域/分水岭", en: "watershed", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "catchment", zh: "集水区/汇水区", en: "catchment", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "aquifer", zh: "含水层", en: "aquifer", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "groundwater", zh: "地下水", en: "groundwater", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "runoff", zh: "地表径流", en: "runoff", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "desertification", zh: "荒漠化", en: "desertification", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "geothermal", zh: "地热能", en: "geothermal", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "hydropower", zh: "水力发电/水能", en: "hydropower", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "biodiversity", zh: "生物多样性", en: "biodiversity", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "estuary", zh: "河口湾", en: "estuary", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "glacier", zh: "冰川", en: "glacier", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "lithosphere", zh: "岩石圈", en: "lithosphere", ascii_word: true },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "biome", zh: "生物群系", en: "biome", ascii_word: true },
    // --- Chinese Geography & Natural Resources (ZH -> EN) ---
    SlangGlossaryEntry { preset: "geo_resources", pattern: "地理信息系统", zh: "地理信息系统", en: "GIS", ascii_word: false },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "数字高程模型", zh: "数字高程模型", en: "DEM (digital elevation model)", ascii_word: false },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "遥感", zh: "遥感", en: "remote sensing", ascii_word: false },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "正射影像", zh: "正射影像", en: "orthophoto", ascii_word: false },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "地理配准", zh: "地理配准", en: "georeferencing", ascii_word: false },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "坐标参考系", zh: "坐标参考系", en: "coordinate reference system (CRS)", ascii_word: false },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "栅格", zh: "栅格", en: "raster", ascii_word: false },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "土地利用", zh: "土地利用", en: "land use", ascii_word: false },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "生态红线", zh: "生态红线", en: "ecological redline", ascii_word: false },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "水土流失", zh: "水土流失", en: "soil erosion", ascii_word: false },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "含水层", zh: "含水层", en: "aquifer", ascii_word: false },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "流域", zh: "流域", en: "watershed / river basin", ascii_word: false },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "冲积平原", zh: "冲积平原", en: "alluvial plain", ascii_word: false },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "喀斯特", zh: "喀斯特", en: "karst", ascii_word: false },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "多年冻土", zh: "多年冻土", en: "permafrost", ascii_word: false },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "板块构造", zh: "板块构造", en: "plate tectonics", ascii_word: false },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "矿产资源", zh: "矿产资源", en: "mineral resources", ascii_word: false },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "稀土", zh: "稀土", en: "rare earth elements", ascii_word: false },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "页岩气", zh: "页岩气", en: "shale gas", ascii_word: false },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "碳汇", zh: "碳汇", en: "carbon sink", ascii_word: false },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "地质勘探", zh: "地质勘探", en: "geological exploration", ascii_word: false },
    SlangGlossaryEntry { preset: "geo_resources", pattern: "等高线", zh: "等高线", en: "contour line", ascii_word: false },
    // --- World Countries, Capitals, Regions, Landmarks & Rivers (EN -> ZH) ---
    // East & Southeast Asia
    SlangGlossaryEntry { preset: "world_places", pattern: "aomori", zh: "青森", en: "Aomori", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "hokkaido", zh: "北海道", en: "Hokkaido", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "tohoku", zh: "日本东北地区", en: "Tohoku", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "honshu", zh: "本州", en: "Honshu", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "kyushu", zh: "九州", en: "Kyushu", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "shikoku", zh: "四国", en: "Shikoku", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "okinawa", zh: "冲绳", en: "Okinawa", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "kyoto", zh: "京都", en: "Kyoto", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "osaka", zh: "大阪", en: "Osaka", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "yokohama", zh: "横滨", en: "Yokohama", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "nagoya", zh: "名古屋", en: "Nagoya", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "sapporo", zh: "札幌", en: "Sapporo", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "fukuoka", zh: "福冈", en: "Fukuoka", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "sendai", zh: "仙台", en: "Sendai", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "nara", zh: "奈良", en: "Nara", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "hiroshima", zh: "广岛", en: "Hiroshima", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "nagasaki", zh: "长崎", en: "Nagasaki", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "kobe", zh: "神户", en: "Kobe", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "kanazawa", zh: "金泽", en: "Kanazawa", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "kamakura", zh: "镰仓", en: "Kamakura", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "hakone", zh: "箱根", en: "Hakone", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "shibuya", zh: "涩谷", en: "Shibuya", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "shinjuku", zh: "新宿", en: "Shinjuku", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "akihabara", zh: "秋叶原", en: "Akihabara", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "prefecture", zh: "都道府县/县", en: "prefecture", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "prefectures", zh: "都道府县", en: "prefectures", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "seoul", zh: "首尔", en: "Seoul", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "busan", zh: "釜山", en: "Busan", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "jeju", zh: "济州岛", en: "Jeju", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "incheon", zh: "仁川", en: "Incheon", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "gyeongju", zh: "庆州", en: "Gyeongju", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "chiang mai", zh: "清迈", en: "Chiang Mai", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "ho chi minh", zh: "胡志明市", en: "Ho Chi Minh City", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "kuala lumpur", zh: "吉隆坡", en: "Kuala Lumpur", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "bangkok", zh: "曼谷", en: "Bangkok", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "phuket", zh: "普吉岛", en: "Phuket", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "hanoi", zh: "河内", en: "Hanoi", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "jakarta", zh: "雅加达", en: "Jakarta", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "bali", zh: "巴厘岛", en: "Bali", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "manila", zh: "马尼拉", en: "Manila", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "mumbai", zh: "孟买", en: "Mumbai", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "new delhi", zh: "新德里", en: "New Delhi", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "bengaluru", zh: "班加罗尔", en: "Bengaluru", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "kathmandu", zh: "加德满都", en: "Kathmandu", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "malacca", zh: "马六甲", en: "Malacca", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "mekong", zh: "湄公河", en: "Mekong", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "himalayas", zh: "喜马拉雅山", en: "Himalayas", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "everest", zh: "珠穆朗玛峰", en: "Mount Everest", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "yangtze", zh: "长江", en: "Yangtze", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "yellow river", zh: "黄河", en: "Yellow River", ascii_word: true },
    // Europe
    SlangGlossaryEntry { preset: "world_places", pattern: "edinburgh", zh: "爱丁堡", en: "Edinburgh", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "manchester", zh: "曼彻斯特", en: "Manchester", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "liverpool", zh: "利物浦", en: "Liverpool", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "dublin", zh: "都柏林", en: "Dublin", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "marseille", zh: "马赛", en: "Marseille", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "lyon", zh: "里昂", en: "Lyon", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "provence", zh: "普罗旺斯", en: "Provence", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "normandy", zh: "诺曼底", en: "Normandy", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "bordeaux", zh: "波尔多", en: "Bordeaux", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "munich", zh: "慕尼黑", en: "Munich", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "frankfurt", zh: "法兰克福", en: "Frankfurt", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "hamburg", zh: "汉堡", en: "Hamburg", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "cologne", zh: "科隆", en: "Cologne", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "bavaria", zh: "巴伐利亚", en: "Bavaria", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "zurich", zh: "苏黎世", en: "Zurich", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "geneva", zh: "日内瓦", en: "Geneva", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "interlaken", zh: "因特拉肯", en: "Interlaken", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "florence", zh: "佛罗伦萨", en: "Florence", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "venice", zh: "威尼斯", en: "Venice", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "milan", zh: "米兰", en: "Milan", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "naples", zh: "那不勒斯", en: "Naples", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "tuscany", zh: "托斯卡纳", en: "Tuscany", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "sicily", zh: "西西里", en: "Sicily", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "barcelona", zh: "巴塞罗那", en: "Barcelona", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "madrid", zh: "马德里", en: "Madrid", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "seville", zh: "塞维利亚", en: "Seville", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "granada", zh: "格拉纳达", en: "Granada", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "lisbon", zh: "里斯本", en: "Lisbon", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "porto", zh: "波尔图", en: "Porto", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "amsterdam", zh: "阿姆斯特丹", en: "Amsterdam", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "rotterdam", zh: "鹿特丹", en: "Rotterdam", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "brussels", zh: "布鲁塞尔", en: "Brussels", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "antwerp", zh: "安特卫普", en: "Antwerp", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "vienna", zh: "维也纳", en: "Vienna", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "salzburg", zh: "萨尔茨堡", en: "Salzburg", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "prague", zh: "布拉格", en: "Prague", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "budapest", zh: "布达佩斯", en: "Budapest", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "warsaw", zh: "华沙", en: "Warsaw", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "krakow", zh: "克拉科夫", en: "Krakow", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "stockholm", zh: "斯德哥尔摩", en: "Stockholm", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "oslo", zh: "奥斯陆", en: "Oslo", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "copenhagen", zh: "哥本哈根", en: "Copenhagen", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "helsinki", zh: "赫尔辛基", en: "Helsinki", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "reykjavik", zh: "雷克雅未克", en: "Reykjavik", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "athens", zh: "雅典", en: "Athens", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "santorini", zh: "圣托里尼", en: "Santorini", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "istanbul", zh: "伊斯坦布尔", en: "Istanbul", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "ankara", zh: "安卡拉", en: "Ankara", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "cappadocia", zh: "卡帕多奇亚", en: "Cappadocia", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "saint petersburg", zh: "圣彼得堡", en: "Saint Petersburg", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "siberia", zh: "西伯利亚", en: "Siberia", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "kyiv", zh: "基辅", en: "Kyiv", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "alps", zh: "阿尔卑斯山", en: "Alps", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "danube", zh: "多瑙河", en: "Danube", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "rhine", zh: "莱茵河", en: "Rhine", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "mediterranean", zh: "地中海", en: "Mediterranean", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "bosphorus", zh: "博斯普鲁斯海峡", en: "Bosphorus", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "gibraltar", zh: "直布罗陀", en: "Gibraltar", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "scandinavia", zh: "斯堪的纳维亚", en: "Scandinavia", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "balkans", zh: "巴尔干半岛", en: "Balkans", ascii_word: true },
    // Americas, Oceania, Middle East & Africa
    SlangGlossaryEntry { preset: "world_places", pattern: "san francisco", zh: "旧金山", en: "San Francisco", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "los angeles", zh: "洛杉矶", en: "Los Angeles", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "silicon valley", zh: "硅谷", en: "Silicon Valley", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "grand canyon", zh: "大峡谷", en: "Grand Canyon", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "las vegas", zh: "拉斯维加斯", en: "Las Vegas", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "seattle", zh: "西雅图", en: "Seattle", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "chicago", zh: "芝加哥", en: "Chicago", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "boston", zh: "波士顿", en: "Boston", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "philadelphia", zh: "费城", en: "Philadelphia", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "miami", zh: "迈阿密", en: "Miami", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "yosemite", zh: "优胜美地", en: "Yosemite", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "yellowstone", zh: "黄石公园", en: "Yellowstone", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "alaska", zh: "阿拉斯加", en: "Alaska", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "hawaii", zh: "夏威夷", en: "Hawaii", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "toronto", zh: "多伦多", en: "Toronto", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "vancouver", zh: "温哥华", en: "Vancouver", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "montreal", zh: "蒙特利尔", en: "Montreal", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "quebec", zh: "魁北克", en: "Quebec", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "banff", zh: "班夫", en: "Banff", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "mexico city", zh: "墨西哥城", en: "Mexico City", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "cancun", zh: "坎昆", en: "Cancun", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "havana", zh: "哈瓦那", en: "Havana", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "rio de janeiro", zh: "里约热内卢", en: "Rio de Janeiro", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "sao paulo", zh: "圣保罗", en: "Sao Paulo", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "buenos aires", zh: "布宜诺斯艾利斯", en: "Buenos Aires", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "patagonia", zh: "巴塔哥尼亚", en: "Patagonia", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "machu picchu", zh: "马丘比丘", en: "Machu Picchu", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "andes", zh: "安第斯山脉", en: "Andes", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "panama canal", zh: "巴拿马运河", en: "Panama Canal", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "sydney", zh: "悉尼", en: "Sydney", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "melbourne", zh: "墨尔本", en: "Melbourne", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "brisbane", zh: "布里斯班", en: "Brisbane", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "perth", zh: "珀斯", en: "Perth", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "auckland", zh: "奥克兰", en: "Auckland", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "queenstown", zh: "皇后镇", en: "Queenstown", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "great barrier reef", zh: "大堡礁", en: "Great Barrier Reef", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "abu dhabi", zh: "阿布扎比", en: "Abu Dhabi", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "tel aviv", zh: "特拉维夫", en: "Tel Aviv", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "suez canal", zh: "苏伊士运河", en: "Suez Canal", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "dubai", zh: "迪拜", en: "Dubai", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "riyadh", zh: "利雅得", en: "Riyadh", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "doha", zh: "多哈", en: "Doha", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "jerusalem", zh: "耶路撒冷", en: "Jerusalem", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "tehran", zh: "德黑兰", en: "Tehran", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "baghdad", zh: "巴格达", en: "Baghdad", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "hormuz", zh: "霍尔木兹海峡", en: "Strait of Hormuz", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "cairo", zh: "开罗", en: "Cairo", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "casablanca", zh: "卡萨布兰卡", en: "Casablanca", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "marrakech", zh: "马拉喀什", en: "Marrakech", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "nairobi", zh: "内罗毕", en: "Nairobi", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "cape town", zh: "开普敦", en: "Cape Town", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "johannesburg", zh: "约翰内斯堡", en: "Johannesburg", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "sahara", zh: "撒哈拉沙漠", en: "Sahara", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "kilimanjaro", zh: "乞力马扎罗山", en: "Mount Kilimanjaro", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "serengeti", zh: "塞伦盖蒂", en: "Serengeti", ascii_word: true },
    SlangGlossaryEntry { preset: "world_places", pattern: "nile", zh: "尼罗河", en: "Nile", ascii_word: true },
    // --- Chinese Place Names (ZH -> EN) ---
    SlangGlossaryEntry { preset: "world_places", pattern: "青藏高原", zh: "青藏高原", en: "Tibetan Plateau", ascii_word: false },
    SlangGlossaryEntry { preset: "world_places", pattern: "黄土高原", zh: "黄土高原", en: "Loess Plateau", ascii_word: false },
    SlangGlossaryEntry { preset: "world_places", pattern: "珠穆朗玛峰", zh: "珠穆朗玛峰", en: "Mount Everest", ascii_word: false },
    SlangGlossaryEntry { preset: "world_places", pattern: "马六甲海峡", zh: "马六甲海峡", en: "Strait of Malacca", ascii_word: false },
    SlangGlossaryEntry { preset: "world_places", pattern: "霍尔木兹海峡", zh: "霍尔木兹海峡", en: "Strait of Hormuz", ascii_word: false },
    SlangGlossaryEntry { preset: "world_places", pattern: "苏伊士运河", zh: "苏伊士运河", en: "Suez Canal", ascii_word: false },
    SlangGlossaryEntry { preset: "world_places", pattern: "巴拿马运河", zh: "巴拿马运河", en: "Panama Canal", ascii_word: false },
    SlangGlossaryEntry { preset: "world_places", pattern: "黄河", zh: "黄河", en: "Yellow River", ascii_word: false },
    SlangGlossaryEntry { preset: "world_places", pattern: "长江", zh: "长江", en: "Yangtze River", ascii_word: false },
    SlangGlossaryEntry { preset: "world_places", pattern: "地中海", zh: "地中海", en: "Mediterranean Sea", ascii_word: false },
    SlangGlossaryEntry { preset: "world_places", pattern: "阿尔卑斯山", zh: "阿尔卑斯山", en: "Alps", ascii_word: false },
    SlangGlossaryEntry { preset: "world_places", pattern: "安第斯山脉", zh: "安第斯山脉", en: "Andes", ascii_word: false },
    SlangGlossaryEntry { preset: "world_places", pattern: "撒哈拉", zh: "撒哈拉", en: "Sahara", ascii_word: false },
    SlangGlossaryEntry { preset: "world_places", pattern: "青森", zh: "青森", en: "Aomori", ascii_word: false },
    SlangGlossaryEntry { preset: "world_places", pattern: "北海道", zh: "北海道", en: "Hokkaido", ascii_word: false },
    SlangGlossaryEntry { preset: "world_places", pattern: "冲绳", zh: "冲绳", en: "Okinawa", ascii_word: false },
    SlangGlossaryEntry { preset: "world_places", pattern: "九州", zh: "九州", en: "Kyushu", ascii_word: false },
    SlangGlossaryEntry { preset: "world_places", pattern: "釜山", zh: "釜山", en: "Busan", ascii_word: false },
    SlangGlossaryEntry { preset: "world_places", pattern: "济州岛", zh: "济州岛", en: "Jeju Island", ascii_word: false },
    SlangGlossaryEntry { preset: "world_places", pattern: "雷克雅未克", zh: "雷克雅未克", en: "Reykjavik", ascii_word: false },
    SlangGlossaryEntry { preset: "world_places", pattern: "苏黎世", zh: "苏黎世", en: "Zurich", ascii_word: false },
    SlangGlossaryEntry { preset: "world_places", pattern: "爱丁堡", zh: "爱丁堡", en: "Edinburgh", ascii_word: false },
    SlangGlossaryEntry { preset: "world_places", pattern: "佛罗伦萨", zh: "佛罗伦萨", en: "Florence", ascii_word: false },
    SlangGlossaryEntry { preset: "world_places", pattern: "伊斯坦布尔", zh: "伊斯坦布尔", en: "Istanbul", ascii_word: false },
    SlangGlossaryEntry { preset: "world_places", pattern: "巴塔哥尼亚", zh: "巴塔哥尼亚", en: "Patagonia", ascii_word: false },
    // --- CS2 Esports: International & Chinese Pro Player IDs, Nicknames, Teams, Maps & Tactics (EN -> ZH) ---
    // International pro players (unambiguous IDs / phonetic ASR forms only — zero collision with ordinary English!)
    SlangGlossaryEntry { preset: "cs2", pattern: "s1mple", zh: "s1mple(森破)", en: "s1mple", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "zywoo", zh: "ZywOo(载物/大番薯)", en: "ZywOo", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "zywu", zh: "ZywOo(载物)", en: "ZywOo", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "donk", zh: "donk(驴哥/绿龙魔王)", en: "donk", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "m0nesy", zh: "m0NESY(小孩)", en: "m0NESY", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "monesy", zh: "m0NESY(小孩)", en: "m0NESY", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "niko", zh: "NiKo(尼公子)", en: "NiKo", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "ropz", zh: "ropz(罗宾)", en: "ropz", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "karrigan", zh: "karrigan(大表哥)", en: "karrigan", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "broky", zh: "broky(寒王)", en: "broky", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "twistzz", zh: "Twistzz(总监)", en: "Twistzz", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "dev1ce", zh: "dev1ce(阿汤哥)", en: "dev1ce", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "dupreeh", zh: "dupreeh(阿杜)", en: "dupreeh", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "gla1ve", zh: "gla1ve(诸葛雷武)", en: "gla1ve", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "xyp9x", zh: "Xyp9x(九爷)", en: "Xyp9x", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "coldzera", zh: "coldzera(冷神)", en: "coldzera", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "elige", zh: "EliGE(鸡哥)", en: "EliGE", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "stewie2k", zh: "Stewie2K(2K)", en: "Stewie2K", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "olofmeister", zh: "olofmeister(奥拉夫)", en: "olofmeister", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "kennys", zh: "kennyS(K神)", en: "kennyS", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "get_right", zh: "GeT_RiGhT(狗头人)", en: "GeT_RiGhT", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "b1t", zh: "b1t(大B哥)", en: "b1t", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "aleksib", zh: "Aleksib(小李子)", en: "Aleksib", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "w0nderful", zh: "w0nderful(旺仔)", en: "w0nderful", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "boombl4", zh: "Boombl4(胖球)", en: "Boombl4", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "boomich", zh: "Boombl4(胖球)", en: "Boombl4", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "perfecto", zh: "Perfecto(P元帅)", en: "Perfecto", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "sh1ro", zh: "sh1ro", en: "sh1ro", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "magixx", zh: "magixx(魔术师)", en: "magixx", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "zont1x", zh: "zont1x", en: "zont1x", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "zontix", zh: "zont1x", en: "zont1x", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "kyousuke", zh: "kyousuke(京介)", en: "kyousuke", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "magisk", zh: "Magisk(魔男)", en: "Magisk", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "cadian", zh: "cadiaN(点子哥)", en: "cadiaN", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "blamef", zh: "blameF(大壮)", en: "blameF", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "xantares", zh: "XANTARES(狠人)", en: "XANTARES", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "woxic", zh: "woxic(左手狙)", en: "woxic", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "jame time", zh: "Jame Time(保枪时间)", en: "Jame Time", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "jame", zh: "Jame(上帝/保枪教父)", en: "Jame", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "yekindar", zh: "YEKINDAR(狂哥)", en: "YEKINDAR", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "hooxi", zh: "HooXi(呼吸哥)", en: "HooXi", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "snax", zh: "Snax(大猪)", en: "Snax", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "malbsmd", zh: "malbsMd", en: "malbsMd", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "spinx", zh: "Spinx", en: "Spinx", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "flamez", zh: "flameZ(火仔)", en: "flameZ", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "mezii", zh: "mezii", en: "mezii", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "torzsi", zh: "torzsi", en: "torzsi", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "xertion", zh: "xertioN", en: "xertioN", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "jimpphat", zh: "Jimpphat(吉米)", en: "Jimpphat", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "brollan", zh: "Brollan", en: "Brollan", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "siuhy", zh: "siuhy", en: "siuhy", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "senzu", zh: "Senzu(蒙古天才)", en: "Senzu", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "techno4k", zh: "Techno4K", en: "Techno4K", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "mzinho", zh: "mzinho", en: "mzinho", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "kscerato", zh: "KSCERATO(卡神)", en: "KSCERATO", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "yuurih", zh: "yuurih", en: "yuurih", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "naf", zh: "NAF(树懒)", en: "NAF", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "tabsen", zh: "tabseN", en: "tabseN", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "shox", zh: "shox", en: "shox", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "pashabiceps", zh: "pashaBiceps(帕夏)", en: "pashaBiceps", ascii_word: true },
    // Chinese & Asian CS2 pro players & streamers (EN -> ZH)
    SlangGlossaryEntry { preset: "cs2", pattern: "jamyoung", zh: "JamYoung(小鞠/鞠神)", en: "JamYoung", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "moseyuh", zh: "Moseyuh(小默)", en: "Moseyuh", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "captainmo", zh: "captainMo(老帅/莫队长)", en: "captainMo", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "bntet", zh: "BnTeT(大哥)", en: "BnTeT", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "xccurate", zh: "xccurate", en: "xccurate", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "dank1ng", zh: "DANK1NG(蛋总)", en: "DANK1NG", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "danking", zh: "DANK1NG(蛋总)", en: "DANK1NG", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "zhoking", zh: "zhokiNg(钟神)", en: "zhokiNg", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "auman", zh: "aumaN(老刘)", en: "aumaN", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "kaze", zh: "kaze(卡泽)", en: "kaze", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "z4kr", zh: "z4kr(三叶)", en: "z4kr", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "westmelon", zh: "Westmelon(西瓜)", en: "Westmelon", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "emiliaqaq", zh: "EmiliaQAQ(爱弥莉亚)", en: "EmiliaQAQ", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "c4llm3su3", zh: "C4LLM3SU3(苏弟)", en: "C4LLM3SU3", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "childking", zh: "ChildKing(童王)", en: "ChildKing", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "l1hang", zh: "L1haNg(李航)", en: "L1haNg", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "qiezi", zh: "茄子(Qiezi)", en: "Qiezi", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "ququ", zh: "QUQU(曲曲)", en: "QUQU", ascii_word: true },
    // CS2 Pro Teams & Tournaments (EN -> ZH)
    SlangGlossaryEntry { preset: "cs2", pattern: "natus vincere", zh: "NAVI(天生赢家)", en: "Natus Vincere", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "navi", zh: "NAVI", en: "NAVI", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "faze clan", zh: "FaZe(银河战舰)", en: "FaZe Clan", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "faze", zh: "FaZe", en: "FaZe", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "team vitality", zh: "Vitality(小蜜蜂)", en: "Team Vitality", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "vitality", zh: "Vitality(小蜜蜂)", en: "Vitality", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "team spirit", zh: "Spirit(绿龙)", en: "Team Spirit", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "mouz", zh: "MOUZ(老鼠)", en: "MOUZ", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "astralis", zh: "Astralis(A队)", en: "Astralis", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "furia", zh: "FURIA(黑豹)", en: "FURIA", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "virtus pro", zh: "VP(白熊)", en: "Virtus.pro", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "team liquid", zh: "Liquid(液体)", en: "Team Liquid", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "cloud9", zh: "Cloud9(C9)", en: "Cloud9", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "team falcons", zh: "Falcons(猎鹰)", en: "Team Falcons", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "the mongolz", zh: "The MongolZ(蒙古队)", en: "The MongolZ", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "mongolz", zh: "The MongolZ(蒙古队)", en: "The MongolZ", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "eternal fire", zh: "Eternal Fire(永恒之火)", en: "Eternal Fire", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "tyloo", zh: "TYLOO(天禄)", en: "TYLOO", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "lynn vision", zh: "LVG(Lynn Vision)", en: "Lynn Vision", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "rare atom", zh: "RA(Rare Atom)", en: "Rare Atom", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "steel helmet", zh: "钢盔(Steel Helmet)", en: "Steel Helmet", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "ninjas in pyjamas", zh: "NIP(睡衣忍者)", en: "Ninjas in Pyjamas", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "hltv", zh: "HLTV", en: "HLTV", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "faceit", zh: "FACEIT", en: "FACEIT", ascii_word: true },
    // CS2 Maps & Always-Safe Callouts across all 9 Active Duty & Classic Maps (EN -> ZH)
    SlangGlossaryEntry { preset: "cs2", pattern: "mirage", zh: "荒漠迷城(Mirage)", en: "Mirage", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "inferno", zh: "炼狱小镇(Inferno)", en: "Inferno", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "dust2", zh: "炙热沙城2(Dust2)", en: "Dust2", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "dust ii", zh: "炙热沙城2(Dust2)", en: "Dust2", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "nuke", zh: "核子危机(Nuke)", en: "Nuke", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "anubis", zh: "阿努比斯(Anubis)", en: "Anubis", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "vertigo", zh: "殒命大厦(Vertigo)", en: "Vertigo", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "overpass", zh: "死亡游乐园(Overpass)", en: "Overpass", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "de_ancient", zh: "远古遗迹(Ancient)", en: "Ancient", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "de_train", zh: "列车停放站(Train)", en: "Train", ascii_word: true },
    // General & Mirage callouts
    SlangGlossaryEntry { preset: "cs2", pattern: "a site", zh: "A包点", en: "A site", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "b site", zh: "B包点", en: "B site", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "bombsite", zh: "包点", en: "bombsite", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "a long", zh: "A大", en: "A long", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "b long", zh: "B大", en: "B long", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "a short", zh: "A小", en: "A short", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "b short", zh: "B小", en: "B short", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "a main", zh: "A厅/A主道", en: "A main", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "b main", zh: "B主道/B厅", en: "B main", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "a apps", zh: "A二楼", en: "A apps", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "a apartments", zh: "A二楼", en: "A apartments", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "b apps", zh: "B二楼", en: "B apps", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "b apartments", zh: "B二楼", en: "B apartments", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "a ramp", zh: "A坡/A1", en: "A ramp", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "b ramp", zh: "B坡", en: "B ramp", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "a palace", zh: "A二楼/宫殿", en: "A palace", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "a balcony", zh: "A阳台", en: "A balcony", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "b balcony", zh: "B阳台", en: "B balcony", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "a heaven", zh: "A二楼/A天堂", en: "A heaven", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "b heaven", zh: "B二楼/B天堂", en: "B heaven", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "ct spawn", zh: "警家(CT出生点)", en: "CT spawn", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "t spawn", zh: "匪家(T出生点)", en: "T spawn", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "top mid", zh: "中路顶/匪中", en: "top mid", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "mid window", zh: "VIP/中路窗口", en: "mid window", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "mid doors", zh: "中门", en: "mid doors", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "mid connector", zh: "中路连接", en: "mid connector", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "a connector", zh: "A连接", en: "A connector", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "b connector", zh: "B连接", en: "B connector", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "catwalk", zh: "A小/猫道", en: "catwalk", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "underpass", zh: "下水道(VIP下)", en: "underpass", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "tetris", zh: "俄罗斯方块(A1箱子)", en: "tetris", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "firebox", zh: "火箱", en: "firebox", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "triple box", zh: "三箱", en: "triple box", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "ticket booth", zh: "警家售票厅(票亭)", en: "ticket booth", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "default plant", zh: "常规包位", en: "default plant", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "safe plant", zh: "安全包位", en: "safe plant", ascii_word: true },
    // Inferno callouts
    SlangGlossaryEntry { preset: "cs2", pattern: "top banana", zh: "香蕉道顶/木桶", en: "top banana", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "bottom banana", zh: "香蕉道底/石板", en: "bottom banana", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "half wall", zh: "半墙/石板(香蕉道)", en: "half wall", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "sandbags", zh: "沙袋(香蕉道)", en: "sandbags", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "coffins", zh: "棺材(Inferno B点)", en: "coffins", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "coffin", zh: "棺材(Inferno B点)", en: "coffin", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "newbox", zh: "三箱/新箱(Inferno B点)", en: "newbox", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "new box", zh: "三箱/新箱(Inferno B点)", en: "new box", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "first oranges", zh: "一箱(橘子箱)", en: "first oranges", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "second oranges", zh: "二箱(橘子箱)", en: "second oranges", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "boiler", zh: "锅炉房(A小)", en: "boiler", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "second mid", zh: "侧道(二中)", en: "second mid", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "alt mid", zh: "侧道(侧中)", en: "alt mid", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "mini pit", zh: "小坑(Inferno A点)", en: "mini pit", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "haystack", zh: "草车(Inferno)", en: "haystack", ascii_word: true },
    // Dust2 callouts
    SlangGlossaryEntry { preset: "cs2", pattern: "long doors", zh: "A门(Dust2)", en: "long doors", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "b doors", zh: "B门", en: "b doors", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "b tunnels", zh: "B洞", en: "B tunnels", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "upper tunnels", zh: "B洞上层(暗道)", en: "upper tunnels", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "lower tunnels", zh: "B洞下层(下水道)", en: "lower tunnels", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "b window", zh: "B窗/狗洞", en: "B window", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "xbox", zh: "X箱(中路跳A小箱)", en: "xbox", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "goose", zh: "鹅位(Dust2 A平台)", en: "goose", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "a plat", zh: "A平台", en: "A plat", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "b plat", zh: "B平台", en: "B plat", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "headshot box", zh: "爆头位", en: "headshot box", ascii_word: true },
    // Nuke callouts
    SlangGlossaryEntry { preset: "cs2", pattern: "squeaky", zh: "铁门/吱呀门", en: "squeaky", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "red box", zh: "红箱(Nuke外场)", en: "red box", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "trophy room", zh: "奖杯室(Nuke)", en: "trophy room", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "control room", zh: "控制室(Nuke B点)", en: "control room", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "decon", zh: "消毒室/小黑屋(Nuke B点)", en: "decon", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "rafters", zh: "二楼铁架(Nuke A点)", en: "rafters", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "silo", zh: "大筒/红筒(Nuke外场)", en: "silo", ascii_word: true },
    // Ancient, Anubis, Overpass, Vertigo & Train callouts
    SlangGlossaryEntry { preset: "cs2", pattern: "donut", zh: "甜甜圈(Ancient中路连接)", en: "donut", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "b cave", zh: "黑屋(Ancient B点)", en: "B cave", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "a temple", zh: "神庙(Ancient A后点)", en: "A temple", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "mid elbow", zh: "中路L位/拐角(Ancient)", en: "mid elbow", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "b canal", zh: "水下/运河(Anubis)", en: "B canal", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "e-box", zh: "电箱", en: "e-box", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "ebox", zh: "电箱", en: "ebox", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "b monster", zh: "工地/怪兽洞(Overpass B点)", en: "B monster", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "bathrooms", zh: "厕所(Overpass A中)", en: "bathrooms", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "toilets", zh: "厕所(Overpass A中)", en: "toilets", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "a fountain", zh: "喷泉(Overpass)", en: "fountain", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "a bank", zh: "银行(Overpass A后点)", en: "A bank", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "ivy", zh: "绿通(Train)", en: "ivy", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "popdog", zh: "狗洞/梯子房(Train)", en: "popdog", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "olof", zh: "奥拉夫位", en: "olof", ascii_word: true },
    // CS2 Weapons, Economy & Pro Tactics (EN -> ZH)
    SlangGlossaryEntry { preset: "cs2", pattern: "awper", zh: "狙击手(AWPer)", en: "AWPer", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "awp", zh: "大狙(AWP)", en: "AWP", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "deagle", zh: "沙鹰(Deagle)", en: "Deagle", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "m4a1-s", zh: "M4消音", en: "M4A1-S", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "m4a4", zh: "M4A4", en: "M4A4", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "usp-s", zh: "USP消音", en: "USP-S", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "mac-10", zh: "吹风机(MAC-10)", en: "MAC-10", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "mp9", zh: "MP9", en: "MP9", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "galil", zh: "加利尔", en: "Galil", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "famas", zh: "法玛斯", en: "FAMAS", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "molotov", zh: "燃烧弹/火", en: "Molotov", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "molly", zh: "燃烧弹/火", en: "molly", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "pop flash", zh: "瞬爆闪", en: "pop flash", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "flashbang", zh: "闪光弹", en: "flashbang", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "one-way smoke", zh: "单向烟", en: "one-way smoke", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "defuse kit", zh: "拆弹钳(雷钳)", en: "defuse kit", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "eco round", zh: "Eco局(经济局)", en: "eco round", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "full eco", zh: "纯Eco局", en: "full eco", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "force buy", zh: "强起局", en: "force buy", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "half buy", zh: "半起局", en: "half buy", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "full buy", zh: "全枪全弹/长枪局", en: "full buy", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "pistol round", zh: "手枪局", en: "pistol round", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "anti-eco", zh: "反Eco局", en: "anti-eco", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "gun round", zh: "长枪局", en: "gun round", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "entry fragger", zh: "突破手", en: "entry fragger", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "entry frag", zh: "突破首杀", en: "entry frag", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "lurker", zh: "自由人/断后", en: "lurker", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "igl", zh: "指挥(IGL)", en: "IGL", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "rifler", zh: "步枪手", en: "rifler", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "retake", zh: "回防", en: "retake", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "post-plant", zh: "下包后残局", en: "post-plant", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "post plant", zh: "下包后残局", en: "post-plant", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "fake plant", zh: "假下包", en: "fake plant", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "fake defuse", zh: "假拆", en: "fake defuse", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "ninja defuse", zh: "烟中偷拆/老六偷包", en: "ninja defuse", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "jiggle peek", zh: "晃身骗枪/小身位Peek", en: "jiggle peek", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "wide swing", zh: "大拉", en: "wide swing", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "ferrari peek", zh: "法拉利大拉", en: "Ferrari peek", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "dry peek", zh: "干拉", en: "dry peek", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "shoulder peek", zh: "晃肩骗枪", en: "shoulder peek", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "counter-strafe", zh: "急停", en: "counter-strafe", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "wallbang", zh: "穿墙击杀/穿点", en: "wallbang", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "noscope", zh: "盲狙", en: "noscope", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "no-scope", zh: "盲狙", en: "no-scope", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "quickscope", zh: "瞬狙", en: "quickscope", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "subtick", zh: "Subtick(子刻系统)", en: "subtick", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "trade frag", zh: "补枪", en: "trade frag", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "wallhack", zh: "透视挂", en: "wallhack", ascii_word: true },
    SlangGlossaryEntry { preset: "cs2", pattern: "aimbot", zh: "自瞄挂", en: "aimbot", ascii_word: true },
    // --- Chinese CS2 Pro Nicknames, Domestic Players, Teams & Terms (ZH -> EN) ---
    // International pro nicknames used in CN CS2 streams
    SlangGlossaryEntry { preset: "cs2", pattern: "森破", zh: "森破", en: "s1mple", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "简单男孩", zh: "简单男孩", en: "s1mple", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "载物", zh: "载物", en: "ZywOo", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "大番薯", zh: "大番薯", en: "ZywOo", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "小孩", zh: "小孩", en: "m0NESY", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "尼公子", zh: "尼公子", en: "NiKo", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "尼孩", zh: "尼孩", en: "NiKo", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "驴哥", zh: "驴哥", en: "donk", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "大表哥", zh: "大表哥", en: "karrigan", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "寒王", zh: "寒王", en: "broky", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "雨神", zh: "雨神", en: "rain", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "总监", zh: "总监", en: "Twistzz", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "阿汤哥", zh: "阿汤哥", en: "dev1ce", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "豆豆", zh: "豆豆", en: "apEX", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "火仔", zh: "火仔", en: "flameZ", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "电子哥", zh: "电子哥", en: "electroNic", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "大B哥", zh: "大B哥", en: "b1t", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "小李子", zh: "小李子", en: "Aleksib", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "旺仔", zh: "旺仔", en: "w0nderful", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "胖球", zh: "胖球", en: "Boombl4", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "冷神", zh: "冷神", en: "coldzera", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "教父", zh: "教父", en: "FalleN", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "鸡哥", zh: "鸡哥", en: "EliGE", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "呼吸哥", zh: "呼吸哥", en: "HooXi", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "点子哥", zh: "点子哥", en: "cadiaN", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "狂哥", zh: "狂哥", en: "YEKINDAR", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "狠人", zh: "狠人", en: "XANTARES", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "大壮", zh: "大壮", en: "blameF", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "魔男", zh: "魔男", en: "Magisk", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "诸葛雷武", zh: "诸葛雷武", en: "gla1ve", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "九爷", zh: "九爷", en: "Xyp9x", ascii_word: false },
    // Domestic Chinese CS2 pro players & casters nicknames (ZH -> EN)
    SlangGlossaryEntry { preset: "cs2", pattern: "小鞠", zh: "小鞠", en: "JamYoung", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "鞠神", zh: "鞠神", en: "JamYoung", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "汉堡", zh: "汉堡", en: "Jee", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "小水银", zh: "小水银", en: "Mercury", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "小默", zh: "小默", en: "Moseyuh", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "白菜", zh: "白菜", en: "Attacker", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "小鬼", zh: "小鬼", en: "Somebody", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "老帅", zh: "老帅", en: "captainMo", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "莫队长", zh: "莫队长", en: "captainMo", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "蛋总", zh: "蛋总", en: "DANK1NG", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "三叶", zh: "三叶", en: "z4kr", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "西瓜", zh: "西瓜", en: "Westmelon", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "星仔", zh: "星仔", en: "Starry", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "苏弟", zh: "苏弟", en: "C4LLM3SU3", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "钟神", zh: "钟神", en: "zhokiNg", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "老三", zh: "老三", en: "advent", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "童王", zh: "童王", en: "ChildKing", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "茄子", zh: "茄子", en: "Qiezi", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "玩机器", zh: "玩机器", en: "MachineWJQ", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "马西西", zh: "马西西", en: "MaXiXi", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "冬瓜强", zh: "冬瓜强", en: "DongGuaQiang", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "莱昂凯", zh: "莱昂凯", en: "LeonK", ascii_word: false },
    // CN team names, maps & CS2 tactical terms (ZH -> EN)
    SlangGlossaryEntry { preset: "cs2", pattern: "天禄", zh: "天禄", en: "TYLOO", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "绿龙", zh: "绿龙", en: "Team Spirit", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "小蜜蜂", zh: "小蜜蜂", en: "Team Vitality", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "黑豹", zh: "黑豹", en: "FURIA", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "猎鹰", zh: "猎鹰", en: "Team Falcons", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "钢盔", zh: "钢盔", en: "Steel Helmet", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "睡衣忍者", zh: "睡衣忍者", en: "NIP", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "荒漠迷城", zh: "荒漠迷城", en: "Mirage", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "炼狱小镇", zh: "炼狱小镇", en: "Inferno", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "炙热沙城", zh: "炙热沙城", en: "Dust2", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "核子危机", zh: "核子危机", en: "Nuke", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "远古遗迹", zh: "远古遗迹", en: "Ancient", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "阿努比斯", zh: "阿努比斯", en: "Anubis", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "殒命大厦", zh: "殒命大厦", en: "Vertigo", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "死亡游乐园", zh: "死亡游乐园", en: "Overpass", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "列车停放站", zh: "列车停放站", en: "Train", ascii_word: false },
    // Chinese CS2 Map Callouts (ZH -> EN) across all 9 competitive maps
    SlangGlossaryEntry { preset: "cs2", pattern: "香蕉道", zh: "香蕉道", en: "Banana", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "大坑", zh: "大坑", en: "Pit", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "小坑", zh: "小坑", en: "Mini Pit", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "书房", zh: "书房", en: "Library", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "锅炉房", zh: "锅炉房", en: "Boiler", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "侧道", zh: "侧道", en: "Alt Mid / Second Mid", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "棺材", zh: "棺材", en: "Coffins", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "石板", zh: "石板", en: "Half Wall", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "沙袋", zh: "沙袋", en: "Sandbags", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "草车", zh: "草车", en: "Haystack", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "马棚", zh: "马棚", en: "Balcony / Porch", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "木桶", zh: "木桶", en: "Barrels / Top Banana", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "警家", zh: "警家", en: "CT Spawn", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "匪家", zh: "匪家", en: "T Spawn", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "匪中", zh: "匪中", en: "Top Mid", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "中路连接", zh: "中路连接", en: "Mid Connector", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "A连接", zh: "A连接", en: "A Connector", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "跳台", zh: "跳台", en: "Stairs / Jungle", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "拱门", zh: "拱门", en: "Arch / Jungle", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "超市", zh: "超市", en: "Market / Kitchen", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "白车", zh: "白车", en: "Van", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "售票厅", zh: "售票厅", en: "Ticket Booth", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "票亭", zh: "票亭", en: "Ticket Booth", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "下水道", zh: "下水道", en: "Underpass", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "火箱", zh: "火箱", en: "Firebox", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "三箱", zh: "三箱", en: "Triple / Newbox", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "死点", zh: "死点", en: "Dark / Headshot", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "常规包", zh: "常规包", en: "Default Plant", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "安全包", zh: "安全包", en: "Safe Plant", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "A大", zh: "A大", en: "A Long", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "A小", zh: "A小", en: "A Short / Catwalk", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "B大", zh: "B大", en: "B Long", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "B小", zh: "B小", en: "B Short", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "A坡", zh: "A坡", en: "A Ramp", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "B坡", zh: "B坡", en: "B Ramp", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "A厅", zh: "A厅", en: "A Main", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "B厅", zh: "B厅", en: "B Main", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "A二楼", zh: "A二楼", en: "A Palace / A Apartments", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "B二楼", zh: "B二楼", en: "B Apartments", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "A门", zh: "A门", en: "Long Doors", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "B门", zh: "B门", en: "B Doors", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "B洞", zh: "B洞", en: "B Tunnels", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "暗道", zh: "暗道", en: "Upper Tunnels", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "中门", zh: "中门", en: "Mid Doors", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "狗洞", zh: "狗洞", en: "B Window / Popdog", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "X箱", zh: "X箱", en: "Xbox", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "鹅位", zh: "鹅位", en: "Goose", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "A平台", zh: "A平台", en: "A Plat", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "B平台", zh: "B平台", en: "B Plat", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "蓝车", zh: "蓝车", en: "Car (Long A)", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "外场", zh: "外场", en: "Outside (Nuke)", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "黄房", zh: "黄房", en: "Hut (Nuke)", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "铁板", zh: "铁板", en: "Ramp (Nuke)", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "铁门", zh: "铁门", en: "Squeaky", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "管道", zh: "管道", en: "Vents", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "大仓", zh: "大仓", en: "Garage (Nuke)", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "红箱", zh: "红箱", en: "Red Box (Nuke)", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "大筒", zh: "大筒", en: "Silo (Nuke)", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "三楼", zh: "三楼", en: "Heaven / Rafters (Nuke)", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "K1", zh: "K1", en: "Secret (Nuke)", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "小黑屋", zh: "小黑屋", en: "Decon / Dark", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "控制室", zh: "控制室", en: "Control Room (Nuke)", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "奖杯室", zh: "奖杯室", en: "Trophy Room (Nuke)", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "甜甜圈", zh: "甜甜圈", en: "Donut (Ancient)", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "黑屋", zh: "黑屋", en: "Cave / Dark (Ancient)", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "神庙", zh: "神庙", en: "Temple (Ancient)", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "水下", zh: "水下", en: "Water / Canals (Anubis)", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "电箱", zh: "电箱", en: "E-box", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "工地", zh: "工地", en: "Monster / Construction (Overpass)", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "厕所", zh: "厕所", en: "Bathrooms (Overpass)", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "喷泉", zh: "喷泉", en: "Fountain (Overpass)", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "气球", zh: "气球", en: "Party (Overpass)", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "绿通", zh: "绿通", en: "Ivy (Train)", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "红楼梯", zh: "红楼梯", en: "Red Stairs", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "大狙", zh: "大狙", en: "AWP", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "鸟狙", zh: "鸟狙", en: "Scout (SSG 08)", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "沙鹰", zh: "沙鹰", en: "Deagle", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "吹风机", zh: "吹风机", en: "MAC-10", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "瞬爆闪", zh: "瞬爆闪", en: "pop flash", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "单向烟", zh: "单向烟", en: "one-way smoke", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "强起", zh: "强起", en: "force buy", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "长枪局", zh: "长枪局", en: "gun round / full buy", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "手枪局", zh: "手枪局", en: "pistol round", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "保枪", zh: "保枪", en: "save weapons", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "回防", zh: "回防", en: "retake", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "干拉", zh: "干拉", en: "dry peek", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "大拉", zh: "大拉", en: "wide swing", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "急停", zh: "急停", en: "counter-strafe", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "补枪", zh: "补枪", en: "trade frag", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "假拆", zh: "假拆", en: "fake defuse", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "强拆", zh: "强拆", en: "stick the defuse", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "突破手", zh: "突破手", en: "entry fragger", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "自由人", zh: "自由人", en: "lurker", ascii_word: false },
    SlangGlossaryEntry { preset: "cs2", pattern: "包点", zh: "包点", en: "bombsite", ascii_word: false },
    // --- AI & LLM Brands, Models & Engineering Terms (EN -> ZH & ZH -> EN) ---
    SlangGlossaryEntry { preset: "ai", pattern: "claude", zh: "Claude", en: "Claude", ascii_word: true },
    SlangGlossaryEntry { preset: "ai", pattern: "anthropic", zh: "Anthropic", en: "Anthropic", ascii_word: true },
    SlangGlossaryEntry { preset: "ai", pattern: "openai", zh: "OpenAI", en: "OpenAI", ascii_word: true },
    SlangGlossaryEntry { preset: "ai", pattern: "chatgpt", zh: "ChatGPT", en: "ChatGPT", ascii_word: true },
    SlangGlossaryEntry { preset: "ai", pattern: "deepseek", zh: "DeepSeek", en: "DeepSeek", ascii_word: true },
    SlangGlossaryEntry { preset: "ai", pattern: "gemini", zh: "Gemini", en: "Gemini", ascii_word: true },
    SlangGlossaryEntry { preset: "ai", pattern: "nvidia", zh: "英伟达(NVIDIA)", en: "NVIDIA", ascii_word: true },
    SlangGlossaryEntry { preset: "ai", pattern: "huggingface", zh: "HuggingFace", en: "HuggingFace", ascii_word: true },
    SlangGlossaryEntry { preset: "ai", pattern: "open weights", zh: "开放权重", en: "open weights", ascii_word: true },
    SlangGlossaryEntry { preset: "ai", pattern: "closed source", zh: "闭源", en: "closed-source", ascii_word: true },
    SlangGlossaryEntry { preset: "ai", pattern: "fine-tuning", zh: "微调", en: "fine-tuning", ascii_word: true },
    SlangGlossaryEntry { preset: "ai", pattern: "fine tuning", zh: "微调", en: "fine-tuning", ascii_word: true },
    SlangGlossaryEntry { preset: "ai", pattern: "context window", zh: "上下文窗口", en: "context window", ascii_word: true },
    SlangGlossaryEntry { preset: "ai", pattern: "reasoning model", zh: "推理模型", en: "reasoning model", ascii_word: true },
    SlangGlossaryEntry { preset: "ai", pattern: "vibe coding", zh: "氛围编程(Vibe Coding)", en: "vibe coding", ascii_word: true },
    SlangGlossaryEntry { preset: "ai", pattern: "kv cache", zh: "KV缓存", en: "KV cache", ascii_word: true },
    SlangGlossaryEntry { preset: "ai", pattern: "vector database", zh: "向量数据库", en: "vector database", ascii_word: true },
    SlangGlossaryEntry { preset: "ai", pattern: "hallucination", zh: "大模型幻觉", en: "hallucination", ascii_word: true },
    SlangGlossaryEntry { preset: "ai", pattern: "quantization", zh: "量化", en: "quantization", ascii_word: true },
    SlangGlossaryEntry { preset: "ai", pattern: "distillation", zh: "蒸馏", en: "distillation", ascii_word: true },
    SlangGlossaryEntry { preset: "ai", pattern: "inference", zh: "推理", en: "inference", ascii_word: true },
    SlangGlossaryEntry { preset: "ai", pattern: "agentic", zh: "智能体/自主代理", en: "agentic", ascii_word: true },
    SlangGlossaryEntry { preset: "ai", pattern: "embeddings", zh: "向量嵌入", en: "embeddings", ascii_word: true },
    SlangGlossaryEntry { preset: "ai", pattern: "rlhf", zh: "RLHF(人类反馈强化学习)", en: "RLHF", ascii_word: true },
    SlangGlossaryEntry { preset: "ai", pattern: "rag", zh: "RAG(检索增强生成)", en: "RAG", ascii_word: true },
    SlangGlossaryEntry { preset: "ai", pattern: "mcp", zh: "MCP(模型上下文协议)", en: "MCP", ascii_word: true },
    SlangGlossaryEntry { preset: "ai", pattern: "moe", zh: "MoE(混合专家模型)", en: "MoE", ascii_word: true },
    SlangGlossaryEntry { preset: "ai", pattern: "mla", zh: "多头潜在注意力(MLA)", en: "MLA", ascii_word: true },
    SlangGlossaryEntry { preset: "ai", pattern: "fp8", zh: "FP8低精度", en: "FP8", ascii_word: true },
    SlangGlossaryEntry { preset: "ai", pattern: "tpu", zh: "TPU", en: "TPU", ascii_word: true },
    SlangGlossaryEntry { preset: "ai", pattern: "lora", zh: "LoRA微调", en: "LoRA", ascii_word: true },
    SlangGlossaryEntry { preset: "ai", pattern: "ttft", zh: "首字延迟(TTFT)", en: "TTFT", ascii_word: true },
    SlangGlossaryEntry { preset: "ai", pattern: "vram", zh: "显存(VRAM)", en: "VRAM", ascii_word: true },
    SlangGlossaryEntry { preset: "ai", pattern: "high-flyer", zh: "幻方量化", en: "High-Flyer Quant", ascii_word: true },
    SlangGlossaryEntry { preset: "ai", pattern: "semianalysis", zh: "SemiAnalysis", en: "SemiAnalysis", ascii_word: true },
    SlangGlossaryEntry { preset: "ai", pattern: "epoch ai", zh: "Epoch AI", en: "Epoch AI", ascii_word: true },
    SlangGlossaryEntry { preset: "ai", pattern: "antigravity", zh: "Antigravity", en: "Antigravity", ascii_word: true },
    SlangGlossaryEntry { preset: "ai", pattern: "codex", zh: "Codex", en: "Codex", ascii_word: true },
    // Finance & quant terms
    SlangGlossaryEntry { preset: "finance", pattern: "high-flyer", zh: "幻方量化", en: "High-Flyer Quant", ascii_word: true },
    SlangGlossaryEntry { preset: "finance", pattern: "幻方量化", zh: "幻方量化", en: "High-Flyer Quant", ascii_word: false },
    // Chinese AI terms (ZH -> EN)
    SlangGlossaryEntry { preset: "ai", pattern: "幻方量化", zh: "幻方量化", en: "High-Flyer Quant", ascii_word: false },
    SlangGlossaryEntry { preset: "ai", pattern: "英伟达", zh: "英伟达", en: "NVIDIA", ascii_word: false },
    SlangGlossaryEntry { preset: "ai", pattern: "大模型", zh: "大模型", en: "LLM", ascii_word: false },
    SlangGlossaryEntry { preset: "ai", pattern: "开放权重", zh: "开放权重", en: "open weights", ascii_word: false },
    SlangGlossaryEntry { preset: "ai", pattern: "闭源", zh: "闭源", en: "closed-source", ascii_word: false },
    SlangGlossaryEntry { preset: "ai", pattern: "微调", zh: "微调", en: "fine-tuning", ascii_word: false },
    SlangGlossaryEntry { preset: "ai", pattern: "蒸馏", zh: "蒸馏", en: "distillation", ascii_word: false },
    SlangGlossaryEntry { preset: "ai", pattern: "上下文窗口", zh: "上下文窗口", en: "context window", ascii_word: false },
    SlangGlossaryEntry { preset: "ai", pattern: "智能体", zh: "智能体", en: "AI agent", ascii_word: false },
    SlangGlossaryEntry { preset: "ai", pattern: "多模态", zh: "多模态", en: "multimodal", ascii_word: false },
    SlangGlossaryEntry { preset: "ai", pattern: "强化学习", zh: "强化学习", en: "reinforcement learning", ascii_word: false },
    SlangGlossaryEntry { preset: "ai", pattern: "预训练", zh: "预训练", en: "pre-training", ascii_word: false },
    SlangGlossaryEntry { preset: "ai", pattern: "算力", zh: "算力", en: "compute", ascii_word: false },
    SlangGlossaryEntry { preset: "ai", pattern: "显存", zh: "显存", en: "VRAM", ascii_word: false },
];

/// CS2 map callouts that overlap with everyday English nouns (`window`, `banana`, `pit`, `stairs`,
/// `jungle`, `library`, `secret`, `hut`, `heaven`, `cave`, `temple`, `monster`, etc.).
/// These ONLY activate when the sentence already contains CS2 gameplay/broadcast context,
/// guaranteeing 100% authentic map-callout translation during matches with ZERO false positives
/// on everyday videos!
const CS2_CONTEXT_CALLOUTS: &[(&str, &str)] = &[
    // Mirage
    ("connector", "连接(Connector)"),
    ("window", "VIP/中路窗口"),
    ("jungle", "拱门/跳台(Jungle)"),
    ("stairs", "VIP台/跳台(Stairs)"),
    ("palace", "A二楼/宫殿(Palace)"),
    ("market", "超市(B小超市)"),
    ("kitchen", "超市/厨房(Market)"),
    ("bench", "长椅/白车后(Bench)"),
    ("van", "白车(B点面包车)"),
    ("ticket", "票亭/售票厅(Ticket)"),
    ("chair", "中路椅子位(Chair)"),
    // Inferno
    ("banana", "香蕉道(Banana)"),
    ("pit", "大坑(Pit)"),
    ("library", "书房(Library)"),
    ("arches", "拱门(Arch)"),
    ("arch", "拱门(Arch)"),
    ("graveyard", "墓地(Inferno A点)"),
    ("balcony", "阳台/马棚(Balcony)"),
    ("apartments", "二楼(Apps)"),
    ("apps", "二楼(Apps)"),
    ("quad", "四箱/大箱(Quad)"),
    ("ruins", "警家教堂/废墟(Ruins)"),
    ("church", "教堂(Ruins)"),
    ("logs", "木堆/原木(Logs)"),
    ("barrels", "木桶/油桶位(Barrels)"),
    // Dust2 / General
    ("tunnels", "B洞(Tunnels)"),
    ("tuns", "B洞(Tunnels)"),
    ("elevator", "双架位(Elevator)"),
    ("ramp", "坡/斜坡(Ramp)"),
    ("long", "大道(Long)"),
    ("short", "小道(Short)"),
    // Nuke
    ("secret", "秘密通道(K1)"),
    ("vents", "管道(Vents)"),
    ("vent", "管道(Vent)"),
    ("hut", "黄房(Nuke Hut)"),
    ("heaven", "二楼/三楼(Heaven)"),
    ("hell", "一楼/天堂下(Hell)"),
    ("garage", "大仓(Nuke外场)"),
    ("outside", "外场(Nuke)"),
    ("lobby", "大厅(Nuke Lobby)"),
    ("mini", "正门/铁门旁(Mini)"),
    // Ancient / Anubis / Overpass / Vertigo / Train
    ("cave", "黑屋(Ancient B点)"),
    ("temple", "神庙(Ancient A后点)"),
    ("cheetah", "豹子位(Ancient)"),
    ("jaguar", "豹子位(Ancient)"),
    ("elbow", "L位/拐角(Elbow)"),
    ("canal", "水下/运河(Anubis)"),
    ("canals", "水下/运河(Anubis)"),
    ("water", "水下(Anubis/Overpass)"),
    ("monster", "工地/怪兽洞(Overpass B点)"),
    ("fountain", "喷泉(Overpass)"),
    ("party", "气球/派对(Overpass)"),
    ("bank", "银行(Overpass A后点)"),
    ("truck", "卡车(Overpass)"),
    ("scaffold", "脚手架(Vertigo)"),
    ("sandbag", "沙袋(Sandbag)"),
    ("dark", "死点/小黑屋(Dark)"),
];

/// Russian CS2 callouts, weapons, tactics, teams & pro player spellings (`ru -> zh`).
/// Matched via Cyrillic word-start stem (allows 0..=3 Russian case inflection letters)
/// ONLY when the sentence actually contains Cyrillic — 0ns overhead on non-Russian streams!
const CS2_RU_TO_ZH: &[(&str, &str)] = &[
    // Pro players & CIS teams (Russian phonetic spellings)
    ("донк", "donk(驴哥)"),
    ("симпл", "s1mple(森破)"),
    ("монеси", "m0NESY(小孩)"),
    ("зайву", "ZywOo(载物)"),
    ("нико", "NiKo(尼公子)"),
    ("ропз", "ropz(罗宾)"),
    ("широ", "sh1ro"),
    ("кэрриган", "karrigan(大表哥)"),
    ("керриган", "karrigan(大表哥)"),
    ("броки", "broky(寒王)"),
    ("чоппер", "chopper"),
    ("мэджикс", "magixx"),
    ("зонтикс", "zont1x"),
    ("электроник", "electroNic(电子哥)"),
    ("бумыч", "Boombl4(胖球)"),
    ("джейм", "Jame(保枪教父)"),
    ("спирит", "Spirit(绿龙)"),
    ("нави", "NAVI"),
    ("виталити", "Vitality(小蜜蜂)"),
    ("фейз", "FaZe"),
    ("мауз", "MOUZ(老鼠)"),
    ("виртус", "VP(白熊)"),
    ("астралис", "Astralis(A队)"),
    ("тайлу", "TYLOO(天禄)"),
    // Iconic Russian CS2 map callouts (Mirage / Inferno / Dust2 / Nuke / Ancient / Overpass / Train)
    ("банан", "香蕉道(Banana)"),
    ("коннектор", "连接(Connector)"),
    ("окн", "VIP/中路窗口"),
    ("джангл", "拱门/跳台(Jungle)"),
    ("лестниц", "VIP台/跳台(Stairs)"),
    ("ковр", "二楼(Apps)"),
    ("апарт", "二楼(Apps)"),
    ("палас", "A二楼/宫殿(Palace)"),
    ("маркет", "超市(Market)"),
    ("кухн", "超市/厨房(Market)"),
    ("тетрис", "俄罗斯方块(Tetris)"),
    ("андерпас", "下水道(Underpass)"),
    ("андер", "下水道(Underpass)"),
    ("зиг", "A小/猫道(Catwalk)"),
    ("шорт", "A小/B小(Short)"),
    ("лонг", "A大/B大(Long)"),
    ("мид", "中路(Mid)"),
    ("ям", "大坑(Pit)"),
    ("библиотек", "书房(Library)"),
    ("арк", "拱门(Arch)"),
    ("гробы", "棺材(Coffins)"),
    ("гроб", "棺材(Coffins)"),
    ("песк", "沙袋(Sandbags)"),
    ("бойлер", "锅炉房(Boiler)"),
    ("темк", "B洞/暗道(Tunnels)"),
    ("тоннел", "B洞(Tunnels)"),
    ("рамп", "A坡/铁板(Ramp)"),
    ("мейн", "A厅/正门(Main)"),
    ("сикрет", "秘密通道(K1)"),
    ("будк", "黄房(Nuke Hut)"),
    ("девятк", "二楼/三楼(Heaven)"),
    ("хевен", "二楼/天堂(Heaven)"),
    ("вент", "管道(Vents)"),
    ("улиц", "外场(Nuke Outside)"),
    ("пончик", "甜甜圈(Ancient Donut)"),
    ("кейв", "黑屋(Ancient Cave)"),
    ("темпл", "神庙(Ancient Temple)"),
    ("монстр", "工地/怪兽洞(Overpass Monster)"),
    ("туалет", "厕所(Overpass Bathrooms)"),
    ("зелен", "绿通(Train Ivy)"),
    ("плент", "包点(Bombsite)"),
    ("спавн", "出生点(家)"),
    // Russian CS2 weapons, utility & pro comms slang
    ("авик", "大狙(AWP)"),
    ("авп", "大狙(AWP)"),
    ("дигл", "沙鹰(Deagle)"),
    ("калаш", "AK-47"),
    ("эмк", "M4"),
    ("флешк", "闪光弹"),
    ("флеш", "闪光弹"),
    ("смок", "烟雾弹"),
    ("молик", "燃烧弹/火"),
    ("хаешк", "高爆手雷(HE)"),
    ("эко", "Eco局(经济局)"),
    ("форс", "强起局(Force buy)"),
    ("пистолетк", "手枪局"),
    ("клатч", "残局(Clutch)"),
    ("ретейк", "回防(Retake)"),
    ("размен", "补枪(Trade)"),
    ("сейв", "保枪(Save)"),
    ("дефуз", "拆包(Defuse)"),
    ("фейк", "假打/假拆(Fake)"),
    ("инф", "报点/信息"),
    ("пика", "Peek/拉枪"),
    ("раш", "Rush/快攻"),
    ("люрк", "自由人/断后(Lurk)"),
    ("буст", "双架(Boost)"),
    ("ванвей", "单向烟(One-way)"),
    ("эйс", "五杀(ACE)"),
];

fn contains_cyrillic(text: &str) -> bool {
    text.chars().any(|c| ('\u{0400}'..='\u{04FF}').contains(&c))
}

/// Matches a lowercase Russian stem starting on a word boundary and allowing up to 3 trailing
/// Cyrillic case-inflection characters (e.g. stem `"банан"` matches `"банан"`, `"банане"`, `"банана"`).
fn contains_cyrillic_stem(haystack_lower: &str, stem: &str) -> bool {
    let mut start = 0;
    while let Some(rel) = haystack_lower[start..].find(stem) {
        let pos = start + rel;
        let left_ok = haystack_lower[..pos]
            .chars()
            .next_back()
            .map(|c| !c.is_alphanumeric())
            .unwrap_or(true);
        if left_ok {
            let after = &haystack_lower[pos + stem.len()..];
            let mut trailing = 0usize;
            let mut word_ok = true;
            for ch in after.chars() {
                if ch.is_alphanumeric() {
                    trailing += 1;
                    if trailing > 3 {
                        word_ok = false;
                        break;
                    }
                } else {
                    break;
                }
            }
            if word_ok {
                return true;
            }
        }
        let step = haystack_lower[pos..]
            .chars()
            .next()
            .map(char::len_utf8)
            .unwrap_or(1);
        start = pos + step;
    }
    false
}

fn has_cs2_sentence_context(lower: &str) -> bool {
    const SIGNALS: &[&str] = &[
        "cs2", "counter-strike", "mirage", "inferno", "dust2", "nuke", "ancient", "anubis",
        "overpass", "vertigo", "train", "awp", "awping", "ak", "ak47", "m4", "deagle", "glock",
        "usp", "smoke", "smokes", "smoked", "smoking", "flash", "flashed", "flashing", "molly",
        "molotov", "nade", "grenade", "peek", "peeks", "peeking", "swing", "swings", "plant",
        "planted", "planting", "defuse", "defusing", "bomb", "c4", "site", "bombsite", "spawn",
        "mid", "clutch", "eco", "retake", "rotate", "rotates", "rotating", "ct", "cts", "t-side",
        "ct-side", "pistol", "frag", "frags", "headshot", "entry", "lurk", "lurking", "flank",
        "flanking", "boost", "boosted", "trade", "traded", "spray", "navi", "faze", "vitality",
        "spirit", "g2", "mouz", "astralis", "furia", "liquid", "falcons", "mongolz", "tyloo",
        "lvg", "s1mple", "zywoo", "donk", "m0nesy", "monesy", "niko", "ropz", "karrigan",
        "broky", "jamyoung", "z4kr", "westmelon", "hltv", "faceit",
    ];
    SIGNALS.iter().any(|sig| contains_ascii_word_phrase(lower, sig))
}

fn contains_ascii_word_phrase(haystack_lower: &str, needle_lower: &str) -> bool {
    let bytes = haystack_lower.as_bytes();
    let nlen = needle_lower.len();
    if nlen == 0 || nlen > bytes.len() {
        return false;
    }
    let mut start = 0;
    while let Some(rel) = haystack_lower[start..].find(needle_lower) {
        let pos = start + rel;
        let left_ok = pos == 0 || !bytes[pos - 1].is_ascii_alphanumeric();
        let end = pos + nlen;
        let right_ok = end == bytes.len() || !bytes[end].is_ascii_alphanumeric();
        if left_ok && right_ok {
            return true;
        }
        start = pos + 1;
    }
    false
}

/// Zero-overhead selective slang glossary matcher for live translation:
/// Scans `source_text` in microseconds and returns compact inline glossary hints ONLY when
/// actual livestream/gaming/VTuber slang terms appear (returns `None` on ordinary sentences,
/// adding 0 extra tokens and 0ms latency!).
pub fn match_slang_glossary_hints(
    source_text: &str,
    target_lang: &str,
    enabled_presets: &[String],
) -> Option<String> {
    if enabled_presets.is_empty() || source_text.trim().is_empty() {
        return None;
    }
    let has_memes = enabled_presets.iter().any(|p| p == "livestream_memes");
    let has_gaming = has_memes || enabled_presets.iter().any(|p| p == "gaming");
    let has_cs2 = enabled_presets.iter().any(|p| p == "cs2");
    let has_ai = enabled_presets.iter().any(|p| p == "ai");
    let has_vtuber = enabled_presets.iter().any(|p| p == "vtuber_acg");
    let has_geo = enabled_presets.iter().any(|p| p == "geo_resources");
    let has_places = enabled_presets.iter().any(|p| p == "world_places");
    if !has_memes && !has_gaming && !has_cs2 && !has_ai && !has_vtuber && !has_geo && !has_places {
        return None;
    }

    let tgt_zh = target_lang.eq_ignore_ascii_case("zh") || target_lang.eq_ignore_ascii_case("zh-cn");
    let tgt_en = target_lang.eq_ignore_ascii_case("en");
    if !tgt_zh && !tgt_en {
        return None;
    }

    let lower = source_text.to_lowercase();
    let mut matched: Vec<String> = Vec::with_capacity(6);
    let mut matched_patterns: Vec<&str> = Vec::with_capacity(6);
    for entry in SLANG_GLOSSARY {
        let active = match entry.preset {
            "livestream_memes" => has_memes,
            "gaming" => has_gaming,
            "cs2" => has_cs2,
            "ai" => has_ai,
            "vtuber_acg" => has_vtuber,
            "geo_resources" => has_geo,
            "world_places" => has_places,
            _ => false,
        };
        if !active {
            continue;
        }
        // Only match EN->ZH entries when targeting Chinese, and ZH->EN entries when targeting English.
        if tgt_zh && !entry.ascii_word {
            continue;
        }
        if tgt_en && entry.ascii_word {
            continue;
        }
        let hit = if entry.ascii_word {
            contains_ascii_word_phrase(&lower, entry.pattern)
        } else {
            source_text.contains(entry.pattern)
        };
        if hit {
            let rendered = if tgt_zh { entry.zh } else { entry.en };
            matched.push(format!("{}={}", entry.pattern, rendered));
            matched_patterns.push(entry.pattern);
            if matched.len() >= 6 {
                break;
            }
        }
    }

    // Tier B: CS2 context-gated map callouts (EN -> ZH) so everyday nouns like
    // `banana`, `window`, `connector`, `jungle`, `stairs`, `pit`, `library`, `secret`, `hut`
    // translate into authentic CS2 callouts during matches with ZERO false positives elsewhere.
    if has_cs2 && tgt_zh && matched.len() < 6 && (!matched.is_empty() || has_cs2_sentence_context(&lower)) {
        for &(pat, zh_val) in CS2_CONTEXT_CALLOUTS {
            if matched.len() >= 6 {
                break;
            }
            // Skip if a more specific phrase containing this word (e.g. "a palace" vs "palace") already matched
            if matched_patterns.iter().any(|p| *p == pat || p.contains(pat)) {
                continue;
            }
            if contains_ascii_word_phrase(&lower, pat) {
                matched.push(format!("{pat}={zh_val}"));
                matched_patterns.push(pat);
            }
        }
    }

    // Tier C: Russian CS2 callouts, pro player spellings & CIS voice-comms slang (RU -> ZH).
    // Fast-skipped in nanoseconds unless the sentence actually contains Cyrillic letters!
    if has_cs2 && tgt_zh && matched.len() < 6 && contains_cyrillic(&lower) {
        for &(stem, zh_val) in CS2_RU_TO_ZH {
            if matched.len() >= 6 {
                break;
            }
            if matched_patterns.iter().any(|p| *p == stem || p.starts_with(stem) || stem.starts_with(*p)) {
                continue;
            }
            if contains_cyrillic_stem(&lower, stem) {
                matched.push(format!("{stem}={zh_val}"));
                matched_patterns.push(stem);
            }
        }
    }

    if matched.is_empty() {
        None
    } else {
        Some(matched.join("; "))
    }
}

/// Compose a concise Whisper `initial_prompt` (kept safely under ~180 tokens so
/// Whisper's 224-token prompt window is never silently truncated).
pub fn build_whisper_initial_prompt(
    selected_presets: &[String],
    custom_hotwords: &str,
    source_lang: &str,
) -> String {
    let mut terms: Vec<String> = Vec::new();
    let mut seen = std::collections::HashSet::new();

    for raw in custom_hotwords.split(|c: char| c == ',' || c == '，' || c == '\n' || c == ';') {
        let t = raw.trim();
        if !t.is_empty() && seen.insert(t.to_lowercase()) {
            terms.push(t.to_string());
        }
    }

    // Round-robin across selected presets so every checked domain contributes top terms.
    let preset_lists: Vec<Vec<&str>> = selected_presets
        .iter()
        .filter_map(|id| PRESET_HOTWORDS.iter().find(|p| p.id == id))
        .map(|p| p.terms.split(',').map(str::trim).filter(|s| !s.is_empty()).collect())
        .collect();
    let max_len = preset_lists.iter().map(Vec::len).max().unwrap_or(0);
    for idx in 0..max_len {
        for list in &preset_lists {
            if let Some(&t) = list.get(idx) {
                if seen.insert(t.to_lowercase()) {
                    terms.push(t.to_string());
                }
            }
        }
    }

    // When targeting Russian (`ru`), filter out CJK/Kana/Hangul terms so Whisper-Small
    // is never pulled toward Japanese/Chinese during Russian speech!
    if source_lang.eq_ignore_ascii_case("ru") {
        terms.retain(|t| {
            !t.chars().any(|c| {
                ('\u{3040}'..='\u{30FF}').contains(&c)
                    || ('\u{FF65}'..='\u{FF9F}').contains(&c)
                    || ('\u{4E00}'..='\u{9FFF}').contains(&c)
                    || ('\u{AC00}'..='\u{D7AF}').contains(&c)
            })
        });
    }

    // Keep hotword list compact (56 terms, ~100 tokens) so EVERY checked domain contributes up to
    // 7 flagship brand/model names (Gemini, DeepSeek, Claude, OpenAI, Anthropic, ChatGPT,
    // 幻方量化, s1mple, ZywOo, donk) while leaving >120 tokens of Whisper's 224-token prompt window
    // for rolling live context!
    terms.truncate(56);

    // Never put decoy example numbers (like "100, 3.5%") in initial_prompt — Whisper treats
    // initial_prompt as literal prior transcript tokens and small models hallucinate those digits!
    if terms.is_empty() {
        return match source_lang {
            "zh" => "以下是普通话简体中文对话。".to_string(),
            "ru" => "Разговор на русском языке.".to_string(),
            _ => String::new(),
        };
    }

    match source_lang {
        "zh" => format!("以下是普通话简体中文对话，常用词：{}", terms.join("、")),
        "en" => format!("Keywords: {}", terms.join(", ")),
        "ja" => format!("日本語の会話、用語：{}", terms.join("、")),
        "ru" => format!("Разговор на русском языке, термины: {}", terms.join(", ")),
        _ => terms.join(", "),
    }
}

/// Case-insensitive ASCII word-boundary replacement helper (preserves UTF-8 cleanly).
fn replace_ascii_word_ci(input: &str, needle_lower: &str, replacement: &str) -> String {
    let lower = input.to_lowercase();
    let nlen = needle_lower.len();
    if nlen == 0 || !lower.contains(needle_lower) {
        return input.to_string();
    }
    // Only safe to index `input` by `lower` byte offsets when both have identical length
    // (true for ASCII / CJK / Cyrillic strings without multi-byte case expansions like ß/İ).
    if lower.len() != input.len() {
        return input.to_string();
    }
    let bytes = lower.as_bytes();
    let mut out = String::with_capacity(input.len() + 8);
    let mut cursor = 0usize;
    while let Some(rel) = lower[cursor..].find(needle_lower) {
        let pos = cursor + rel;
        let end = pos + nlen;
        let left_ok = pos == 0 || !bytes[pos - 1].is_ascii_alphanumeric();
        let right_ok = end == bytes.len() || !bytes[end].is_ascii_alphanumeric();
        if left_ok && right_ok {
            out.push_str(&input[cursor..pos]);
            out.push_str(replacement);
            cursor = end;
        } else {
            let next_step = input[pos..].chars().next().map(char::len_utf8).unwrap_or(1);
            out.push_str(&input[cursor..pos + next_step]);
            cursor = pos + next_step;
        }
    }
    out.push_str(&input[cursor..]);
    out
}

fn contains_cjk(text: &str) -> bool {
    text.chars().any(|c| ('\u{4E00}'..='\u{9FFF}').contains(&c))
}

fn has_ai_context_signal(text: &str, recent_context: &[String]) -> bool {
    const EN_SIGNALS: &[&str] = &[
        "ai", "llm", "llms", "openai", "anthropic", "chatgpt", "gpt", "claude", "gemini",
        "deepseek", "cursor", "grok", "llama", "qwen", "sonnet", "opus", "haiku", "chatbot",
        "prompt", "token", "tokens", "agent", "agents", "model", "models", "api", "coding",
        "benchmark", "weights", "inference", "nvidia", "gpu", "mcp", "rag", "tpu", "h100", "h800",
        "moe", "mla", "fp8", "codex", "antigravity", "orchestrator", "transformer", "semianalysis",
        "epoch ai", "high-flyer", "deept", "dep seek", "deep sick", "anthrop", "anthropec",
        "chgpt", "gmany", "jephnai",
    ];
    const ZH_SIGNALS: &[&str] = &[
        "大模型", "人工智能", "开源", "闭源", "英伟达", "算力", "模型", "智能体", "推理", "微调",
        "提示词", "编程", "代码", "幻方量化", "换方量化", "显存", "显卡", "强化学习", "预训练",
        "多模态", "谷歌", "芯片", "参数", "训练", "算法", "神经网络", "架构", "上下文",
    ];
    let check = |s: &str| {
        let lower = s.to_lowercase();
        EN_SIGNALS.iter().any(|k| contains_ascii_word_phrase(&lower, k))
            || ZH_SIGNALS.iter().any(|k| s.contains(k))
    };
    check(text) || recent_context.iter().any(|c| check(c))
}

/// Replaces standalone ASCII `"cloud"` with `"Claude"` in Chinese AI speech while preserving
/// genuine cloud infrastructure phrases (`Google Cloud`, `Cloudflare`, `cloud computing`, etc.).
fn replace_cjk_context_cloud(input: &str) -> String {
    let lower = input.to_lowercase();
    if lower.len() != input.len() || !lower.contains("cloud") {
        return input.to_string();
    }
    const NEXT_INFRA_WORDS: &[&str] = &[
        "computing", "storage", "native", "platform", "service", "services", "server", "servers",
        "drive", "flare", "hosting", "infra", "infrastructure",
    ];
    const PREV_INFRA_WORDS: &[&str] = &[
        "google", "alibaba", "ali", "aws", "azure", "tencent", "oracle", "ibm", "huawei",
        "private", "public", "hybrid", "multi",
    ];
    let bytes = lower.as_bytes();
    let mut out = String::with_capacity(input.len() + 8);
    let mut cursor = 0usize;
    while let Some(rel) = lower[cursor..].find("cloud") {
        let pos = cursor + rel;
        let end = pos + 5;
        let left_ok = pos == 0 || !bytes[pos - 1].is_ascii_alphanumeric();
        let right_ok = end == bytes.len() || !bytes[end].is_ascii_alphanumeric();
        if left_ok && right_ok {
            let before_trim = lower[..pos].trim_end();
            let prev_word = before_trim
                .rsplit(|c: char| !c.is_ascii_alphanumeric())
                .next()
                .unwrap_or("");
            let after_trim = lower[end..].trim_start();
            let next_word = after_trim
                .split(|c: char| !c.is_ascii_alphanumeric())
                .next()
                .unwrap_or("");
            if !PREV_INFRA_WORDS.contains(&prev_word) && !NEXT_INFRA_WORDS.contains(&next_word) {
                out.push_str(&input[cursor..pos]);
                out.push_str("Claude");
                cursor = end;
                continue;
            }
        }
        let next_step = input[pos..].chars().next().map(char::len_utf8).unwrap_or(1);
        out.push_str(&input[cursor..pos + next_step]);
        cursor = pos + next_step;
    }
    out.push_str(&input[cursor..]);
    out
}

/// Zero-overhead post-ASR phonetic repair for notorious SenseVoice / Whisper-Small AI & Quant
/// misrecognitions observed in real streams (e.g. `jim奶`/`ja奶`/`Gmany`/`Jephnai` -> `Gemini`,
/// `换方量化` -> `幻方量化`, `deept`/`dep seek` -> `DeepSeek`, `暗rop`/`Anthropec` -> `Anthropic`,
/// and AI-context-gated `cloud` -> `Claude` / `dept` -> `DeepSeek` without ever breaking
/// `"cloud computing"` or `"Google Cloud"`!).
pub fn repair_domain_asr_typos(
    text: &str,
    recent_context: &[String],
    enabled_presets: &[String],
) -> String {
    let has_ai = enabled_presets.iter().any(|p| p == "ai");
    let has_finance = enabled_presets.iter().any(|p| p == "finance");
    if text.trim().is_empty() || (!has_ai && !has_finance) {
        return text.to_string();
    }
    let mut s = text.to_string();

    // Shared Finance + AI unambiguous quant firm phonetic manglings
    for (bad, good) in [
        ("换方量化", "幻方量化"),
        ("幻方量画", "幻方量化"),
        ("换方量画", "幻方量化"),
        ("幻方亮化", "幻方量化"),
    ] {
        if s.contains(bad) {
            s = s.replace(bad, good);
        }
    }

    if !has_ai {
        return s;
    }

    // 1) Always-safe unambiguous AI phonetic manglings (longest patterns first)
    for (bad, good) in [
        ("anttic gravityity", "Antigravity"),
        ("anttic gravity", "Antigravity"),
        ("antig gravity", "Antigravity"),
        ("ant gravityvity", "Antigravity"),
        ("ant t gravity", "Antigravity"),
        ("NT gravity", "Antigravity"),
        ("MT gravity", "Antigravity"),
        ("antgraed", "Antigravity"),
        ("cloud三ate", "Claude Sonnet"),
        ("cloudsonnet", "Claude Sonnet"),
        ("cloudgp", "Claude和GPT"),
        ("git upub", "GitHub"),
        ("一poach AI", "Epoch AI"),
        ("s面 analysis", "SemiAnalysis"),
        ("暗rop", "Anthropic"),
        ("安索皮克", "Anthropic"),
        ("安斯罗皮克", "Anthropic"),
        ("开源III", "开源AI"),
        ("开源II", "开源AI"),
        ("开源 III", "开源AI"),
        ("开源 II", "开源AI"),
        ("金伟达", "英伟达"),
        ("金伟他", "英伟达"),
        ("英美达", "英伟达"),
        ("迪普西克", "DeepSeek"),
        ("jim奶", "Gemini"),
        ("Jim奶", "Gemini"),
        ("ja奶", "Gemini"),
        ("Ja奶", "Gemini"),
        ("杰米尼", "Gemini"),
        ("杰米奈", "Gemini"),
        ("烧蒜里", "烧算力"),
        ("显塔小石", "显卡小时"),
        ("显塔", "显卡"),
    ] {
        if s.contains(bad) {
            s = s.replace(bad, good);
        }
    }
    for (bad, good) in [
        ("octra setting", "Orchestrator setting"),
        ("open airgpt", "OpenAI GPT"),
        ("epoch ai", "Epoch AI"),
        ("semi analysis", "SemiAnalysis"),
        ("hugging face", "HuggingFace"),
        ("jam nice", "Gemini"),
        ("jam night", "Gemini"),
        ("jamna", "Gemini"),
        ("jephnai", "Gemini"),
        ("gmany", "Gemini"),
        ("dep seek", "DeepSeek"),
        ("deep sick", "DeepSeek"),
        ("deept", "DeepSeek"),
        ("deep seek", "DeepSeek"),
        ("astropik", "Anthropic"),
        ("anthropropic", "Anthropic"),
        ("anthrop pick", "Anthropic"),
        ("anthropec", "Anthropic"),
        ("anthrop", "Anthropic"),
        ("asrop", "Anthropic"),
        ("chagivity", "ChatGPT"),
        ("transgvt", "ChatGPT"),
        ("chatgvt", "ChatGPT"),
        ("chgpt", "ChatGPT"),
        ("chat gbt", "ChatGPT"),
        ("chat gpt", "ChatGPT"),
        ("openen ai", "OpenAI"),
        ("open ai", "OpenAI"),
        ("codedex", "Codex"),
        ("codeex", "Codex"),
        ("codeax", "Codex"),
        ("solinet", "Sonnet"),
        ("oxtrator", "Orchestrator"),
        ("octrator", "Orchestrator"),
        ("claud", "Claude"),
        ("apii", "API"),
        ("fp8", "FP8"),
        ("moe", "MoE"),
        ("gcp", "GCP"),
    ] {
        s = replace_ascii_word_ci(&s, bad, good);
    }

    // 2) AI-context-gated repairs (never touch unrelated everyday speech or cloud computing)
    if has_ai_context_signal(&s, recent_context) {
        let has_cjk = contains_cjk(&s);
        for (bad, good) in [
            ("克劳德", "Claude"),
            ("多么太", "多模态"),
            ("骨歌", "谷歌"),
            ("谷哥", "谷歌"),
            ("谷骼", "谷歌"),
            ("googled的", "Google的"),
            ("蒜里", "算力"),
            ("ge主要跑", "Gemini主要跑"),
            ("gei跟", "Gemini跟"),
            ("gei和", "Gemini和"),
            ("gei与", "Gemini与"),
            ("gei的", "Gemini的"),
            ("gei在", "Gemini在"),
            ("gei强", "Gemini强"),
            ("lamar尔", "Llama"),
            ("喇妈", "Llama"),
        ] {
            if s.contains(bad) {
                s = s.replace(bad, good);
            }
        }
        if has_cjk && s.contains("rG") {
            s = s.replace("rG", "RAG");
        }
        s = replace_ascii_word_ci(&s, "clawed", "Claude");
        for (bad, good) in [
            ("anti gravity", "Antigravity"),
            ("ntgraph", "Antigravity"),
            ("meta lamar", "Meta Llama"),
            ("deep six", "DeepSeek"),
            ("open eye", "OpenAI"),
            ("octra", "Orchestrator"),
            ("cloud sonnet", "Claude Sonnet"),
            ("cloud opus", "Claude Opus"),
            ("cloud haiku", "Claude Haiku"),
            ("cloud code", "Claude Code"),
            ("cloud desktop", "Claude Desktop"),
            ("cloud ai", "Claude AI"),
            ("cloud 3", "Claude 3"),
            ("cloud 4", "Claude 4"),
            ("actually cloud", "actually Claude"),
            ("was cloud", "was Claude"),
            ("use cloud", "use Claude"),
            ("using cloud", "using Claude"),
            ("ask cloud", "ask Claude"),
            ("asking cloud", "asking Claude"),
            ("try cloud", "try Claude"),
            ("trying cloud", "trying Claude"),
            ("prefer cloud", "prefer Claude"),
            ("with cloud", "with Claude"),
            ("than cloud", "than Claude"),
            ("vs cloud", "vs Claude"),
            ("versus cloud", "versus Claude"),
        ] {
            s = replace_ascii_word_ci(&s, bad, good);
        }
        if has_cjk {
            s = replace_ascii_word_ci(&s, "open air", "OpenAI");
            s = replace_ascii_word_ci(&s, "dept", "DeepSeek");
            s = replace_ascii_word_ci(&s, "tpo", "TPU");
            s = replace_ascii_word_ci(&s, "snet", "Sonnet");
            s = replace_ascii_word_ci(&s, "oppos", "Opus");
            s = replace_cjk_context_cloud(&s);
        }
        let has_deepseek_ctx = s.contains("DeepSeek")
            || s.contains("强化学习")
            || s.contains("实验版本")
            || recent_context
                .iter()
                .any(|c| c.contains("DeepSeek") || c.contains("强化学习") || c.contains("实验版本"));
        if has_deepseek_ctx {
            s = replace_ascii_word_ci(&s, "rezero", "R1-Zero");
        }
    }

    s
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn builds_deduped_hotword_prompt() {
        let prompt = build_whisper_initial_prompt(
            &["internet".to_string(), "it".to_string()],
            "Twitch, BabelFloat, 自定义词",
            "zh",
        );
        assert!(prompt.contains("Twitch"));
        assert!(prompt.contains("BabelFloat"));
        assert!(prompt.contains("GitHub"));
    }

    #[test]
    fn matches_livestream_slang_with_word_boundaries_and_zero_overhead_on_normal_text() {
        let presets = vec!["livestream_memes".to_string()];
        // Ordinary sentence -> None (0 extra tokens!)
        assert!(match_slang_glossary_hints("We need to capture the screen today.", "zh", &presets).is_none());
        // Must not false-match "cap" inside "capture" or "sus" inside "sustain"
        assert!(match_slang_glossary_hints("Sustain the capture rate.", "zh", &presets).is_none());
        // Real livestream memes match accurately
        let hints = match_slang_glossary_hints(
            "Chat, I'm cooked, that boss one-shot me, pure skill issue!",
            "zh",
            &presets,
        )
        .expect("should match memes");
        assert!(hints.contains("chat=水友们/弹幕"));
        assert!(hints.contains("cooked=寄了/完了"));
        assert!(hints.contains("one-shot=一刀秒/秒杀"));
        assert!(hints.contains("skill issue=纯属菜/技术问题"));
        // Chinese memes -> English
        let en_hints = match_slang_glossary_hints("主播破防红温了，这波逃课太下饭", "en", &presets)
            .expect("should match zh memes");
        assert!(en_hints.contains("破防="));
        assert!(en_hints.contains("红温="));
        assert!(en_hints.contains("逃课="));
        // Geography & natural resources glossary (EN -> ZH & ZH -> EN)
        let geo_presets = vec!["geo_resources".to_string()];
        let geo_zh = match_slang_glossary_hints(
            "Using LiDAR DEM and remote sensing to map the karst aquifer.",
            "zh",
            &geo_presets,
        )
        .expect("should match geo terms");
        assert!(geo_zh.contains("remote sensing=遥感"));
        assert!(geo_zh.contains("lidar=激光雷达(LiDAR)"));
        assert!(geo_zh.contains("dem=数字高程模型(DEM)"));
        let geo_en = match_slang_glossary_hints("利用遥感监测流域水土流失与生态红线", "en", &geo_presets)
            .expect("should match zh geo terms");
        assert!(geo_en.contains("遥感=remote sensing"));
        assert!(geo_en.contains("生态红线=ecological redline"));
        // World countries & places glossary (EN -> ZH & ZH -> EN)
        let place_presets = vec!["world_places".to_string()];
        let places_zh = match_slang_glossary_hints(
            "We flew from Reykjavik through Zurich to Aomori and Hokkaido.",
            "zh",
            &place_presets,
        )
        .expect("should match world places");
        assert!(places_zh.contains("aomori=青森"));
        assert!(places_zh.contains("hokkaido=北海道"));
        assert!(places_zh.contains("reykjavik=雷克雅未克"));
        assert!(places_zh.contains("zurich=苏黎世"));
        let places_en = match_slang_glossary_hints("从马六甲海峡穿过苏伊士运河抵达地中海", "en", &place_presets)
            .expect("should match zh places");
        assert!(places_en.contains("马六甲海峡=Strait of Malacca"));
        assert!(places_en.contains("苏伊士运河=Suez Canal"));
        // CS2 pro players, CN player nicknames, teams, maps & tactics (EN -> ZH & ZH -> EN)
        let cs2_presets = vec!["cs2".to_string()];
        // Ordinary non-CS2 sentence -> None (0 extra tokens & zero false positives!)
        assert!(
            match_slang_glossary_hints("It's raining a little bit today, simple as that.", "zh", &cs2_presets)
                .is_none()
        );
        let cs2_zh = match_slang_glossary_hints(
            "donk and JamYoung go for a force buy on Mirage A ramp against ZywOo!",
            "zh",
            &cs2_presets,
        )
        .expect("should match CS2 EN terms");
        assert!(cs2_zh.contains("donk=donk(驴哥/绿龙魔王)"));
        assert!(cs2_zh.contains("jamyoung=JamYoung(小鞠/鞠神)"));
        assert!(cs2_zh.contains("zywoo=ZywOo(载物/大番薯)"));
        assert!(cs2_zh.contains("mirage=荒漠迷城(Mirage)"));
        assert!(cs2_zh.contains("force buy=强起局"));
        let cs2_en = match_slang_glossary_hints(
            "小鞠和三叶在荒漠迷城大狙回防，载物和小孩残局干拉",
            "en",
            &cs2_presets,
        )
        .expect("should match CS2 ZH nicknames & terms");
        assert!(cs2_en.contains("小鞠=JamYoung"));
        assert!(cs2_en.contains("三叶=z4kr"));
        assert!(cs2_en.contains("载物=ZywOo"));
        assert!(cs2_en.contains("小孩=m0NESY"));
        assert!(cs2_en.contains("荒漠迷城=Mirage") || cs2_en.contains("大狙=AWP"));
        // Tier B context-gated CS2 map callouts: MUST NOT trigger on ordinary everyday English!
        assert!(
            match_slang_glossary_hints(
                "I ate a banana in the library near the market and walked up the stairs to the window.",
                "zh",
                &cs2_presets
            )
            .is_none()
        );
        // MUST trigger accurately in real CS2 match commentary!
        let mirage_callouts = match_slang_glossary_hints(
            "He smokes window and pushes connector into jungle and stairs!",
            "zh",
            &cs2_presets,
        )
        .expect("should match Mirage callouts");
        assert!(mirage_callouts.contains("window=VIP/中路窗口"));
        assert!(mirage_callouts.contains("connector=连接(Connector)"));
        assert!(mirage_callouts.contains("jungle=拱门/跳台(Jungle)"));
        assert!(mirage_callouts.contains("stairs=VIP台/跳台(Stairs)"));
        let inferno_callouts = match_slang_glossary_hints(
            "Two CTs hold banana and pit while one rotates from library to coffins.",
            "zh",
            &cs2_presets,
        )
        .expect("should match Inferno callouts");
        assert!(inferno_callouts.contains("coffins=棺材(Inferno B点)"));
        assert!(inferno_callouts.contains("banana=香蕉道(Banana)"));
        assert!(inferno_callouts.contains("pit=大坑(Pit)"));
        assert!(inferno_callouts.contains("library=书房(Library)"));
        let nuke_callouts = match_slang_glossary_hints(
            "On Nuke he drops secret into vents and clears hut and heaven.",
            "zh",
            &cs2_presets,
        )
        .expect("should match Nuke callouts");
        assert!(nuke_callouts.contains("nuke=核子危机(Nuke)"));
        assert!(nuke_callouts.contains("secret=秘密通道(K1)"));
        assert!(nuke_callouts.contains("vents=管道(Vents)"));
        assert!(nuke_callouts.contains("hut=黄房(Nuke Hut)"));
        assert!(nuke_callouts.contains("heaven=二楼/三楼(Heaven)"));
        let zh_callouts = match_slang_glossary_hints(
            "香蕉道沙袋有火，大坑和棺材各一个，跳台下水道来补枪",
            "en",
            &cs2_presets,
        )
        .expect("should match ZH map callouts");
        assert!(zh_callouts.contains("香蕉道=Banana"));
        assert!(zh_callouts.contains("大坑=Pit"));
        assert!(zh_callouts.contains("棺材=Coffins"));
        assert!(zh_callouts.contains("跳台=Stairs / Jungle"));
        assert!(zh_callouts.contains("下水道=Underpass"));
        // Tier C: Russian CS2 comms & callouts (RU -> ZH)
        let ru_cs2 = match_slang_glossary_hints(
            "Донк дал флешку на банан, один в коннекторе и авик в окне!",
            "zh",
            &cs2_presets,
        )
        .expect("should match Russian CS2 callouts");
        assert!(ru_cs2.contains("донк=donk(驴哥)"));
        assert!(ru_cs2.contains("банан=香蕉道(Banana)"));
        assert!(ru_cs2.contains("коннектор=连接(Connector)"));
        assert!(ru_cs2.contains("окн=VIP/中路窗口"));
        assert!(ru_cs2.contains("авик=大狙(AWP)"));
        assert!(ru_cs2.contains("флешк=闪光弹"));
        let ru_prompt = build_whisper_initial_prompt(&cs2_presets, "Twitch, 香蕉道", "ru");
        assert!(ru_prompt.starts_with("Разговор на русском языке"));
        assert!(!ru_prompt.contains("香蕉道"));
        // AI hotwords prompt + glossary + phonetic typo repair
        let ai_presets = vec!["ai".to_string()];
        let all_default = vec![
            "livestream_memes".to_string(),
            "ai".to_string(),
            "cs2".to_string(),
            "gaming".to_string(),
            "geo_resources".to_string(),
            "world_places".to_string(),
            "internet".to_string(),
            "it".to_string(),
        ];
        let full_prompt = build_whisper_initial_prompt(&all_default, "", "auto");
        assert!(full_prompt.contains("Gemini"));
        assert!(full_prompt.contains("DeepSeek"));
        assert!(full_prompt.contains("Claude"));
        assert!(full_prompt.contains("ChatGPT"));
        assert!(full_prompt.contains("Anthropic"));
        assert!(full_prompt.contains("OpenAI"));
        assert!(full_prompt.contains("幻方量化"));
        let ai_zh = match_slang_glossary_hints(
            "Anthropic released Claude with a huge context window and open weights?",
            "zh",
            &ai_presets,
        )
        .expect("should match AI terms");
        assert!(ai_zh.contains("claude=Claude"));
        assert!(ai_zh.contains("anthropic=Anthropic"));
        assert!(ai_zh.contains("context window=上下文窗口"));
        assert!(ai_zh.contains("open weights=开放权重"));
        assert_eq!(
            repair_domain_asr_typos("暗rop跟open AI和金伟达推动开源III社区", &[], &ai_presets),
            "Anthropic跟OpenAI和英伟达推动开源AI社区"
        );
        assert_eq!(
            repair_domain_asr_typos("OpenAI或者AstroPik的API，asrop创始人", &[], &ai_presets),
            "OpenAI或者Anthropic的API，Anthropic创始人"
        );
        assert_eq!(
            repair_domain_asr_typos("Chagivity and TransGVT vs Cloud Code and Cloud Sonnet", &[], &ai_presets),
            "ChatGPT and ChatGPT vs Claude Code and Claude Sonnet"
        );
        // Real-world Session 5fd310ce & d5db6513 AI & Quant phonetic repairs
        assert_eq!(
            repair_domain_asr_typos("dept背后的换方量化，手里面有数万张显卡", &[], &ai_presets),
            "DeepSeek背后的幻方量化，手里面有数万张显卡"
        );
        assert_eq!(
            repair_domain_asr_typos("在jim奶3刚发布的时候，googled的研究，Gmany的联合负责人", &[], &ai_presets),
            "在Gemini3刚发布的时候，Google的研究，Gemini的联合负责人"
        );
        assert_eq!(
            repair_domain_asr_typos("gei跟cloudgp相比，jam night还落后cloud和 open air的顶级配置", &[], &ai_presets),
            "Gemini跟Claude和GPT相比，Gemini还落后Claude和 OpenAI的顶级配置"
        );
        assert_eq!(
            repair_domain_asr_typos("2025年10月，做cloud的这个anthrop宣布跟谷哥签下大规模TPU合同", &[], &ai_presets),
            "2025年10月，做Claude的这个Anthropic宣布跟谷歌签下大规模TPU合同"
        );
        assert_eq!(
            repair_domain_asr_typos("open eye的这个GPT也是建立在骨歌的transformer上面，还有chgPT", &[], &ai_presets),
            "OpenAI的这个GPT也是建立在谷歌的transformer上面，还有ChatGPT"
        );
        assert_eq!(
            repair_domain_asr_typos("在anttic gravity中，octrator和codeax，还有一poach AI和s面 analysis", &[], &ai_presets),
            "在Antigravity中，Orchestrator和Codex，还有Epoch AI和SemiAnalysis"
        );
        assert_eq!(
            repair_domain_asr_typos("anthropropic把codedex和codeex接上git upub，还有jamna与cloudsonnet、solinet、snet、oppos", &[], &ai_presets),
            "Anthropic把Codex和Codex接上GitHub，还有Gemini与Claude Sonnet、Sonnet、Sonnet、Opus"
        );
        let finance_only = vec!["finance".to_string()];
        assert_eq!(
            repair_domain_asr_typos("换方量化手上有数万张卡", &[], &finance_only),
            "幻方量化手上有数万张卡"
        );
        // Must NOT corrupt genuine cloud computing or Google Cloud / Cloudflare / non-AI sentences!
        assert_eq!(
            repair_domain_asr_typos("We deploy our AI model on cloud computing and cloud storage.", &[], &ai_presets),
            "We deploy our AI model on cloud computing and cloud storage."
        );
        assert_eq!(
            repair_domain_asr_typos("我在用 Google Cloud 和 Cloudflare 部署大模型服务", &[], &ai_presets),
            "我在用 Google Cloud 和 Cloudflare 部署大模型服务"
        );
        assert_eq!(
            repair_domain_asr_typos("Contact the sales dept about the open air concert.", &[], &ai_presets),
            "Contact the sales dept about the open air concert."
        );
        assert_eq!(
            repair_domain_asr_typos("今天去爬山，天气真好，看到一片cloud", &[], &ai_presets),
            "今天去爬山，天气真好，看到一片cloud"
        );
        // Context-gated "actually Cloud" -> "actually Claude" when prior sentence discussed chatbots/AI
        assert_eq!(
            repair_domain_asr_typos(
                "To clarify, that was actually Cloud.",
                &["And some guy with a chatbot solves it in six weeks?".to_string()],
                &ai_presets
            ),
            "To clarify, that was actually Claude."
        );
    }
}
