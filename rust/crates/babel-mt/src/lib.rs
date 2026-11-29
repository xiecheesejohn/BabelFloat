use anyhow::Result;
use babel_core::{
    match_slang_glossary_hints, CloudConfig, LookbackTranslationContext, Translator,
};
use parking_lot::RwLock;
use std::io::{BufRead, BufReader};
use std::path::{Path, PathBuf};
use std::sync::{Arc, OnceLock};
use std::time::{Duration, Instant};
use tracing::{info, warn};

fn target_lang_name_zh(target_lang: &str) -> &str {
    match target_lang {
        "zh" | "zh-CN" => "中文",
        "en" => "英文",
        "ja" => "日文",
        "ko" => "韩文",
        other => other,
    }
}

fn target_lang_name_en(target_lang: &str) -> &str {
    match target_lang {
        "zh" | "zh-CN" => "Simplified Chinese",
        "en" => "English",
        "ja" => "Japanese",
        "ko" => "Korean",
        other => other,
    }
}

/// Builds a clean translation prompt strictly following Tencent HY-MT1.5's official
/// prompt templates (both standalone and contextual translation with cross-sentence attention).
pub fn build_translation_instruction(
    source_text: &str,
    target_lang: &str,
    context: &[String],
) -> String {
    let target_name_zh = target_lang_name_zh(target_lang);

    // Official Tencent HY-MT1.5 contextual prompt template.
    // Only attach prior/surrounding context when `source_text` is a substantive clause
    // (>= 12 chars overall, or >= 6 CJK chars); short 1-word fillers ("Uh.", "OK") should
    // translate directly so context is never echoed.
    let trimmed = source_text.trim();
    let char_count = trimmed.chars().count();
    let cjk_count = trimmed
        .chars()
        .filter(|c| ('\u{4E00}'..='\u{9FFF}').contains(c))
        .count();
    if !context.is_empty() && (char_count >= 12 || cjk_count >= 6) {
        let joined = context.join(" ");
        let ctx_trim: String = joined.chars().rev().take(200).collect::<Vec<_>>().into_iter().rev().collect();
        return format!(
            "{ctx_trim}\n参考上面的信息，把下面的文本翻译成{target_name_zh}，注意不需要翻译上文，也不要额外解释：\n{source_text}"
        );
    }

    if target_lang == "zh" || target_lang == "zh-CN" {
        format!(
            "将以下文本翻译为中文，注意只需要输出翻译后的结果，不要额外解释：\n\n{source_text}"
        )
    } else {
        let target_name = match target_lang {
            "en" => "English",
            "ja" => "Japanese",
            "ko" => "Korean",
            other => other,
        };
        format!(
            "Translate the following segment into {target_name}, without additional explanation.\n\n{source_text}"
        )
    }
}

/// Builds a bidirectional semantic lookback translation prompt for Tencent HY-MT1.5.
///
/// Empirically verified on local `HY-MT1.5-1.8B-Q4_K_M`:
/// - Places preceding (`before`: `#N-2`, `#N-1`) and following (`after`: `#N+1`, `#N+2`)
///   lines in separate lines ABOVE Tencent's exact trained contextual instruction, NEVER
///   embedding `source_text` inside the context block (which avoids translating `after`).
/// - Applies even to short context-dependent clauses (e.g., `"It crashed."`, `"苹果跌了"`)
///   so pronouns and polysemous terms get accurately disambiguated.
pub fn build_lookback_translation_instruction(
    source_text: &str,
    target_lang: &str,
    lookback: &LookbackTranslationContext,
) -> String {
    let trimmed = source_text.trim();
    let char_count = trimmed.chars().count();
    let cjk_count = trimmed
        .chars()
        .filter(|c| ('\u{4E00}'..='\u{9FFF}').contains(c))
        .count();

    let mut ctx_lines: Vec<String> = Vec::new();
    let before_joined = lookback
        .before
        .iter()
        .map(|s| s.trim())
        .filter(|s| !s.is_empty())
        .collect::<Vec<_>>()
        .join(" ");
    if !before_joined.is_empty() {
        let tail: String = before_joined
            .chars()
            .rev()
            .take(180)
            .collect::<Vec<_>>()
            .into_iter()
            .rev()
            .collect();
        ctx_lines.push(tail);
    }

    let after_joined = lookback
        .after
        .iter()
        .map(|s| s.trim())
        .filter(|s| !s.is_empty())
        .collect::<Vec<_>>()
        .join(" ");
    if !after_joined.is_empty() {
        let head: String = after_joined.chars().take(180).collect();
        ctx_lines.push(head);
    }

    if !ctx_lines.is_empty() && (char_count >= 4 || cjk_count >= 2) {
        let target_name_zh = target_lang_name_zh(target_lang);
        let ctx_block = ctx_lines.join("\n");
        return format!(
            "{ctx_block}\n参考上面的信息，把下面的文本翻译成{target_name_zh}，注意不需要翻译上文，也不要额外解释：\n{source_text}"
        );
    }

    build_translation_instruction(source_text, target_lang, &[])
}

/// Fallback ChatML prompt if a GGUF model has no embedded chat template.
pub fn build_subtitle_prompt(
    source_text: &str,
    _source_lang: &str,
    target_lang: &str,
    context: &[String],
) -> String {
    let instruction = build_translation_instruction(source_text, target_lang, context);
    format!(
        "<|im_start|>user\n{instruction}<|im_end|>\n<|im_start|>assistant\n"
    )
}

/// Pass-through / placeholder translator used when GGUF model is not loaded yet.
pub struct FallbackTranslator;

impl Translator for FallbackTranslator {
    fn translate_streaming(
        &self,
        source_text: &str,
        _source_lang: &str,
        target_lang: &str,
        _context: &[String],
        on_token: &mut dyn FnMut(&str),
    ) -> Result<String> {
        let out = format!("[→{target_lang}] {source_text}");
        on_token(&out);
        Ok(out)
    }
}

#[cfg(feature = "llama")]
pub mod llama_impl {
    use super::*;
    use llama_cpp_2::context::params::LlamaContextParams;
    use llama_cpp_2::context::LlamaContext;
    use llama_cpp_2::llama_backend::LlamaBackend;
    use llama_cpp_2::llama_batch::LlamaBatch;
    use llama_cpp_2::model::params::LlamaModelParams;
    use llama_cpp_2::model::{LlamaChatMessage, LlamaModel};
    use llama_cpp_2::sampling::LlamaSampler;
    use llama_cpp_2::token::LlamaToken;
    use parking_lot::Mutex;
    use std::num::NonZeroU32;
    use std::sync::OnceLock;

    static LLAMA_BACKEND: OnceLock<LlamaBackend> = OnceLock::new();

