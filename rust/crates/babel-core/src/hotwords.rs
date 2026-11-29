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
        terms: "LLM, ASR, VAD, AEC, ONNX, GGUF, Transformer, Token, Prompt, RAG, Agent, LoRA, Metal, CUDA, Vulkan, Whisper, SenseVoice, Qwen, Hunyuan, Gemini, Claude, OpenAI, HuggingFace",
    },
    HotwordPreset {
        id: "finance",
        name_zh: "金融与投资",
        terms: "IPO, ETF, PE, PB, ROE, EBITDA, CPI, GDP, Fed, Nasdaq, S&P 500, 美联储, 量化, 对冲, 期权, 期货, 财报, 现金流, 估值, 流动性, 债券, 外汇",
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
];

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
    let has_vtuber = enabled_presets.iter().any(|p| p == "vtuber_acg");
    let has_geo = enabled_presets.iter().any(|p| p == "geo_resources");
    let has_places = enabled_presets.iter().any(|p| p == "world_places");
    if !has_memes && !has_gaming && !has_vtuber && !has_geo && !has_places {
        return None;
    }

    let tgt_zh = target_lang.eq_ignore_ascii_case("zh") || target_lang.eq_ignore_ascii_case("zh-cn");
    let tgt_en = target_lang.eq_ignore_ascii_case("en");
    if !tgt_zh && !tgt_en {
        return None;
    }

    let lower = source_text.to_lowercase();
    let mut matched: Vec<String> = Vec::with_capacity(5);
    for entry in SLANG_GLOSSARY {
        let active = match entry.preset {
            "livestream_memes" => has_memes,
            "gaming" => has_gaming,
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
            if matched.len() >= 5 {
                break;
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

    // Keep hotword list compact (10 terms) so it boosts domain nouns (Twitch/GitHub/ETF)
    // without drowning out actual conversation context or skewing auto language detection.
    terms.truncate(10);

    // Never put decoy example numbers (like "100, 3.5%") in initial_prompt — Whisper treats
    // initial_prompt as literal prior transcript tokens and small models hallucinate those digits!
    if terms.is_empty() {
        return match source_lang {
            "zh" => "以下是普通话简体中文对话。".to_string(),
            _ => String::new(),
        };
    }

    match source_lang {
        "zh" => format!("以下是普通话简体中文对话，常用词：{}", terms.join("、")),
        "en" => format!("Keywords: {}", terms.join(", ")),
        "ja" => format!("日本語の会話、用語：{}", terms.join("、")),
        _ => terms.join(", "),
    }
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
    }
}
