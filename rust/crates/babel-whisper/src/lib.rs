use std::ffi::{CStr, CString};
use std::os::raw::{c_char, c_int, c_void};
use whisper_rs::{
    FullParams, SamplingStrategy, WhisperContext, WhisperContextParameters, WhisperState,
};

/// Isolated dynamic library wrapping `whisper.cpp` (Apple Metal on macOS) so its
/// `ggml` symbols never collide with `llama.cpp` inside `libbabel_bridge`.

struct WhisperHandle {
    _ctx: WhisperContext,
    // Keep a single persistent Metal state to avoid 400MB Metal buffer reallocation per call!
    state: WhisperState,
}

#[no_mangle]
pub extern "C" fn bw_load(model_path_utf8: *const c_char) -> *mut c_void {
    if model_path_utf8.is_null() {
        return std::ptr::null_mut();
    }
    let path = unsafe { CStr::from_ptr(model_path_utf8).to_string_lossy() };
    let mut params = WhisperContextParameters::default();
    params.use_gpu(true);
    params.flash_attn(true);
    match WhisperContext::new_with_params(path.as_ref(), params) {
        Ok(ctx) => match ctx.create_state() {
            Ok(state) => Box::into_raw(Box::new(WhisperHandle { _ctx: ctx, state })) as *mut c_void,
            Err(_) => std::ptr::null_mut(),
        },
        Err(_) => std::ptr::null_mut(),
    }
}

#[no_mangle]
pub extern "C" fn bw_free(handle: *mut c_void) {
    if !handle.is_null() {
        unsafe {
            let _ = Box::from_raw(handle as *mut WhisperHandle);
        }
    }
}

#[no_mangle]
pub extern "C" fn bw_free_string(ptr: *mut c_char) {
    if !ptr.is_null() {
        unsafe {
            let _ = CString::from_raw(ptr);
        }
    }
}

/// Transcribe 16kHz mono f32 PCM samples.
/// Returns a newly allocated UTF-8 string `"<lang>\n<text>"` that must be freed via `bw_free_string`.
#[no_mangle]
pub extern "C" fn bw_transcribe(
    handle: *mut c_void,
    samples_ptr: *const f32,
    sample_count: usize,
    lang_utf8: *const c_char,
    prompt_utf8: *const c_char,
    n_threads: c_int,
) -> *mut c_char {
    if handle.is_null() || samples_ptr.is_null() || sample_count == 0 {
        return std::ptr::null_mut();
    }
    let wh = unsafe { &mut *(handle as *mut WhisperHandle) };
    let samples = unsafe { std::slice::from_raw_parts(samples_ptr, sample_count) };

    let lang = if lang_utf8.is_null() {
        "auto".to_string()
    } else {
        unsafe { CStr::from_ptr(lang_utf8).to_string_lossy().into_owned() }
    };
    let prompt = if prompt_utf8.is_null() {
        String::new()
    } else {
        unsafe { CStr::from_ptr(prompt_utf8).to_string_lossy().into_owned() }
    };

    let state = &mut wh.state;

    // Deterministic greedy decoding with `temperature_inc = 0.0` (disabling 6x fallback
    // retries that caused 6-9s M1 stalls and hallucinated digits) while keeping non-speech
    // symbol tokens enabled (`suppress_nst = false`) so %, $, ., -, / in numbers stay intact.
    let mut params = FullParams::new(SamplingStrategy::Greedy { best_of: 1 });
    params.set_n_threads(n_threads.max(1));
    params.set_translate(false);
    params.set_single_segment(false);
    params.set_print_special(false);
    params.set_print_progress(false);
    params.set_print_realtime(false);
    params.set_print_timestamps(false);
    params.set_suppress_blank(true);
    // Keep non-speech symbol tokens enabled so numeric formatting (%, $, ., -, /) is preserved!
    params.set_suppress_nst(false);
    params.set_no_context(true);
    params.set_temperature(0.0);
    params.set_temperature_inc(0.0);
    params.set_no_speech_thold(0.6);

    if lang.is_empty() || lang.eq_ignore_ascii_case("auto") {
        params.set_language(None);
        params.set_detect_language(false);
    } else {
        params.set_language(Some(lang.as_str()));
    }

    if !prompt.is_empty() {
        params.set_initial_prompt(&prompt);
    }

    if state.full(params, samples).is_err() {
        return std::ptr::null_mut();
    }

    let mut text = String::new();
    let num_segments = state.full_n_segments();
    for i in 0..num_segments {
        if let Some(seg) = state.get_segment(i) {
            if let Ok(s) = seg.to_str() {
                let nsp = seg.no_speech_probability();
                let seg_chars = s.trim().chars().count();
                // Drop Whisper silence/noise phantom segments (e.g. "Yeah.", "Okay.", "Twitch.",
                // "(upbeat music)") where Whisper itself reports high no-speech probability!
                if nsp > 0.85 || (nsp > 0.65 && seg_chars <= 16) {
                    continue;
                }
                text.push_str(s);
            }
        }
    }

    let detected_lang = if lang.is_empty() || lang.eq_ignore_ascii_case("auto") {
        let lang_id = state.full_lang_id_from_state();
        whisper_rs::get_lang_str(lang_id)
            .unwrap_or("auto")
            .to_string()
    } else {
        lang
    };

    let out = format!("{}\n{}", detected_lang, text.trim());
    CString::new(out)
        .unwrap_or_else(|_| CString::new("").unwrap())
        .into_raw()
}