    fn get_backend() -> Result<&'static LlamaBackend> {
        if let Some(b) = LLAMA_BACKEND.get() {
            return Ok(b);
        }
        let mut backend = LlamaBackend::init()
            .map_err(|e| anyhow::anyhow!("failed to init llama.cpp backend: {e}"))?;
        backend.void_logs();
        let _ = LLAMA_BACKEND.set(backend);
        Ok(LLAMA_BACKEND.get().unwrap())
    }

    struct PersistentLlamaState {
        ctx: LlamaContext<'static>,
        batch: LlamaBatch<'static>,
        last_prompt_tokens: Vec<LlamaToken>,
    }

    pub struct LlamaTranslator {
        /// Heap-pinned model owned by this struct; `state` holds a `LlamaContext<'static>`
        /// borrowing this stable pointer and is ALWAYS dropped BEFORE `model` in `Drop`.
        model: *mut LlamaModel,
        state: Mutex<Option<PersistentLlamaState>>,
        hotword_presets: RwLock<Vec<String>>,
    }

    // SAFETY: `LlamaModel` is immutable after loading; all mutable context/KV-cache
    // operations are serialized via `self.state`. `Drop` drops `state` before freeing `model`.
    unsafe impl Send for LlamaTranslator {}
    unsafe impl Sync for LlamaTranslator {}

    impl Drop for LlamaTranslator {
        fn drop(&mut self) {
            // CRITICAL: drop LlamaContext BEFORE freeing the LlamaModel it borrows!
            if let Some(st) = self.state.get_mut().take() {
                drop(st);
            }
            if !self.model.is_null() {
                unsafe {
                    drop(Box::from_raw(self.model));
                }
                self.model = std::ptr::null_mut();
            }
        }
    }

    impl LlamaTranslator {
        fn model_ref(&self) -> &LlamaModel {
            unsafe { &*self.model }
        }

        pub fn load(model_path: &Path) -> Result<Self> {
            let backend = get_backend()?;
            let model_params = LlamaModelParams::default().with_n_gpu_layers(99);
            let model = LlamaModel::load_from_file(backend, model_path, &model_params)
                .map_err(|e| anyhow::anyhow!("failed to load GGUF model {:?}: {e}", model_path))?;
            let model_ptr = Box::into_raw(Box::new(model));
            let ctx_params = LlamaContextParams::default()
                .with_n_ctx(NonZeroU32::new(768))
                .with_n_batch(512)
                .with_n_threads(4)
                .with_n_threads_batch(4)
                .with_no_perf(true);
            // SAFETY: `model_ptr` remains valid at a fixed heap address until `Drop` frees it
            // strictly AFTER dropping `PersistentLlamaState`.
            let ctx_res = unsafe { (&*model_ptr).new_context(backend, ctx_params) };
            let ctx = match ctx_res {
                Ok(c) => c,
                Err(e) => {
                    unsafe {
                        drop(Box::from_raw(model_ptr));
                    }
                    return Err(anyhow::anyhow!("failed to create llama context: {e}"));
                }
            };
            Ok(Self {
                model: model_ptr,
                state: Mutex::new(Some(PersistentLlamaState {
                    ctx,
                    batch: LlamaBatch::new(512, 1),
                    last_prompt_tokens: Vec::with_capacity(256),
                })),
                hotword_presets: RwLock::new(Vec::new()),
            })
        }

        #[cfg(test)]
        pub(crate) fn translate_raw_instruction(&self, instruction: &str) -> Result<String> {
            self.run_instruction_streaming(instruction, &mut |_| {})
        }

        fn run_instruction_streaming(
            &self,
            instruction: &str,
            on_token: &mut dyn FnMut(&str),
        ) -> Result<String> {
            let mut guard = self.state.lock();
            let st = guard
                .as_mut()
                .ok_or_else(|| anyhow::anyhow!("llama context unavailable"))?;
            let model = self.model_ref();
            let prompt = match model.chat_template(None) {
                Ok(tmpl) => {
                    let msgs = [LlamaChatMessage::new("user".to_string(), instruction.to_string())
                        .map_err(|e| anyhow::anyhow!("chat msg error: {e}"))?];
                    model
                        .apply_chat_template(&tmpl, &msgs, true)
                        .unwrap_or_else(|_| {
                            format!("<|im_start|>user\n{instruction}<|im_end|>\n<|im_start|>assistant\n")
                        })
                }
                Err(_) => format!(
                    "<|im_start|>user\n{instruction}<|im_end|>\n<|im_start|>assistant\n"
                ),
            };

            let vocab = model.vocab();
            let mut prompt_tokens = vocab.tokenize(prompt.as_bytes(), true, true);
            if prompt_tokens.is_empty() {
                return Ok(String::new());
            }
            // Guard against ultra-long context exceeding persistent n_ctx (768 - 128 = 640).
            if prompt_tokens.len() > 600 {
                prompt_tokens.truncate(600);
            }

            // Prefix KV-cache reuse: keep identical prompt prefix (system instruction + unchanged
            // draft speech prefix) in Metal KV cache and ONLY prefill new suffix tokens!
            let max_reuse = prompt_tokens.len().saturating_sub(1);
            let mut common_prefix = 0usize;
            while common_prefix < max_reuse
                && common_prefix < st.last_prompt_tokens.len()
                && prompt_tokens[common_prefix] == st.last_prompt_tokens[common_prefix]
            {
                common_prefix += 1;
            }
            if common_prefix > 0 {
                if st
                    .ctx
                    .kv_cache_seq_rm(0, Some(common_prefix as u32), None)
                    .is_err()
                {
                    st.ctx.clear_kv_cache();
                    common_prefix = 0;
                }
            } else {
                st.ctx.clear_kv_cache();
            }

            st.batch.clear();
            let last_idx = prompt_tokens.len() - 1;
            for (i, &tok) in prompt_tokens.iter().enumerate().skip(common_prefix) {
                st.batch
                    .add(tok, i as i32, &[0], i == last_idx)
                    .map_err(|e| anyhow::anyhow!("batch add error: {e}"))?;
            }
            st.ctx
                .decode(&mut st.batch)
                .map_err(|e| anyhow::anyhow!("prompt decode failed: {e}"))?;

            // Save prompt prefix tokens for next turn's KV reuse!
            st.last_prompt_tokens.clear();
            st.last_prompt_tokens.extend_from_slice(&prompt_tokens);

            let mut sampler = LlamaSampler::greedy();
            let mut n_cur = prompt_tokens.len() as i32;
            let max_new_tokens = 112;

            let mut full_bytes: Vec<u8> = Vec::with_capacity(256);
            let mut emitted_len: usize = 0;

            for _ in 0..max_new_tokens {
                let token = sampler.sample(&st.ctx, st.batch.n_tokens() - 1);
                sampler.accept(token);

                if vocab.is_eog(token) {
                    break;
                }

                let piece_bytes = vocab.detokenize(&[token], false, false);
                full_bytes.extend_from_slice(&piece_bytes);

                // Emit any complete UTF-8 prefix so multi-byte CJK characters never split.
                if let Ok(full_str) = std::str::from_utf8(&full_bytes) {
                    if full_str.contains("<|im_end|>") {
                        let clean = full_str.split("<|im_end|>").next().unwrap_or("");
                        if !starts_with_potential_refusal_prefix(clean)
                            && !is_llm_refusal_output(clean)
                            && !has_repetition_hallucination(clean)
                            && clean.len() > emitted_len
                        {
                            on_token(&clean[emitted_len..]);
                        }
                        break;
                    }
                    let trimmed_now = full_str.trim_start();
                    let hold_back = starts_with_potential_refusal_prefix(trimmed_now)
                        && trimmed_now.chars().count() < 18;
                    if !hold_back
                        && !is_llm_refusal_output(trimmed_now)
                        && !has_repetition_hallucination(trimmed_now)
                        && full_str.len() > emitted_len
                    {
                        let suffix = &full_str[emitted_len..];
                        if !suffix.is_empty() {
                            on_token(suffix);
                        }
                        emitted_len = full_bytes.len();
                    }
                }

                st.batch.clear();
                st.batch
                    .add(token, n_cur, &[0], true)
                    .map_err(|e| anyhow::anyhow!("batch add token failed: {e}"))?;
                n_cur += 1;
                st.ctx
                    .decode(&mut st.batch)
                    .map_err(|e| anyhow::anyhow!("decode step failed: {e}"))?;
            }

            let final_text = String::from_utf8_lossy(&full_bytes)
                .split("<|im_end|>")
                .next()
                .unwrap_or("")
                .trim()
                .to_string();
            Ok(final_text)
        }
    }

    impl Translator for LlamaTranslator {
        fn set_hotword_presets(&self, presets: &[String]) {
            *self.hotword_presets.write() = presets.to_vec();
        }

        fn translate_streaming(
            &self,
            source_text: &str,
            _source_lang: &str,
            target_lang: &str,
            context: &[String],
            on_token: &mut dyn FnMut(&str),
        ) -> Result<String> {
            let base = build_translation_instruction(source_text, target_lang, context);
            let presets = self.hotword_presets.read().clone();
            let instruction = match match_slang_glossary_hints(source_text, target_lang, &presets) {
                Some(hints) => format!("参考术语：{hints}\n{base}"),
                None => base,
            };
            let raw = self.run_instruction_streaming(&instruction, on_token)?;
            Ok(sanitize_translation_output(&raw, source_text))
        }

        fn refine_translation_with_context(
            &self,
            source_text: &str,
            _source_lang: &str,
            target_lang: &str,
            lookback: &LookbackTranslationContext,
        ) -> Result<String> {
            let base =
                build_lookback_translation_instruction(source_text, target_lang, lookback);
            let presets = self.hotword_presets.read().clone();
            let instruction = match match_slang_glossary_hints(source_text, target_lang, &presets) {
                Some(hints) => format!("参考术语：{hints}\n{base}"),
                None => base,
            };
            let raw = self.run_instruction_streaming(&instruction, &mut |_| {})?;
            Ok(sanitize_translation_output(&raw, source_text))
        }
    }
}

