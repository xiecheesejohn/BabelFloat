use anyhow::Result;
use babel_core::AudioDeviceInfo;

#[cfg(not(target_os = "android"))]
use cpal::traits::{DeviceTrait, HostTrait};

/// Enumerate all available microphone / audio input devices on the current OS.
/// The OS default microphone is marked with `is_default = true` and placed first.
#[cfg(not(target_os = "android"))]
pub fn list_input_devices() -> Result<Vec<AudioDeviceInfo>> {
    let host = cpal::default_host();
    let default_name = host
        .default_input_device()
        .and_then(|d| d.name().ok());

    let mut devices = Vec::new();
    if let Ok(input_devices) = host.input_devices() {
        for (idx, dev) in input_devices.enumerate() {
            let name = dev.name().unwrap_or_else(|_| format!("Input Device {idx}"));
            let is_default = default_name.as_deref() == Some(name.as_str());
            devices.push(AudioDeviceInfo {
                id: name.clone(),
                name,
                is_default,
            });
        }
    }

    // Sort default device to the top so UI dropdowns naturally default to it.
    devices.sort_by(|a, b| b.is_default.cmp(&a.is_default).then_with(|| a.name.cmp(&b.name)));
    Ok(devices)
}

#[cfg(target_os = "android")]
pub fn list_input_devices() -> Result<Vec<AudioDeviceInfo>> {
    Ok(vec![AudioDeviceInfo {
        id: "android-default-mic".to_string(),
        name: "Android 默认麦克风".to_string(),
        is_default: true,
    }])
}

/// Resolve the OS default input device, or a user-selected microphone by ID/name.
#[cfg(not(target_os = "android"))]
pub fn default_input_device(selected_mic_id: Option<&str>) -> Result<cpal::Device> {
    let host = cpal::default_host();
    if let Some(target_id) = selected_mic_id {
        if !target_id.trim().is_empty() {
            if let Ok(input_devices) = host.input_devices() {
                for dev in input_devices {
                    if let Ok(name) = dev.name() {
                        if name == target_id {
                            return Ok(dev);
                        }
                    }
                }
            }
            tracing::warn!(
                "Selected microphone '{target_id}' not found; falling back to system default"
            );
        }
    }
    host.default_input_device()
        .ok_or_else(|| anyhow::anyhow!("No default audio input device available"))
}