pub fn build_translator(model_path: &Path) -> Arc<dyn Translator> {
    #[cfg(feature = "llama")]
    {
        if model_path.exists() {
            match llama_impl::LlamaTranslator::load(model_path) {
                Ok(engine) => {
                    info!("Loaded local llama.cpp GGUF translator from {:?}", model_path);
                    return Arc::new(engine);
                }
                Err(e) => {
                    warn!("Failed to load llama.cpp GGUF ({e}); falling back to pass-through");
                }
            }
        } else {
            warn!(
                "GGUF model not found at {:?}; run scripts/fetch_models.py",
                model_path
            );
        }
    }
    #[cfg(not(feature = "llama"))]
    {
        info!("babel-mt built without `llama` feature; using FallbackTranslator ({:?})", model_path);
    }
    Arc::new(FallbackTranslator)
}

// ============================================================================
// SiliconFlow Cloud Translator (`POST /v1/chat/completions`, SSE Streaming +
// Bidirectional Semantic Lookback + Lazy Local Fallback)
// ============================================================================

/// Defers loading the local GGUF model until a cloud failure actually happens,
/// so SiliconFlow cloud mode starts instantaneously with zero local GPU RAM usage!
struct LazyLocalFallbackTranslator {
    model_path: PathBuf,
    inner: OnceLock<Arc<dyn Translator>>,
    hotword_presets: RwLock<Vec<String>>,
}

impl LazyLocalFallbackTranslator {
    fn new(model_path: PathBuf) -> Self {
        Self {
            model_path,
            inner: OnceLock::new(),
            hotword_presets: RwLock::new(Vec::new()),
        }
    }

    fn get(&self) -> &Arc<dyn Translator> {
        self.inner.get_or_init(|| {
            let tr = build_translator(&self.model_path);
            let presets = self.hotword_presets.read().clone();
            if !presets.is_empty() {
                tr.set_hotword_presets(&presets);
            }
            tr
        })
    }
}

impl Translator for LazyLocalFallbackTranslator {
    fn set_hotword_presets(&self, presets: &[String]) {
        *self.hotword_presets.write() = presets.to_vec();
        if let Some(tr) = self.inner.get() {
            tr.set_hotword_presets(presets);
        }
    }

    fn translate_streaming(
        &self,
        source_text: &str,
        source_lang: &str,
        target_lang: &str,
        context: &[String],
        on_token: &mut dyn FnMut(&str),
    ) -> Result<String> {
        self.get()
            .translate_streaming(source_text, source_lang, target_lang, context, on_token)
    }

    fn refine_translation_with_context(
        &self,
        source_text: &str,
        source_lang: &str,
        target_lang: &str,
        lookback: &LookbackTranslationContext,
    ) -> Result<String> {
        self.get()
            .refine_translation_with_context(source_text, source_lang, target_lang, lookback)
    }
}

pub struct SiliconFlowTranslator {
    provider: String,
    is_groq: bool,
    is_siliconflow: bool,
    endpoint: String,
    api_key: String,
    model: String,
    agent: ureq::Agent,
    fallback: Option<Arc<dyn Translator>>,
    hotword_presets: RwLock<Vec<String>>,
}

impl SiliconFlowTranslator {
    pub fn new(cloud: &CloudConfig, fallback: Option<Arc<dyn Translator>>) -> Self {
        let is_groq = cloud.provider.eq_ignore_ascii_case("groq")
            || cloud.base_url.to_lowercase().contains("groq.com");
        let is_siliconflow = cloud.provider.eq_ignore_ascii_case("siliconflow")
            || cloud.base_url.to_lowercase().contains("siliconflow");
        let default_base = if is_groq {
            "https://api.groq.com/openai/v1"
        } else {
            "https://api.siliconflow.cn/v1"
        };
        let base = if cloud.base_url.trim().is_empty() {
            default_base
        } else {
            cloud.base_url.trim().trim_end_matches('/')
        };
        let endpoint = format!("{base}/chat/completions");
        let model = if cloud.mt_model.trim().is_empty() {
            if is_groq {
                "qwen/qwen3-32b".to_string()
            } else {
                "Qwen/Qwen2.5-7B-Instruct".to_string()
            }
        } else {
            cloud.mt_model.trim().to_string()
        };
        let provider_label = if is_groq {
            "Groq".to_string()
        } else if is_siliconflow || cloud.provider.trim().is_empty() {
            "SiliconFlow".to_string()
        } else {
            cloud.provider.trim().to_string()
        };
        let agent = ureq::AgentBuilder::new()
            .timeout(Duration::from_secs(6))
            .timeout_connect(Duration::from_secs(2))
            .timeout_read(Duration::from_secs(4))
            .timeout_write(Duration::from_secs(3))
            .max_idle_connections(10)
            .max_idle_connections_per_host(8)
            .build();
        // Async 1-shot TLS keep-alive pre-warm so even the very first spoken clause
        // skips the 150-250ms TCP+TLS handshake!
        let warm_agent = agent.clone();
        let warm_url = format!("{base}/models");
        let warm_key = cloud.api_key.trim().to_string();
        std::thread::spawn(move || {
            let mut req = warm_agent.head(&warm_url).timeout(Duration::from_secs(2));
            if !warm_key.is_empty() {
                req = req.set("Authorization", &format!("Bearer {warm_key}"));
            }
            if let Ok(resp) = req.call() {
                let _ = std::io::copy(&mut resp.into_reader(), &mut std::io::sink());
            }
        });
        Self {
            provider: provider_label,
            is_groq,
            is_siliconflow,
            endpoint,
            api_key: cloud.api_key.trim().to_string(),
            model,
            agent,
            fallback,
            hotword_presets: RwLock::new(Vec::new()),
        }
    }

    fn is_hunyuan_mt_v1(&self) -> bool {
        let m = self.model.to_lowercase();
        m.contains("hunyuan-mt") && !m.contains("1.5")
    }

    fn is_hunyuan_mt_v15(&self) -> bool {
        let m = self.model.to_lowercase();
        m.contains("hy-mt1.5") || (m.contains("hunyuan-mt") && m.contains("1.5"))
    }

    fn is_qwen3(&self) -> bool {
        self.model.to_lowercase().contains("qwen3")
    }

    fn build_chat_messages_stream(
        &self,
        source_text: &str,
        target_lang: &str,
        context: &[String],
    ) -> serde_json::Value {
        // Tencent Hunyuan-MT-7B (v1.0) was ONLY trained on single-sentence instructions;
        // passing multi-sentence context makes it translate all context + add notes!
        if self.is_hunyuan_mt_v1() {
            let inst = build_translation_instruction(source_text, target_lang, &[]);
            return serde_json::json!([
                { "role": "user", "content": inst }
            ]);
        }
        if self.is_hunyuan_mt_v15() {
            let inst = build_translation_instruction(source_text, target_lang, context);
            return serde_json::json!([
                { "role": "user", "content": inst }
            ]);
        }
        let target_is_zh =
            target_lang.eq_ignore_ascii_case("zh") || target_lang.eq_ignore_ascii_case("zh-cn");
        let target_en = target_lang_name_en(target_lang);
        let presets = self.hotword_presets.read().clone();
        let slang_suffix = match match_slang_glossary_hints(source_text, target_lang, &presets) {
            Some(hints) if target_is_zh => format!(" 优先术语：{hints}。"),
            Some(hints) => format!(" Preferred terms: {hints}."),
            None => String::new(),
        };
        // Only attach <ctx> when `source_text` is substantive (>= 10 chars or >= 5 CJK/Kana/Hangul);
        // short fragments like "いたい。" or "Yeah." translate standalone so the model never echoes <ctx>!
        let trimmed = source_text.trim();
        let cjk_kana_count = trimmed
            .chars()
            .filter(|c| {
                ('\u{4E00}'..='\u{9FFF}').contains(c)
                    || ('\u{3040}'..='\u{30FF}').contains(c)
                    || ('\u{FF65}'..='\u{FF9F}').contains(c)
                    || ('\u{AC00}'..='\u{D7AF}').contains(c)
            })
            .count();
        let use_ctx = trimmed.chars().count() >= 10 || cjk_kana_count >= 5;
        if use_ctx {
            if let Some(prev) = context.last().map(|s| s.trim()).filter(|s| !s.is_empty()) {
                let prev_short: String = prev
                    .chars()
                    .rev()
                    .take(72)
                    .collect::<Vec<_>>()
                    .into_iter()
                    .rev()
                    .collect();
                let sys = if target_is_zh {
                    format!(
                        "你是专业字幕同传译员。将用户发来的句子完整意译为自然地道的简体中文，严禁保留日文假名或未译词，外来语片假名按含义译为中文或英文原词。即使原文是残缺口语片段或短语，也必须直接照实意译，严禁回复「抱歉」「句子不完整」「无法翻译」或附带「意思是」「可以译为」等任何解释。{slang_suffix}前一句仅供语境参考、绝对不要翻译前一句：「{prev_short}」。只输出当前句的简体中文译文。"
                    )
                } else {
                    format!(
                        "You are a subtitle translator. Translate ONLY the user message completely into natural {target_en} (never leave source-language words or kana untranslated). Even if the fragment is short or incomplete, translate it directly and NEVER apologize, refuse, or explain.{slang_suffix} Previous line (context only, NEVER translate it): \"{prev_short}\". Output ONLY the translation."
                    )
                };
                return serde_json::json!([
                    { "role": "system", "content": sys },
                    { "role": "user", "content": source_text }
                ]);
            }
        }
        // Ultra-compact zero-context fast prompt for Draft MT & short/standalone turns (minimizes TTFT!)
        let sys = if target_is_zh {
            format!(
                "你是专业字幕同传译员。将用户发来的句子完整意译为自然地道的简体中文，严禁保留日文假名或未译词，外来语片假名按含义译为中文或英文原词。即使原文是残缺口语片段或短语，也必须直接照实意译，严禁回复「抱歉」「句子不完整」「无法翻译」或附带「意思是」「可以译为」等任何解释。{slang_suffix}只输出简体中文译文。"
            )
        } else {
            format!(
                "Translate the user message completely into natural {target_en} (never leave source-language words or kana untranslated). Even if short or incomplete, translate directly and NEVER apologize, refuse, or explain.{slang_suffix} Output ONLY the translation."
            )
        };
        serde_json::json!([
            { "role": "system", "content": sys },
            { "role": "user", "content": source_text }
        ])
    }

    fn build_chat_messages_lookback(
        &self,
        source_text: &str,
        target_lang: &str,
        lookback: &LookbackTranslationContext,
    ) -> serde_json::Value {
        if self.is_hunyuan_mt_v1() {
            let inst = build_translation_instruction(source_text, target_lang, &[]);
            return serde_json::json!([
                { "role": "user", "content": inst }
            ]);
        }
        if self.is_hunyuan_mt_v15() {
            let inst = build_lookback_translation_instruction(source_text, target_lang, lookback);
            return serde_json::json!([
                { "role": "user", "content": inst }
            ]);
        }
        let target_is_zh =
            target_lang.eq_ignore_ascii_case("zh") || target_lang.eq_ignore_ascii_case("zh-cn");
        let target_en = target_lang_name_en(target_lang);
        let presets = self.hotword_presets.read().clone();
        let slang_suffix = match match_slang_glossary_hints(source_text, target_lang, &presets) {
            Some(hints) if target_is_zh => format!(" 优先术语：{hints}。"),
            Some(hints) => format!(" Preferred terms: {hints}."),
            None => String::new(),
        };
        let before: String = lookback
            .before
            .join(" ")
            .trim()
            .chars()
            .rev()
            .take(120)
            .collect::<Vec<_>>()
            .into_iter()
            .rev()
            .collect();
        let after: String = lookback
            .after
            .join(" ")
            .trim()
            .chars()
            .take(120)
            .collect();
        let mut ctx_notes = Vec::new();
        if !before.is_empty() {
            if target_is_zh {
                ctx_notes.push(format!("上文「{before}」"));
            } else {
                ctx_notes.push(format!("Before: \"{before}\""));
            }
        }
        if !after.is_empty() {
            if target_is_zh {
                ctx_notes.push(format!("下文「{after}」"));
            } else {
                ctx_notes.push(format!("After: \"{after}\""));
            }
        }
        let ctx_clause = if ctx_notes.is_empty() {
            String::new()
        } else if target_is_zh {
            format!(" 仅参考语境消除歧义（绝对不要翻译上下文本身）：{}。", ctx_notes.join("；"))
        } else {
            format!(" Context for disambiguation only (NEVER translate context): {}.", ctx_notes.join("; "))
        };
        let sys_lb = if target_is_zh {
            format!(
                "你是专业字幕同传译员。将用户发来的句子完整意译为自然地道的简体中文，严禁保留日文假名或未译词，外来语片假名按含义译为中文或英文原词。即使原文是残缺口语片段或短语，也必须直接照实意译，严禁回复「抱歉」「句子不完整」「请提供完整句子」「无法翻译」或附带任何解释。{slang_suffix}{ctx_clause}只输出当前句的简体中文单行译文，不要标签或解释。"
            )
        } else {
            format!(
                "You are a subtitle translator. Translate ONLY the user message completely into natural {target_en} (never leave source-language words or kana untranslated). Even if short or incomplete, translate directly and NEVER apologize, ask for a complete sentence, refuse, or explain.{slang_suffix}{ctx_clause} Output ONLY the single translated line with no tags or notes."
            )
        };
        serde_json::json!([
            {
                "role": "system",
                "content": sys_lb
            },
            {
                "role": "user",
                "content": source_text
            }
        ])
    }

    fn build_payload(&self, messages: serde_json::Value, stream: bool) -> serde_json::Value {
        let mut body = serde_json::json!({
            "model": self.model,
            "messages": messages,
            "temperature": 0.1,
            "max_tokens": 96,
            "stream": stream,
        });
        // Prevent single-character repetition loops (e.g. "爆爆爆爆爆爆爆爆！") on chat LLMs
        if !self.is_hunyuan_mt_v1() && !self.is_hunyuan_mt_v15() {
            body["frequency_penalty"] = serde_json::json!(0.25);
        }
        if self.is_qwen3() {
            if self.is_groq {
                // Groq Qwen3 disables thinking via `reasoning_effort: "none"` (rejects `enable_thinking`).
                body["reasoning_effort"] = serde_json::json!("none");
            } else if self.is_siliconflow {
                body["enable_thinking"] = serde_json::json!(false);
            }
        }
        body
    }

    fn call_streaming(
        &self,
        messages: serde_json::Value,
        on_token: &mut dyn FnMut(&str),
    ) -> Result<String> {
        let payload = self.build_payload(messages, true);
        let mut req = self
            .agent
            .post(&self.endpoint)
            .set("Content-Type", "application/json");
        if !self.api_key.is_empty() {
            req = req.set("Authorization", &format!("Bearer {}", self.api_key));
        }
        let resp = req
            .send_json(payload)
            .map_err(|e| anyhow::anyhow!("{} MT stream request failed: {e}", self.provider))?;

        let reader = BufReader::new(resp.into_reader());
        let mut full = String::new();
        let mut emitted_clean = String::new();
        let mut saw_done = false;
        let mut post_done_lines = 0u8;
        for line_res in reader.lines() {
            let line = match line_res {
                Ok(l) => l,
                Err(_) => break,
            };
            // After `data: [DONE]`, drain at most 2 tiny trailing chunk lines so normal HTTP/1.1
            // keep-alive sockets return to the pool (~200ms saved!), while a keep-open proxy can
            // NEVER stall a worker thread indefinitely!
            if saw_done {
                post_done_lines = post_done_lines.saturating_add(1);
                if post_done_lines >= 2 {
                    break;
                }
                continue;
            }
            let trimmed = line.trim();
            if !trimmed.starts_with("data:") {
                continue;
            }
            let data = trimmed.trim_start_matches("data:").trim();
            if data == "[DONE]" {
                saw_done = true;
                continue;
            }
            if let Ok(v) = serde_json::from_str::<serde_json::Value>(data) {
                if let Some(delta) = v
                    .pointer("/choices/0/delta/content")
                    .and_then(|c| c.as_str())
                {
                    if !delta.is_empty() {
                        full.push_str(delta);
                        // Avoid flashing <think>, <t>, or trailing translator notes during streaming
                        if full.contains("<think>") && !full.contains("</think>") {
                            continue;
                        }
                        let clean_now = strip_think_tags(&full);
                        let hold_for_refusal_check =
                            starts_with_potential_refusal_prefix(&clean_now)
                                && clean_now.chars().count() < 18;
                        if !hold_for_refusal_check
                            && !is_llm_refusal_output(&clean_now)
                            && !has_repetition_hallucination(&clean_now)
                            && clean_now.len() > emitted_clean.len()
                            && clean_now.starts_with(&emitted_clean)
                        {
                            let suffix = &clean_now[emitted_clean.len()..];
                            if !suffix.is_empty() {
                                on_token(suffix);
                            }
                            emitted_clean = clean_now;
                        }
                    }
                }
            }
        }
        Ok(strip_think_tags(&full))
    }

    fn call_blocking(&self, messages: serde_json::Value) -> Result<String> {
        let payload = self.build_payload(messages, false);
        let mut req = self
            .agent
            .post(&self.endpoint)
            .set("Content-Type", "application/json");
        if !self.api_key.is_empty() {
            req = req.set("Authorization", &format!("Bearer {}", self.api_key));
        }
        let resp = req
            .send_json(payload)
            .map_err(|e| anyhow::anyhow!("{} MT request failed: {e}", self.provider))?;

        let val: serde_json::Value = resp
            .into_json()
            .map_err(|e| anyhow::anyhow!("{} MT invalid JSON: {e}", self.provider))?;
        let text = val
            .pointer("/choices/0/message/content")
            .and_then(|c| c.as_str())
            .unwrap_or("");
        Ok(strip_think_tags(text))
    }
}

impl Translator for SiliconFlowTranslator {
    fn set_hotword_presets(&self, presets: &[String]) {
        *self.hotword_presets.write() = presets.to_vec();
        if let Some(fb) = &self.fallback {
            fb.set_hotword_presets(presets);
        }
    }

    fn translate_streaming(
        &self,
        source_text: &str,
        source_lang: &str,
        target_lang: &str,
        context: &[String],
        on_token: &mut dyn FnMut(&str),
    ) -> Result<String> {
        let t0 = Instant::now();
        let msgs = self.build_chat_messages_stream(source_text, target_lang, context);
        match self.call_streaming(msgs, on_token) {
            Ok(raw_out) => {
                let sanitized = sanitize_translation_output(&raw_out, source_text);
                if !sanitized.is_empty() {
                    return Ok(sanitized);
                }
                if !raw_out.trim().is_empty() {
                    warn!(
                        "[CLOUD_MT_GUARD] rejected hallucination/refusal provider={} model={} src={:?} raw={:?}",
                        self.provider, self.model, source_text, raw_out
                    );
                    // If the LLM output a repetition loop hallucination (e.g. "爆爆爆爆..."),
                    // try local fallback; if it was an LLM refusal on a tiny fragment, return empty.
                    if has_repetition_hallucination(&raw_out) {
                        if let Some(fb) = &self.fallback {
                            return fb.translate_streaming(
                                source_text,
                                source_lang,
                                target_lang,
                                context,
                                on_token,
                            );
                        }
                    }
                    return Ok(String::new());
                }
                warn!(
                    "[CLOUD_MT_EMPTY] provider={} model={} ms={} fallback={}",
                    self.provider,
                    self.model,
                    t0.elapsed().as_millis(),
                    self.fallback.is_some()
                );
                if let Some(fb) = &self.fallback {
                    return fb.translate_streaming(
                        source_text,
                        source_lang,
                        target_lang,
                        context,
                        on_token,
                    );
                }
                Ok(String::new())
            }
            Err(e) => {
                warn!(
                    "[CLOUD_MT_ERR] provider={} model={} ms={} fallback={} err={}",
                    self.provider,
                    self.model,
                    t0.elapsed().as_millis(),
                    self.fallback.is_some(),
                    e
                );
                if let Some(fb) = &self.fallback {
                    return fb.translate_streaming(
                        source_text,
                        source_lang,
                        target_lang,
                        context,
                        on_token,
                    );
                }
                Err(e)
            }
        }
    }

    fn refine_translation_with_context(
        &self,
        source_text: &str,
        source_lang: &str,
        target_lang: &str,
        lookback: &LookbackTranslationContext,
    ) -> Result<String> {
        let msgs = self.build_chat_messages_lookback(source_text, target_lang, lookback);
        match self.call_blocking(msgs) {
            Ok(raw_out) => {
                let sanitized = sanitize_translation_output(&raw_out, source_text);
                if !sanitized.is_empty() {
                    return Ok(sanitized);
                }
                if raw_out.trim().is_empty() {
                    if let Some(fb) = &self.fallback {
                        return fb.refine_translation_with_context(
                            source_text,
                            source_lang,
                            target_lang,
                            lookback,
                        );
                    }
                }
                Ok(String::new())
            }
            Err(e) => {
                warn!("SiliconFlow lookback MT failed ({e}); falling back to local model if enabled");
                if let Some(fb) = &self.fallback {
                    return fb.refine_translation_with_context(
                        source_text,
                        source_lang,
                        target_lang,
                        lookback,
                    );
                }
                Err(e)
            }
        }
    }
}

/// Builds an OpenAI-compatible Cloud Translator (SiliconFlow / Groq) with optional
/// zero-overhead lazy local fallback.
pub fn build_cloud_translator(
    cloud: &CloudConfig,
    local_fallback_model_path: Option<&Path>,
) -> Arc<dyn Translator> {
    let fallback: Option<Arc<dyn Translator>> = if cloud.fallback_to_local {
        local_fallback_model_path.map(|p| {
            Arc::new(LazyLocalFallbackTranslator::new(p.to_path_buf())) as Arc<dyn Translator>
        })
    } else {
        None
    };
    info!(
        "Configured Cloud Translator (provider={}, model={}, endpoint={}, lazy_local_fallback={})",
        cloud.provider,
        cloud.mt_model,
        cloud.base_url,
        fallback.is_some()
    );
    Arc::new(SiliconFlowTranslator::new(cloud, fallback))
}

/// Live connectivity & latency check for SiliconFlow, Groq, or any custom OpenAI-compatible API.
pub fn test_siliconflow_connection(cloud: &CloudConfig) -> Result<(u64, String)> {
    let is_groq = cloud.provider.eq_ignore_ascii_case("groq")
        || cloud.base_url.to_lowercase().contains("groq.com");
    let is_sf = cloud.provider.eq_ignore_ascii_case("siliconflow")
        || cloud.base_url.to_lowercase().contains("siliconflow");
    if cloud.base_url.trim().is_empty() && !is_groq && !is_sf {
        anyhow::bail!("请先填写 API Base URL（例如 https://api.deepseek.com/v1）");
    }
    if !cloud.has_auth_ready() {
        if is_groq {
            anyhow::bail!("请先填写 Groq API Key（以 gsk_ 开头）");
        } else if is_sf {
            anyhow::bail!("请先填写硅基流动 API Key（以 sk- 开头）");
        } else {
            anyhow::bail!("请先填写 API Key（本地 localhost / 127.0.0.1 服务可留空）");
        }
    }
    if cloud.mt_model.trim().is_empty() && !is_groq && !is_sf {
        anyhow::bail!("请先填写翻译模型 ID（例如 deepseek-chat / gpt-4o-mini / qwen2.5:7b）");
    }
    let tr = SiliconFlowTranslator::new(cloud, None);
    let t0 = Instant::now();
    let msgs = tr.build_chat_messages_stream("Hello, BabelFloat!", "zh", &[]);
    let out = tr.call_blocking(msgs)?;
    let ms = t0.elapsed().as_millis() as u64;
    if out.is_empty() {
        anyhow::bail!("{} 接口返回为空，请检查 Base URL 与模型 ID 是否正确", tr.provider);
    }
    Ok((ms, out))
}

fn strip_think_tags(raw: &str) -> String {
    let mut s = raw.to_string();
    // 1) Strip any <think>...</think> reasoning block
    while let Some(start) = s.find("<think>") {
        if let Some(end) = s[start..].find("</think>") {
            s.replace_range(start..start + end + "</think>".len(), "");
        } else {
            s.truncate(start);
            break;
        }
    }
    // 2) If model wrapped output in <t>...</t>, extract inner content cleanly
    if let (Some(a), Some(b)) = (s.find("<t>"), s.find("</t>")) {
        if b > a + 3 {
            s = s[a + 3..b].to_string();
        }
    }
    // 3) Remove any stray/malformed XML tags or leaked prompt headers
    for tag in [
        "<t>", "</t>", "<;/t>", "</t", "<t", "<ctx>", "</ctx>", "<before>", "</before>",
        "<after>", "</after>", "【当前句】：", "【目标句】：", "译文：", "翻译：", "翻译结果：",
    ] {
        s = s.replace(tag, "");
    }
    // 4) Drop trailing parenthetical translator notes like `（翻译说明：...）`, `（注：...）`, `(Note: ...)`
    for marker in ["（翻译说明", "(翻译说明", "（注：", "（注:", "(Note:", "（说明："] {
        if let Some(idx) = s.find(marker) {
            s.truncate(idx);
        }
    }
    // 5) Keep clean non-empty lines, dropping any line that looks like a leaked instruction/note
    let clean_lines: Vec<&str> = s
        .lines()
        .map(str::trim)
        .filter(|l| {
            !l.is_empty()
                && !l.starts_with("参考上面的")
                && !l.starts_with("注意不需要翻译")
                && !l.starts_with("Translate ONLY")
                && !l.starts_with("（注")
                && !l.starts_with("（翻译")
                && !l.starts_with("Note:")
        })
        .collect();
    let joined = clean_lines.join(" ");
    joined
        .trim()
        .trim_matches(|c| c == '"' || c == '“' || c == '”')
        .trim()
        .to_string()
}

/// Detects severe character/n-gram repetition hallucination loops (e.g. `"爆爆爆爆爆爆爆爆！"`).
pub fn has_repetition_hallucination(text: &str) -> bool {
    let chars: Vec<char> = text
        .chars()
        .filter(|c| !c.is_whitespace() && !c.is_ascii_punctuation())
        .collect();
    if chars.len() < 5 {
        return false;
    }
    // 1) Any single non-punctuation character repeated >= 5 consecutive times
    let mut run = 1usize;
    for i in 1..chars.len() {
        if chars[i] == chars[i - 1] && chars[i] != '。' && chars[i] != '…' && chars[i] != '—' {
            run += 1;
            if run >= 5 {
                return true;
            }
        } else {
            run = 1;
        }
    }
    // 2) Any 2..=6 char motif repeated >= 4 consecutive times
    for pat_len in 2..=6 {
        if chars.len() < pat_len * 4 {
            continue;
        }
        let mut i = 0;
        while i + pat_len * 4 <= chars.len() {
            let pat = &chars[i..i + pat_len];
            let mut reps = 1usize;
            while i + (reps + 1) * pat_len <= chars.len()
                && &chars[i + reps * pat_len..i + (reps + 1) * pat_len] == pat
            {
                reps += 1;
                if reps >= 4 {
                    return true;
                }
            }
            i += 1;
        }
    }
    false
}

/// Detects streaming prefixes that frequently introduce an LLM refusal/apology
/// so we buffer briefly and never flash partial refusal text to the live overlay.
fn starts_with_potential_refusal_prefix(text: &str) -> bool {
    let trimmed = text.trim_start();
    if trimmed.is_empty() {
        return false;
    }
    let lower = trimmed.to_lowercase();
    const PREFIXES: &[&str] = &[
        "抱歉",
        "很抱歉",
        "非常抱歉",
        "对不起",
        "不好意思",
        "请提供",
        "请补充",
        "请输入",
        "这个句子",
        "这句话",
        "该句子",
        "该句",
        "您的句子",
        "你的句子",
        "您提供的",
        "你提供的",
        "无法",
        "难以",
        "sorry",
        "i'm sorry",
        "i am sorry",
        "please provide",
        "this sentence",
        "the sentence",
        "your sentence",
        "incomplete",
        "cannot translate",
        "unable to translate",
    ];
    PREFIXES.iter().any(|p| lower.starts_with(p))
}

fn source_mentions_translation_meta(source_text: &str) -> bool {
    let lower = source_text.to_lowercase();
    [
        "translate",
        "translation",
        "incomplete sentence",
        "翻译",
        "句子不完整",
        "不完整",
    ]
    .iter()
    .any(|kw| lower.contains(kw))
}

/// Detects LLM meta-refusal / apology outputs when handed a short or incomplete spoken fragment
/// (e.g. `"抱歉，您的句子不完整，请提供给完整的句子以便翻译"`).
pub fn is_llm_refusal_output(text: &str) -> bool {
    let trimmed = text.trim();
    if trimmed.is_empty() {
        return false;
    }
    let lower = trimmed.to_lowercase();
    const REFUSAL_PATTERNS: &[&str] = &[
        "句子不完整",
        "句子似乎不完整",
        "语句不完整",
        "这句话不完整",
        "该句不完整",
        "该句子不完整",
        "内容不完整",
        "文本不完整",
        "信息不完整",
        "表达不完整",
        "输入不完整",
        "片段不完整",
        "请提供完整",
        "请提供给完整",
        "请补充完整",
        "请给出完整",
        "请提供更多上下文",
        "需要更多上下文",
        "缺乏上下文",
        "缺少上下文",
        "上下文不足",
        "以便翻译",
        "再进行翻译",
        "无法翻译",
        "难以翻译",
        "不能翻译",
        "无法进行翻译",
        "无法准确翻译",
        "无法为您翻译",
        "无从翻译",
        "没有提供需要翻译",
        "没有看到需要翻译",
        "请提供要翻译",
        "请提供需要翻译",
        "请输入需要翻译",
        "请输入要翻译",
        "作为ai",
        "作为人工智能",
        "sorry, the sentence",
        "sorry, your sentence",
        "sentence is incomplete",
        "sentence appears incomplete",
        "sentence seems incomplete",
        "not a complete sentence",
        "incomplete sentence",
        "please provide a complete",
        "please provide the complete",
        "please provide the full",
        "please provide more context",
        "cannot translate",
        "can't translate",
        "unable to translate",
        "nothing to translate",
        "no text to translate",
        "insufficient context",
        "as an ai",
    ];
    if REFUSAL_PATTERNS.iter().any(|p| lower.contains(p)) {
        return true;
    }

    // Structural fallback: catches creative rephrasings like
    // "这个句子似乎不完整，可能是\"THELY\"的缩写或专..." or "对不起，请补全后再翻译"
    if lower.contains("不完整")
        && [
            "翻译", "提供", "补充", "补全", "句子", "语句", "缩写", "专有", "语境", "上下文",
            "抱歉", "对不起", "无法", "难以", "似乎",
        ]
        .iter()
        .any(|kw| lower.contains(kw))
    {
        return true;
    }

    if (lower.contains("抱歉") || lower.contains("对不起") || lower.contains("sorry"))
        && [
            "翻译", "不完整", "上下文", "语境", "完整句子", "完整的句子", "translate",
            "context", "incomplete",
        ]
        .iter()
        .any(|kw| lower.contains(kw))
    {
        return true;
    }

    false
}

/// Final post-output translation guardrail:
/// - Rejects LLM refusal/apology messages (never pollutes subtitles!)
/// - Rejects repetition hallucination loops (e.g. `"爆爆爆爆爆爆爆爆！"`)
/// - Cleans inline dictionary meta-explanations (`"xxx 意思是...可以译为：yyy"` -> keeps clean translation!)
/// - Strips stray Cyrillic glitches unless source text itself contains Cyrillic
pub fn sanitize_translation_output(raw: &str, source_text: &str) -> String {
    let mut s = strip_think_tags(raw);
    if s.is_empty()
        || (!source_mentions_translation_meta(source_text) && is_llm_refusal_output(&s))
        || has_repetition_hallucination(&s)
    {
        return String::new();
    }

    // Repair inline dictionary meta-explanations like:
    // "这家伙是现金交易，人缘很好， nobody bothers him 意思是没有人打扰他，可以译为：没有人招惹他。"
    // -> "这家伙是现金交易，人缘很好，没有人招惹他。"
    for marker in ["可以译为：", "可以译为:", "可以翻译为：", "可以翻译为:", "可译为：", "可译为:"] {
        if let Some(m_idx) = s.find(marker) {
            let after = s[m_idx + marker.len()..].trim();
            let before = &s[..m_idx];
            if let Some(explain_idx) = before.rfind("意思是") {
                // Cut back to the punctuation right before the quoted source phrase + "意思是"
                let prefix_region = &before[..explain_idx];
                let clean_prefix = prefix_region
                    .rfind(|c: char| matches!(c, '，' | '。' | ',' | '.' | '；' | ';'))
                    .map(|p| {
                        let ch_len = prefix_region[p..]
                            .chars()
                            .next()
                            .map(|c| c.len_utf8())
                            .unwrap_or(1);
                        &prefix_region[..p + ch_len]
                    })
                    .unwrap_or("")
                    .trim();
                s = if clean_prefix.is_empty() {
                    after.to_string()
                } else {
                    format!("{clean_prefix}{after}")
                };
                break;
            }
        }
    }

    // Strip stray Cyrillic tokens (e.g., Qwen2.5 glitch `"布鲁斯айд大道"`) when source has no Cyrillic.
    let source_has_cyrillic = source_text
        .chars()
        .any(|c| ('\u{0400}'..='\u{04FF}').contains(&c));
    if !source_has_cyrillic && s.chars().any(|c| ('\u{0400}'..='\u{04FF}').contains(&c)) {
        s = s
            .chars()
            .filter(|c| !('\u{0400}'..='\u{04FF}').contains(c))
            .collect();
    }

    s.trim().to_string()
}

#[cfg(test)]
mod prompt_unit_tests {
    use super::*;

    #[test]
    fn lookback_prompt_keeps_before_and_after_even_for_short_clauses() {
        let ctx = LookbackTranslationContext {
            before: vec!["We upgraded the database driver.".into()],
            after: vec!["Now none of our users can log in.".into()],
        };
        let prompt = build_lookback_translation_instruction("It crashed.", "zh", &ctx);
        assert!(prompt.contains("We upgraded the database driver."));
        assert!(prompt.contains("Now none of our users can log in."));
        assert!(prompt.contains("参考上面的信息，把下面的文本翻译成中文"));
        assert!(prompt.ends_with("It crashed."));
    }

    #[test]
    fn groq_vs_siliconflow_qwen3_reasoning_flags_are_provider_accurate() {
        let groq_cfg = CloudConfig {
            enabled: true,
            provider: "groq".into(),
            base_url: "https://api.groq.com/openai/v1".into(),
            api_key: "gsk_test".into(),
            mt_model: "qwen/qwen3-32b".into(),
            ..Default::default()
        };
        let groq_tr = SiliconFlowTranslator::new(&groq_cfg, None);
        let groq_body = groq_tr.build_payload(serde_json::json!([]), false);
        assert_eq!(groq_body["reasoning_effort"], "none");
        assert!(groq_body.get("enable_thinking").is_none());

        let sf_cfg = CloudConfig {
            enabled: true,
            provider: "siliconflow".into(),
            base_url: "https://api.siliconflow.cn/v1".into(),
            api_key: "sk-test".into(),
            mt_model: "Qwen/Qwen3-8B".into(),
            ..Default::default()
        };
        let sf_tr = SiliconFlowTranslator::new(&sf_cfg, None);
        let sf_body = sf_tr.build_payload(serde_json::json!([]), false);
        assert_eq!(sf_body["enable_thinking"], false);
        assert!(sf_body.get("reasoning_effort").is_none());
    }

    #[test]
    fn sanitizes_prompt_leaks_notes_and_xml_tags() {
        assert_eq!(
            strip_think_tags("<think>reasoning</think><t>上升得越高，跌得越重。</t>\n（翻译说明：采用意译）"),
            "上升得越高，跌得越重。"
        );
        assert_eq!(
            strip_think_tags("译文：系统崩溃了。（注：根据上下文推测）"),
            "系统崩溃了。"
        );
    }

    #[test]
    fn rejects_llm_refusals_repetitions_meta_explanations_and_stray_cyrillic() {
        assert_eq!(
            sanitize_translation_output("抱歉，句子不完整。请提供完整的句子进行翻译。", "The"),
            ""
        );
        assert_eq!(
            sanitize_translation_output(
                "抱歉，您的句子不完整，请提供给完整的句子以便翻译",
                "The"
            ),
            ""
        );
        assert_eq!(
            sanitize_translation_output(
                "抱歉，您的句子不完整。请提供完整的句子以便翻译。",
                "The"
            ),
            ""
        );
        assert_eq!(
            sanitize_translation_output(
                "这个句子似乎不完整，可能是\"THELY\"的缩写或专",
                "Thely."
            ),
            ""
        );
        assert_eq!(
            sanitize_translation_output("这句话不完整，无法翻译。请提供完整的句子。", "The"),
            ""
        );
        assert_eq!(
            sanitize_translation_output(
                "Sorry, your sentence is incomplete. Please provide the full sentence to translate.",
                "And"
            ),
            ""
        );
        // Genuine spoken apology MUST NOT be falsely rejected!
        assert_eq!(
            sanitize_translation_output(
                "抱歉，你在做什么？我正在放下手臂。",
                "Sorry, sorry, what are you doing, I'm putting arm down"
            ),
            "抱歉，你在做什么？我正在放下手臂。"
        );
        assert_eq!(
            sanitize_translation_output("爆爆爆爆爆爆爆爆！", "オールマイト。"),
            ""
        );
        assert!(has_repetition_hallucination("哈哈哈哈哈哈哈哈"));
        assert!(has_repetition_hallucination("好的好的好的好的"));
        assert!(!has_repetition_hallucination("他有自己的码头和私人船只。"));
        assert_eq!(
            sanitize_translation_output(
                "这家伙是现金交易，人缘很好， nobody bothers him 意思是没有人打扰他，可以译为：没有人招惹他。",
                "This dude has paid cash. He's well respected. Nobody bothers him"
            ),
            "这家伙是现金交易，人缘很好，没有人招惹他。"
        );
        assert_eq!(
            sanitize_translation_output("布鲁斯айд大道51街", "51st in Brookside Boulevard."),
            "布鲁斯大道51街"
        );
    }

    #[test]
    fn skips_ctx_for_short_japanese_fragments_to_prevent_context_bleed() {
        let cfg = CloudConfig {
            enabled: true,
            provider: "siliconflow".into(),
            base_url: "https://api.siliconflow.cn/v1".into(),
            api_key: "sk-test".into(),
            mt_model: "Qwen/Qwen2.5-7B-Instruct".into(),
            ..Default::default()
        };
        let tr = SiliconFlowTranslator::new(&cfg, None);
        let ctx = vec!["自然な日本語を早く話せるようになりたい。".to_string()];

        // Short 4-char Japanese fragment must NOT include previous context in system prompt
        let short_msgs = tr.build_chat_messages_stream("いたい。", "zh", &ctx);
        let short_sys = short_msgs[0]["content"].as_str().unwrap_or("");
        let short_user = short_msgs[1]["content"].as_str().unwrap_or("");
        assert!(
            !short_sys.contains("自然な日本語を早く"),
            "short fragment should not include previous context: {short_sys}"
        );
        assert_eq!(short_user, "いたい。");

        // Full Japanese clause DOES include previous context in system prompt (never in user payload!)
        let long_msgs = tr.build_chat_messages_stream("でもじゃあ自然な日本語って何？", "zh", &ctx);
        let long_sys = long_msgs[0]["content"].as_str().unwrap_or("");
        let long_user = long_msgs[1]["content"].as_str().unwrap_or("");
        assert!(
            long_sys.contains("自然な日本語を早く"),
            "substantive clause should include context in system prompt: {long_sys}"
        );
        assert_eq!(long_user, "でもじゃあ自然な日本語って何？");
    }
}

#[cfg(all(test, feature = "llama"))]
mod lookback_prompt_bench {
    use super::*;
    use llama_impl::LlamaTranslator;

    fn run_raw(tr: &LlamaTranslator, instruction: &str) -> String {
        // Use a small helper via existing public API? Let's test via LlamaTranslator directly.
        tr.translate_raw_instruction(instruction).unwrap_or_default()
    }

    #[test]
    #[ignore]
    fn bench_semantic_lookback_prompts() {
        let model_path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("../../models/translator/HY-MT1.5-1.8B-Q4_K_M.gguf");
        let tr = LlamaTranslator::load(&model_path).expect("load HY-MT1.5");

        struct Case {
            name: &'static str,
            before: &'static str,
            src: &'static str,
            after: &'static str,
            target_zh: &'static str,
        }

        let cases = [
            Case {
                name: "1. bank (BASE guesses 银行 -> should flip to 河岸)",
                before: "",
                src: "We walked down to the bank.",
                after: "The river water was crystal clear and cold.",
                target_zh: "中文",
            },
            Case {
                name: "2. spring (BASE guesses 春天 -> should flip to 弹簧)",
                before: "My old sofa feels awful.",
                src: "I think a spring broke inside.",
                after: "The metal coil is poking right through the cushion.",
                target_zh: "中文",
            },
            Case {
                name: "3. charge (BASE guesses 充电/冲锋 -> should flip to 收费)",
                before: "The museum isn't free anymore.",
                src: "They charge too much.",
                after: "Fifty dollars for a single ticket is crazy.",
                target_zh: "中文",
            },
            Case {
                name: "4. bug (BASE guesses 虫子/错误 -> software bug)",
                before: "Our release got delayed again.",
                src: "There is a nasty bug in this module.",
                after: "It crashes the Python server whenever a user logs in.",
                target_zh: "中文",
            },
            Case {
                name: "5. mouse (BASE guesses 老鼠 -> computer mouse)",
                before: "My desk setup is almost done.",
                src: "I need a new mouse.",
                after: "The left click button stopped working during my game.",
                target_zh: "中文",
            },
            Case {
                name: "6. 苹果 (BASE guesses apple -> should flip to iPhone/Apple)",
                before: "我想换部新手机了。",
                src: "昨天去店里看了最新的苹果。",
                after: "钛金属机身和拍照效果真的太香了。",
                target_zh: "英文",
            },
            Case {
                name: "7. short pronoun: It crashed.",
                before: "We upgraded the database driver.",
                src: "It crashed.",
                after: "Now none of our users can log in.",
                target_zh: "中文",
            },
            Case {
                name: "8. cold (BASE guesses 寒冷 -> illness 感冒)",
                before: "She stayed home from work today.",
                src: "She caught a bad cold.",
                after: "She has been coughing and taking medicine all morning.",
                target_zh: "中文",
            },
        ];

        for c in &cases {
            let tgt_code = if c.target_zh == "英文" { "en" } else { "zh" };
            let base_inst = build_translation_instruction(c.src, tgt_code, &[]);
            let base_out = run_raw(&tr, &base_inst);

            // Candidate B: Structured 上文/下文 + 修正 wording
            let mut ctx_lines = Vec::new();
            if !c.before.is_empty() {
                ctx_lines.push(format!("上文：{}", c.before));
            }
            if !c.after.is_empty() {
                ctx_lines.push(format!("下文：{}", c.after));
            }
            let inst_b = format!(
                "{}\n参考上面的上下文信息，把下面的文本翻译成{}，注意不需要翻译上下文，也不要额外解释：\n{}",
                ctx_lines.join("\n"),
                c.target_zh,
                c.src
            );
            let out_b = run_raw(&tr, &inst_b);

            // Candidate D: Structured 上文/下文 + EXACT Tencent official tail
            let inst_d = format!(
                "{}\n参考上面的信息，把下面的文本翻译成{}，注意不需要翻译上文，也不要额外解释：\n{}",
                ctx_lines.join("\n"),
                c.target_zh,
                c.src
            );
            let out_d = run_raw(&tr, &inst_d);

            // Candidate E: Plain before + after lines + EXACT Tencent official tail
            let plain_ctx = [c.before, c.after]
                .into_iter()
                .filter(|s| !s.is_empty())
                .collect::<Vec<_>>()
                .join("\n");
            let inst_e = format!(
                "{plain_ctx}\n参考上面的信息，把下面的文本翻译成{}，注意不需要翻译上文，也不要额外解释：\n{}",
                c.target_zh, c.src
            );
            let out_e = run_raw(&tr, &inst_e);

            println!("\n=== {} ===", c.name);
            println!("  SRC : {}", c.src);
            println!("  BASE: {}", base_out);
            println!("  B   : {}", out_b);
            println!("  D   : {}", out_d);
            println!("  E   : {}", out_e);
        }
    }

    #[test]
    #[ignore]
    fn bench_realtime_latency_local_and_cloud() {
        let model_path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("../../models/translator/HY-MT1.5-1.8B-Q4_K_M.gguf");
        if model_path.exists() {
            let tr = LlamaTranslator::load(&model_path).expect("load HY-MT1.5");
            let turns = [
                "Before 2070 BC, the Yellow River",
                "Before 2070 BC, the Yellow River flooded every summer.",
                "Welcome back everyone, today we are reviewing the new GPU architecture.",
                "So if you look at the benchmark numbers, it is almost 4x faster.",
            ];
            println!("\n=== LOCAL METAL HY-MT1.5 (Persistent Ctx + Prefix KV Reuse) ===");
            for (i, src) in turns.iter().enumerate() {
                let t0 = Instant::now();
                let mut ttft_ms: Option<u128> = None;
                let out = tr
                    .translate_streaming(src, "en", "zh", &[], &mut |_tok| {
                        if ttft_ms.is_none() {
                            ttft_ms = Some(t0.elapsed().as_millis());
                        }
                    })
                    .expect("local translate");
                let total_ms = t0.elapsed().as_millis();
                println!(
                    "  [{i}] TTFT={:4}ms TOTAL={:4}ms | {out}",
                    ttft_ms.unwrap_or(total_ms),
                    total_ms
                );
                assert!(!out.is_empty());
            }
        }

        if let Ok(sf_key) = std::env::var("SF_API_KEY") {
            if !sf_key.trim().is_empty() {
                let cfg = CloudConfig {
                    enabled: true,
                    provider: "siliconflow".into(),
                    base_url: "https://api.siliconflow.cn/v1".into(),
                    api_key: sf_key,
                    mt_model: "Qwen/Qwen2.5-7B-Instruct".into(),
                    ..Default::default()
                };
                let tr = SiliconFlowTranslator::new(&cfg, None);
                // Allow startup TLS pre-warm to finish briefly
                std::thread::sleep(Duration::from_millis(500));
                let turns = [
                    ("en", "zh", "Before 2070 BC, the Yellow River flooded every summer."),
                    ("en", "zh", "It crashed right after we deployed the patch."),
                    ("en", "zh", "Welcome back everyone, today we are reviewing the new GPU architecture."),
                    ("zh", "en", "今天我们来看看这款新显卡的实际性能表现。"),
                ];
                println!("\n=== CLOUD SILICONFLOW (Warm Keep-Alive + EOF Drain) ===");
                for (i, (src_lang, tgt_lang, src)) in turns.iter().enumerate() {
                    let t0 = Instant::now();
                    let mut ttft_ms: Option<u128> = None;
                    let out = tr
                        .translate_streaming(src, src_lang, tgt_lang, &[], &mut |_tok| {
                            if ttft_ms.is_none() {
                                ttft_ms = Some(t0.elapsed().as_millis());
                            }
                        })
                        .expect("cloud translate");
                    let total_ms = t0.elapsed().as_millis();
                    println!(
                        "  [{i}] ({src_lang}->{tgt_lang}) TTFT={:4}ms TOTAL={:4}ms | {out}",
                        ttft_ms.unwrap_or(total_ms),
                        total_ms
                    );
                    assert!(!out.is_empty());
                }
            }
        }
    }

    #[test]
    #[ignore]
    fn verify_japanese_cloud_stream() {
        let sf_key = std::env::var("SF_API_KEY").expect("SF_API_KEY required");
        let cfg = CloudConfig {
            enabled: true,
            provider: "siliconflow".into(),
            base_url: "https://api.siliconflow.cn/v1".into(),
            api_key: sf_key,
            mt_model: "Qwen/Qwen2.5-7B-Instruct".into(),
            ..Default::default()
        };
        let tr = SiliconFlowTranslator::new(&cfg, None);
        std::thread::sleep(Duration::from_millis(500));

        let cases: &[(&str, &[&str])] = &[
            ("はい、みさん、こんにちは。バイトサイズジャパニーズの", &[]),
            ("ベラです。元気ですか。", &["はい、みさん、こんにちは。バイトサイズジャパニーズの"]),
            ("今日のエピソードでは？", &["ベラです。元気ですか。"]),
            ("でもじゃあ自然な日本語って何？", &["自然な日本語を早く話せるようになりたい。"]),
            ("いたい。", &["自然な日本語を早く話せるようになりたい。"]),
        ];
        println!("\n=== LIVE JAPANESE -> ZH VERIFICATION (SiliconFlow Qwen2.5-7B) ===");
        let mut any_kana = false;
        for (i, (src, ctx_slice)) in cases.iter().enumerate() {
            let ctx: Vec<String> = ctx_slice.iter().map(|s| s.to_string()).collect();
            let t0 = Instant::now();
            let mut ttft_ms: Option<u128> = None;
            let out = tr
                .translate_streaming(src, "ja", "zh", &ctx, &mut |_tok| {
                    if ttft_ms.is_none() {
                        ttft_ms = Some(t0.elapsed().as_millis());
                    }
                })
                .expect("ja->zh cloud translate");
            let total_ms = t0.elapsed().as_millis();
            let has_kana = out.chars().any(|c| ('\u{3040}'..='\u{30FF}').contains(&c));
            if has_kana {
                any_kana = true;
            }
            println!(
                "  [{i}] TTFT={:4}ms TOTAL={:4}ms kana_left={} | {src}  ==>  {out}",
                ttft_ms.unwrap_or(total_ms),
                total_ms,
                has_kana,
            );
            assert!(!out.is_empty());
        }
        assert!(!any_kana, "Leftover Japanese kana detected in one or more outputs");
    }
}
